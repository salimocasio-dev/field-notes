import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter/foundation.dart';

/// Runs one [RoomScript]: turns its line keys and words into [RoomLine]s,
/// marks quest words, persists after every call, and tells listeners.
class RoomScriptHost extends ChangeNotifier implements RoomCtx {
  RoomScriptHost({
    required this.script,
    required this.pack,
    required this.lineDeck,
    required Map<String, Object?> worldFlags,
    required this.onLines,
    required this.onPersist,
    required this.markWordMet,
    this.onQuestDone,
    this.onEnterDoor,
    this.onAsk,
  }) : _worldFlags = Map.of(worldFlags) {
    final saved = _worldFlags[worldFlagKey(script.roomId)];
    if (saved is Map) script.restore(Map<String, Object?>.from(saved));
    _lastPersisted = jsonEncode(script.save());
  }

  /// Key used inside `TownSave.worldFlags` for room [roomId].
  static String worldFlagKey(String roomId) => 'quest.$roomId';

  final RoomScript script;
  final TownPack pack;
  final TownA1LineDeck lineDeck;

  /// Receives every line one call queued, as one batch.
  final void Function(List<RoomLine> lines) onLines;

  /// Receives the world flags to store after a call.
  final void Function(Map<String, Object?> nextWorldFlags) onPersist;
  final void Function(String wordId) markWordMet;
  final void Function(QuestCard card)? onQuestDone;
  final void Function(String doorwayId)? onEnterDoor;
  final Future<bool?> Function(String promptKey)? onAsk;

  Map<String, Object?> _worldFlags;
  final List<RoomLine> _lines = [];
  final Set<String> _reported = {};
  final List<String> _justDone = [];
  String? _enteringDoor;

  /// The encoding of the room's memory the last time it was persisted or
  /// restored. A call persists only when the memory now differs from it.
  late String _lastPersisted;

  void enter() => _run(() => script.onEnter(this));
  bool tapProp(String id) => _run(() => script.onTapProp(this, id));
  bool tapChair(String id) => _run(() => script.onTapChair(this, id));
  bool tapNpc(String id) => _run(() => script.onTapNpc(this, id));
  bool tapDoor(String id) => _run(() => script.onTapDoor(this, id));
  bool tapSelf() => _run(() => script.onTapSelf(this));
  bool drinkHeld() => _run(() => script.onDrinkHeld(this));
  bool putDownHeld() => _run(() => script.onPutDownHeld(this));
  bool pointAt(String itemId) => _run(() => script.onPointAt(this, itemId));

  /// The idle routine is cosmetic, so it never writes to storage.
  void idle() => _run(() => script.onIdle(this), persist: false);

  T _run<T>(T Function() handler, {bool persist = true}) {
    final result = handler();
    if (_lines.isNotEmpty) {
      final batch = List<RoomLine>.unmodifiable(_lines);
      _lines.clear();
      onLines(batch);
    }
    final finished = List<String>.of(_justDone);
    _justDone.clear();
    for (final card in script.quests) {
      if (!finished.contains(card.id)) continue;
      card.provesWordIds.forEach(markWordMet);
      onQuestDone?.call(card);
    }
    _worldFlags = {..._worldFlags, worldFlagKey(script.roomId): script.save()};
    final encoded = jsonEncode(script.save());
    if (persist && encoded != _lastPersisted) {
      _lastPersisted = encoded;
      onPersist(_worldFlags);
    }
    notifyListeners();
    // Last, because walking through a door may drop this host.
    final door = _enteringDoor;
    _enteringDoor = null;
    if (door != null) onEnterDoor?.call(door);
    return result;
  }

  List<TownDialogueRule> _matching(String lineKey) => [
    for (final rule in pack.dialogueRules)
      if (rule.criteria['event'] == 'quest' &&
          (rule.criteria['room'] == null ||
              rule.criteria['room'] == script.roomId) &&
          (rule.criteria['beat'] == lineKey ||
              rule.criteria['lineKey'] == lineKey ||
              rule.id == lineKey))
        rule,
  ];

  @override
  bool hasLine(String lineKey) => _matching(lineKey).isNotEmpty;

  @override
  void say(String lineKey, {String? speakerId, bool asksForAction = false}) {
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
    // An arrival line is only heard in passing: it marks no words.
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
        provesWordIds: [if (proves is List) ...proves.whereType<String>()],
        asksForAction: asksForAction,
      ),
    );
  }

  @override
  void sayWord(String wordId, {String? speakerId, bool asksForAction = false}) {
    final item = pack.items[wordId];
    final clipId = item?.forms['clipId'];
    if (item == null || clipId == null || clipId.isEmpty) return;
    _lines.add(
      RoomLine(
        speakerId: speakerId,
        wordId: wordId,
        text: _wordLabel(item),
        clipId: clipId,
        provesWordIds: [wordId],
        asksForAction: asksForAction,
      ),
    );
  }

  /// The label a free tap on [item] shows: article and singular form. The same
  /// rule as the room screen's teacher, which `play/` may not import.
  static String _wordLabel(TownItem item) {
    String? form(String key) {
      final value = item.forms[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    final article = form('article');
    final singular = form('singular');
    if (article == null || singular == null) return singular ?? item.lemma;
    final prefixed = singular.toLowerCase().startsWith(
      '${article.toLowerCase()} ',
    );
    return prefixed ? singular : '$article $singular';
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
  RoomWorld get world =>
      RoomWorld(pack: pack, flags: Map.unmodifiable(_worldFlags));
}
