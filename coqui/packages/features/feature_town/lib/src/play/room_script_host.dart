import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter/foundation.dart';

/// Immutable pre-handler snapshot of [RoomScriptHost] state, passed to
/// [RoomScriptHost.onSleepAtHome] so a failed bedtime write can roll back to
/// the exact state before the triggering handler ran.
final class RoomScriptPreRunSnapshot {
  const RoomScriptPreRunSnapshot({
    required this.scriptSave,
    required this.houseSaveJson,
    required this.worldFlags,
    required this.lastPersistedEncoding,
  });

  final Map<String, Object?> scriptSave;
  final Map<String, Object?> houseSaveJson;
  final Map<String, Object?> worldFlags;
  final String lastPersistedEncoding;
}

/// Runs one [RoomScript]: turns its line keys into [RoomLine]s, tracks SRS
/// word phases, persists room & house-wide saves after every call, and tells
/// listeners.
class RoomScriptHost extends ChangeNotifier implements RoomCtx {
  RoomScriptHost({
    required this.script,
    required this.pack,
    required this.lineDeck,
    required Map<String, Object?> worldFlags,
    required this.onLines,
    required this.onPersist,
    required this.progress,
    required this.clock,
    this.learnerSex = CharacterSex.male,
    this.onQuestDone,
    this.onEnterDoor,
    this.onAsk,
    this.townDayOf,
    this.onSleepAtHome,
    this.quietModeOf,
    this.speechAvailableOf,
    this.onNeutralTone,
    this.onRightTone,
  }) : _worldFlags = Map.of(worldFlags) {
    final rawHouse = _worldFlags[HouseLoopSave.worldFlagKey];
    if (rawHouse is Map) {
      _houseSave = HouseLoopSave.fromJson(Map<String, Object?>.from(rawHouse));
      _hasHouseSave = true;
    } else {
      _houseSave = HouseLoopSave();
    }
    final saved = _worldFlags[worldFlagKey(script.roomId)];
    if (script.dialogueRoomId != null && _houseSave.scriptState.isNotEmpty) {
      script.restore(Map<String, Object?>.from(_houseSave.scriptState));
      if (!script.yieldsToFreeRoam &&
          script.heldItem == null &&
          _houseSave.heldItemId != null) {
        _houseSave.clearHeld();
      }
    } else if (script.dialogueRoomId != null && _houseSave.questNumber > 0) {
      script.restore({
        'quest': _houseSave.questNumber,
        'fromExternalSave': true,
      });
    } else if (saved is Map) {
      script.restore(Map<String, Object?>.from(saved));
    }
    _trackedQuestNumber = _houseSave.questNumber;
    if (_houseSave.heldItemId != null && script.heldItem != null) {
      _lastSyncedScriptHeldId = script.heldItem!.itemId;
    }
    _lastPersisted = _encodePersistedState();
  }

  /// Key used inside `TownSave.worldFlags` for room [roomId].
  static String worldFlagKey(String roomId) => 'quest.$roomId';

  static const int checkQuestGap = 2;
  static const int checkTimeGapMs = 10 * 60 * 1000;

  final RoomScript script;
  final TownPack pack;
  final TownA1LineDeck lineDeck;

  /// Receives every line one call queued, as one batch.
  final void Function(List<RoomLine> lines) onLines;

  /// Receives the world flags to store after a call.
  final void Function(Map<String, Object?> nextWorldFlags) onPersist;
  final ProgressStore progress;
  final Clock clock;
  @override
  final CharacterSex learnerSex;
  final void Function(QuestCard card)? onQuestDone;
  final void Function(String doorwayId)? onEnterDoor;
  final Future<bool?> Function(String promptKey)? onAsk;
  final int Function()? townDayOf;
  final void Function(RoomScriptPreRunSnapshot preRun)? onSleepAtHome;
  final bool Function()? quietModeOf;
  final bool Function()? speechAvailableOf;
  final VoidCallback? onNeutralTone;
  final VoidCallback? onRightTone;

  Map<String, Object?> _worldFlags;
  late final HouseLoopSave _houseSave;
  bool _hasHouseSave = false;
  final List<RoomLine> _lines = [];
  final Set<String> _reported = {};
  final List<String> _justDone = [];
  late int _trackedQuestNumber;
  final Set<String> _gradedInQuest = {};
  final Set<String> _cancelledInQuest = {};
  String? _enteringDoor;
  bool _sleepingAtHome = false;
  bool _heardPendingFlush = false;
  bool _speechUnavailableSession = false;
  String? _lastSyncedScriptHeldId;

  /// The encoding of the room & house memory the last time it was persisted or
  /// restored. A call persists only when the memory now differs from it.
  late String _lastPersisted;

  @override
  HouseLoopSave get houseSave => _houseSave;

  Map<String, Object?> get currentWorldFlags =>
      Map<String, Object?>.of(_worldFlags);

  String get lastPersistedEncoding => _lastPersisted;

  void markPersisted() {
    _lastPersisted = _encodePersistedState();
  }

  /// Syncs direct mutations on [houseSave] back into [currentWorldFlags]
  /// before an awaited persistence pass outside [_run].
  void syncHouseSaveToWorldFlags() {
    _hasHouseSave = true;
    _worldFlags = {
      ..._worldFlags,
      HouseLoopSave.worldFlagKey: _houseSave.toJson(),
    };
  }

  void restorePersisted(Map<String, Object?> flags, String encoded) {
    _worldFlags = Map<String, Object?>.of(flags);
    _lastPersisted = encoded;
    _hasHouseSave =
        _worldFlags.containsKey(HouseLoopSave.worldFlagKey) ||
        !_houseSave.isEmpty;
    _lastSyncedScriptHeldId =
        _houseSave.heldItemId != null && script.heldItem != null
        ? script.heldItem!.itemId
        : null;
    notifyListeners();
  }

  String _encodePersistedState() => jsonEncode({
    'room': script.save(),
    if (_hasHouseSave || !_houseSave.isEmpty) 'house': _houseSave.toJson(),
  });

  void _syncQuestTracking() {
    if (_trackedQuestNumber != _houseSave.questNumber) {
      _trackedQuestNumber = _houseSave.questNumber;
      _gradedInQuest.clear();
      _cancelledInQuest.clear();
    }
  }

  void enter() => _run(() => script.onEnter(this));
  bool tapProp(String id) => _run(() => script.onTapProp(this, id));
  bool tapChair(String id) => _run(() => script.onTapChair(this, id));
  bool tapNpc(String id) => _run(() => script.onTapNpc(this, id));
  bool tapDoor(String id) => _run(() => script.onTapDoor(this, id));
  bool tapSelf() => _run(() => script.onTapSelf(this));
  bool drinkHeld() => _run(() => script.onDrinkHeld(this));
  bool putDownHeld() => _run(() => script.onPutDownHeld(this));
  bool pointAt(String itemId) => _run(() => script.onPointAt(this, itemId));
  void checkTimeout() => _run(() => script.onCheckTimeout(this));
  void wrongRoomEntered(String enteredRoomId) =>
      _run(() => script.onWrongRoomEntered(this, enteredRoomId));
  bool submitSpeechReply({
    required String transcript,
    required bool recognized,
  }) =>
      speechOutcome(transcript: transcript, recognized: recognized) !=
      ScriptSpeechOutcome.cancelled;

  ScriptSpeechOutcome speechOutcome({
    required String transcript,
    required bool recognized,
  }) => _run(
    () => script.onSpeechReply(
      this,
      transcript: transcript,
      recognized: recognized,
    ),
  );
  bool pickQuietBubble(String optionId) =>
      _run(() => script.onQuietBubblePick(this, optionId));
  void notifySpeechAvailable() {
    _speechUnavailableSession = false;
  }

  void notifySpeechUnavailable() {
    _speechUnavailableSession = true;
    _run(() => script.onSpeechUnavailable(this));
  }

  bool pickChoice(String optionId) =>
      _run(() => script.onPickChoice(this, optionId));
  bool tapQuestCard(String id) =>
      _run(() => script.onTapQuestCard(this, id), persist: false);
  void sleepWriteFailed() => _run(() => script.onSleepWriteFailed(this));
  bool sleepLanded() => _run(() => script.onSleepLanded(this));
  void beatStarted(String lineKey) =>
      _run(() => script.onBeatStart(this, lineKey));
  void beatCompleted(String lineKey, {bool recordWrites = true}) => _run(
    () => script.onBeatComplete(this, lineKey, recordWrites: recordWrites),
  );
  bool walkAway() => _run(() => script.onWalkAway(this));
  void notifyQuietModeEnabled() => _run(() => script.onQuietModeEnabled(this));

  /// The idle routine is cosmetic, so it never writes to storage.
  void idle() => _run(() => script.onIdle(this), persist: false);

  T _run<T>(T Function() handler, {bool persist = true}) {
    final preRun = (onSleepAtHome != null && script.mayTriggerSleep)
        ? RoomScriptPreRunSnapshot(
            scriptSave: HouseLoopSave.cloneJsonMap(script.save()),
            houseSaveJson: _houseSave.toJson(),
            worldFlags: HouseLoopSave.cloneJsonMap(_worldFlags),
            lastPersistedEncoding: _lastPersisted,
          )
        : null;
    final result = handler();
    if (_heardPendingFlush) {
      _heardPendingFlush = false;
      progress.flush();
    }
    if (_lines.isNotEmpty) {
      final batch = List<RoomLine>.unmodifiable(_lines);
      _lines.clear();
      onLines(batch);
    }
    final finished = List<String>.of(_justDone);
    _justDone.clear();
    for (final card in script.quests) {
      if (!finished.contains(card.id)) continue;
      onQuestDone?.call(card);
    }
    if (script.dialogueRoomId != null) {
      final savedScript = script.save();
      _houseSave.scriptState
        ..clear()
        ..addAll(savedScript);
    }
    if (!_houseSave.isEmpty) _hasHouseSave = true;
    final heldItem = script.heldItem;
    if (heldItem != null) {
      _lastSyncedScriptHeldId = heldItem.itemId;
      _houseSave.setHeld(
        itemId: heldItem.itemId,
        propId: heldItem.id,
        liquidId: heldItem.liquidId,
        canDrink: heldItem.canDrink,
      );
      _hasHouseSave = true;
    } else if (_lastSyncedScriptHeldId != null) {
      _lastSyncedScriptHeldId = null;
      _houseSave.clearHeld();
    }
    _worldFlags = {
      ..._worldFlags,
      worldFlagKey(script.roomId): script.save(),
      if (_hasHouseSave) HouseLoopSave.worldFlagKey: _houseSave.toJson(),
    };
    final sleeping = _sleepingAtHome;
    _sleepingAtHome = false;
    final effectivePersist = persist && !(sleeping && onSleepAtHome != null);
    final encoded = _encodePersistedState();
    if (effectivePersist && encoded != _lastPersisted) {
      _lastPersisted = encoded;
      onPersist(_worldFlags);
    }
    notifyListeners();
    // Last, because walking through a door may drop this host.
    final door = _enteringDoor;
    _enteringDoor = null;
    if (door != null) onEnterDoor?.call(door);
    if (sleeping && onSleepAtHome != null) {
      onSleepAtHome!.call(
        preRun ??
            RoomScriptPreRunSnapshot(
              scriptSave: HouseLoopSave.cloneJsonMap(script.save()),
              houseSaveJson: _houseSave.toJson(),
              worldFlags: HouseLoopSave.cloneJsonMap(_worldFlags),
              lastPersistedEncoding: _lastPersisted,
            ),
      );
    }
    return result;
  }

  List<TownDialogueRule> _matching(String lineKey) {
    final genderTag = learnerSex == CharacterSex.female ? 'girl' : 'boy';
    bool matchesRoom(TownDialogueRule rule) =>
        rule.criteria['room'] == null ||
        rule.criteria['room'] == script.roomId ||
        (script.dialogueRoomId != null &&
            rule.criteria['room'] == script.dialogueRoomId);
    bool matchesKey(TownDialogueRule rule, String key) =>
        rule.criteria['beat'] == key ||
        rule.criteria['lineKey'] == key ||
        rule.id == key;
    final exact = <TownDialogueRule>[
      for (final rule in pack.dialogueRules)
        if (rule.criteria['event'] == 'quest' &&
            matchesRoom(rule) &&
            matchesKey(rule, lineKey) &&
            (rule.criteria['learnerGender'] == null ||
                rule.criteria['learnerGender'] == genderTag))
          rule,
    ];
    if (exact.isNotEmpty) return exact;
    final genderedKey = '${lineKey}_$genderTag';
    return [
      for (final rule in pack.dialogueRules)
        if (rule.criteria['event'] == 'quest' &&
            matchesRoom(rule) &&
            matchesKey(rule, genderedKey) &&
            (rule.criteria['learnerGender'] == null ||
                rule.criteria['learnerGender'] == genderTag))
          rule,
    ];
  }

  @override
  bool hasLine(String lineKey) => _matching(lineKey).isNotEmpty;

  @override
  void say(
    String lineKey, {
    String? speakerId,
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) {
    final matches = _matching(lineKey);
    if (matches.isEmpty) return;
    var candidates = matches;
    if (speakerId != null) {
      List<TownDialogueRule> spokenBy(String? who) => [
        for (final rule in matches)
          if (rule.criteria['speaker'] == who) rule,
      ];
      final exact = spokenBy(speakerId);
      final anyone = spokenBy(null);
      candidates = exact.isNotEmpty
          ? exact
          : (anyone.isNotEmpty ? anyone : matches);
    }
    // The repeat guard may refuse; a direct tap is still never silent.
    final rule =
        lineDeck.pickRule(
          poolKey: 'quest:${script.roomId}:$lineKey',
          candidates: candidates,
          isTeachingLine: false,
        ) ??
        candidates.first;
    // An arrival line is only heard in passing: it highlights no words.
    final proves = rule.criteria['quest'] == 'arrival'
        ? null
        : rule.criteria['provesWords'];
    final speaker = rule.criteria['speaker'];
    _lines.add(
      RoomLine(
        speakerId: speaker is String
            ? speaker
            : speakerId ?? script.companionId,
        lineKey: lineKey,
        text: rule.template,
        clipId: rule.clipId,
        highlightWordIds: [if (proves is List) ...proves.whereType<String>()],
        asksForAction: asksForAction,
        recordOnComplete: recordOnComplete,
      ),
    );
  }

  @override
  bool openForSpeaking(String itemId) {
    final key = _progressKey(itemId);
    if (key == null) return false;
    return progress.openForSpeaking(key);
  }

  @override
  int mouthAttempts(String itemId) {
    final key = _progressKey(itemId);
    if (key == null) return 0;
    return progress.word(key)?.mouth.n ?? 0;
  }

  @override
  int mouthCorrect(String itemId) {
    final key = _progressKey(itemId);
    if (key == null) return 0;
    return progress.word(key)?.mouth.bien ?? 0;
  }

  @override
  bool get speaksInStories => progress.setting('habla') != 0;

  @override
  bool get isQuietMode => quietModeOf?.call() ?? false;

  @override
  bool get isSpeechAvailable =>
      !_speechUnavailableSession && (speechAvailableOf?.call() ?? true);

  @override
  void gradeMouth(String itemId, {required bool ok}) {
    final key = _progressKey(itemId);
    if (key == null) return;
    progress.answer(key, Skill.mouth, ok: ok);
  }

  @override
  void sayUnrecognized(String speakerId) {
    final preferredId = 'rule_a1_asr_$speakerId';
    TownDialogueRule? preferred;
    TownDialogueRule? fallback;
    for (final rule in pack.dialogueRules) {
      if (rule.criteria['event'] != 'unrecognized' ||
          rule.criteria['level'] != 'a1' ||
          rule.criteria['speaker'] != speakerId) {
        continue;
      }
      if (rule.id == preferredId) {
        preferred = rule;
        break;
      }
      fallback ??= rule;
    }
    final chosen = preferred ?? fallback;
    if (chosen == null) return;
    _lines.add(
      RoomLine(
        speakerId: speakerId,
        lineKey: chosen.id,
        text: chosen.template,
        clipId: chosen.clipId,
        recordOnComplete: false,
      ),
    );
  }

  @override
  void playNeutralTone() => onNeutralTone?.call();

  @override
  void playRightTone() => onRightTone?.call();

  @override
  void resetReportedQuests() {
    _reported.clear();
    _justDone.clear();
  }

  String? _progressKey(String itemId) {
    final item = pack.items[itemId];
    if (item != null && item.progressKey.isNotEmpty) return item.progressKey;
    final lower = itemId.trim().toLowerCase();
    if (lower.isEmpty) return null;
    final matches = pack.itemsForProgressKey(lower);
    if (matches.isNotEmpty) return matches.first.progressKey;
    return null;
  }

  @override
  WordPhase wordPhase(String itemId) {
    _syncQuestTracking();
    final key = _progressKey(itemId);
    if (key == null) return WordPhase.fresh;
    final nowMs = clock.nowMs();
    final rec = progress.word(key);
    final ear = rec?.ear;
    if (ear != null && ear.aparcada > nowMs) return WordPhase.parked;

    final recheck = progress.needsSessionRecheck(key);
    final isDue = progress.due(Skill.ear, at: nowMs).contains(key);
    final blockedThisQuest =
        _gradedInQuest.contains(key) || _cancelledInQuest.contains(key);
    final entry = _houseSave.taughtLedger[key];
    final helpedJustNowInQuest =
        entry != null &&
        entry.quest == _houseSave.questNumber &&
        (nowMs - entry.atMs) < checkTimeGapMs;

    final isStageKnown = (ear?.etapa ?? 0) >= 2;
    final isPresumed = ear?.presunta != null && ear!.presunta != 0;

    if (recheck || (progress.isMet(key) && !isStageKnown && !isPresumed)) {
      if (ear != null && ear.n > 0 && ear.due > nowMs) return WordPhase.taught;
      if (blockedThisQuest || helpedJustNowInQuest) return WordPhase.taught;
      if (entry == null) return WordPhase.check;
      final questGap = _houseSave.questNumber - entry.quest;
      final timeGapMs = nowMs - entry.atMs;
      if (questGap >= checkQuestGap || timeGapMs >= checkTimeGapMs) {
        return WordPhase.check;
      }
      return WordPhase.taught;
    }

    if (isDue) {
      if (blockedThisQuest || helpedJustNowInQuest) return WordPhase.taught;
      return WordPhase.check;
    }

    if (isStageKnown || isPresumed) {
      return WordPhase.known;
    }
    return WordPhase.fresh;
  }

  @override
  void taught(String itemId) {
    _syncQuestTracking();
    final key = _progressKey(itemId);
    if (key == null) return;
    if (progress is TownProgressStore) {
      (progress as TownProgressStore).markMet(key);
      progress.heard(key);
      progress.flush();
    } else {
      progress.answer(key, Skill.ear, ok: true, intro: true);
    }
    _houseSave.stampTaught(
      key,
      quest: _houseSave.questNumber,
      atMs: clock.nowMs(),
    );
    _hasHouseSave = true;
  }

  @override
  void metContext(String itemId, {bool hear = true}) {
    _syncQuestTracking();
    final key = _progressKey(itemId);
    if (key == null) return;
    if (progress is TownProgressStore) {
      (progress as TownProgressStore).markMet(key);
    } else {
      progress.answer(key, Skill.ear, ok: true, intro: true);
    }
    if (hear) {
      progress.heard(key);
    }
    progress.flush();
  }

  @override
  void heardInLine(String itemId) {
    final key = _progressKey(itemId);
    if (key == null) return;
    progress.heard(key);
    _heardPendingFlush = true;
  }

  @override
  void sleepAtHome() {
    _sleepingAtHome = true;
  }

  @override
  void cancelCheckForQuest(String itemId) {
    _syncQuestTracking();
    final key = _progressKey(itemId);
    if (key == null) return;
    _cancelledInQuest.add(key);
  }

  @override
  void checked(String itemId, {required bool passed, bool spoken = false}) {
    _syncQuestTracking();
    final key = _progressKey(itemId);
    if (key == null) return;
    if (_gradedInQuest.contains(key) || _cancelledInQuest.contains(key)) return;
    if (wordPhase(itemId) != WordPhase.check) return;
    _gradedInQuest.add(key);
    progress.answer(key, Skill.ear, ok: passed);
    if (passed && spoken) {
      progress.answer(key, Skill.mouth, ok: true);
    }
    if (!passed) {
      _houseSave.stampTaught(
        key,
        quest: _houseSave.questNumber,
        atMs: clock.nowMs(),
      );
      _hasHouseSave = true;
    }
  }

  @override
  void done(String questId) {
    if (_reported.add(questId)) _justDone.add(questId);
  }

  @override
  void enterDoor(String doorwayId) => _enteringDoor = doorwayId;

  @override
  Future<bool?> ask(String promptKey) =>
      onAsk?.call(promptKey) ?? Future<bool?>.value();

  @override
  RoomWorld get world => RoomWorld(
    pack: pack,
    flags: Map.unmodifiable(_worldFlags),
    townDay: townDayOf?.call() ?? 0,
  );
}
