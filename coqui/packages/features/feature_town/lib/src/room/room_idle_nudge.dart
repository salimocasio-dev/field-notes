import 'dart:async';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/room_lines.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// The calm nudge after the learner has been idle: a scripted room's calm
/// escalating cue, or the A1 companion beckoning to the next thing.
final class RoomIdleNudge {
  RoomIdleNudge(this.host, this.session, {this.onClearWordMeaning});

  final RoomScreenHost host;
  final RoomSession session;
  final VoidCallback? onClearWordMeaning;

  Timer? _timer;
  bool _waitingForSettle = false;
  bool _pendingCheckTimeoutOnSettle = false;
  bool _wavedThisStep = false;
  bool _wordGlossPaused = false;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  bool get _isMicActive =>
      session.activeSpeechTurn != null ||
      session.micState == NocheMicState.listening ||
      session.micState == NocheMicState.thinking;

  /// Pauses the idle/check countdown while a word-meaning popup is open.
  void pauseForWordGloss() {
    _wordGlossPaused = true;
    _timer?.cancel();
    _timer = null;
  }

  /// Resumes and resets the idle/check countdown when a word-meaning popup closes.
  void resumeAfterWordGloss() {
    if (!_wordGlossPaused) return;
    _wordGlossPaused = false;
    reset();
  }

  /// Stops the pending nudge.
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _waitingForSettle = false;
    _pendingCheckTimeoutOnSettle = false;
  }

  /// Records a learner tap: clears active escalation and restarts the idle clock.
  void recordUserTap() {
    session.hasEverTapped = true;
    session.companionIdleWaveActive = false;
    session.idleEscalationStage = 0;
    _wavedThisStep = false;
    _pendingCheckTimeoutOnSettle = false;
    reset();
  }

  /// Arms the scripted idle countdown once audio and companion walk settle.
  void onActivitySettled() {
    if (_wordGlossPaused ||
        !_waitingForSettle ||
        !host.hasActiveScript ||
        !host.mounted) {
      return;
    }
    if (host.audio.isBusy || host.isCompanionWalking || _isMicActive) {
      return;
    }
    _waitingForSettle = false;
    if (_pendingCheckTimeoutOnSettle) {
      _pendingCheckTimeoutOnSettle = false;
      if (host.activeScript?.checkTimeout != null) {
        _handleScriptedCheckTimeout();
        return;
      }
    }
    _armScriptedStage1();
  }

  void reset() {
    cancel();
    if (_wordGlossPaused) return;
    if (host.hasActiveScript) {
      if (!host.mounted) return;
      if (host.audio.isBusy || host.isCompanionWalking || _isMicActive) {
        _waitingForSettle = true;
        return;
      }
      _armScriptedStage1();
      return;
    }
    if (!host.mounted || !host.isA1KidMode || host.activeCompanionId == null) {
      return;
    }
    if (host.effectiveActivePrompt != null ||
        host.isSleepTransitionActive ||
        host.isItemsDrawerOpen) {
      return;
    }
    _timer = Timer(host.idleNudgeDelay, _handleIdleNudge);
  }

  void _armScriptedStage1() {
    if (!host.hasActiveScript) return;
    final roomHost = host.roomHost;
    if (_wordGlossPaused || !host.mounted || roomHost == null) return;
    // The opening has its own paused, one-shot greeting. No idle escalation.
    if (session.tips?.awaitingGreeting == true) return;
    final checkDelay =
        roomHost.script.checkTimeout ??
        (roomHost.script.doorMode == HouseDoorMode.unhelped
            ? HouseDoorGuide.unhelpedTimeout
            : null);
    if (checkDelay != null) {
      _timer = Timer(checkDelay, _handleScriptedCheckTimeout);
      return;
    }
    final half = host.idleNudgeDelay ~/ 2;
    _timer = Timer(half, _handleScriptedStage1);
  }

  void _handleScriptedCheckTimeout() {
    if (!host.hasActiveScript) return;
    final roomHost = host.roomHost;
    final bundle = _bundle;
    if (_wordGlossPaused ||
        !host.mounted ||
        roomHost == null ||
        bundle == null) {
      return;
    }
    if (_isMicActive) {
      cancel();
      _waitingForSettle = true;
      return;
    }
    if (host.audio.isBusy || host.isCompanionWalking) {
      _waitingForSettle = true;
      _pendingCheckTimeoutOnSettle = true;
      return;
    }
    roomHost.checkTimeout();
    if (!identical(host.roomHost, roomHost)) return;
    host.syncCompanionToRoomPlay(bundle);
    host.update(() => host.render());
    reset();
  }

  void _handleScriptedStage1() {
    if (!host.mounted || !host.hasActiveScript) return;
    if (host.audio.isBusy || host.isCompanionWalking || _isMicActive) {
      _waitingForSettle = true;
      return;
    }
    session.idleEscalationStage = 1;
    host.update(() => host.render());
    final delay = host.idleNudgeDelay;
    final remaining = delay - (delay ~/ 2);
    _timer = Timer(remaining, _handleScriptedStage2);
  }

  void _handleScriptedStage2() {
    if (!host.hasActiveScript) return;
    final roomHost = host.roomHost;
    final bundle = _bundle;
    if (!host.mounted || roomHost == null || bundle == null) return;
    if (host.audio.isBusy || host.isCompanionWalking) {
      _waitingForSettle = true;
      return;
    }
    session.idleEscalationStage = 2;
    final script = roomHost.script;
    if (script.highlightTargetId != null && !_wavedThisStep) {
      _wavedThisStep = true;
      session.companionIdleWaveActive = true;
      _speakScriptedBeckon(bundle);
      host.update(() => host.render());
      if (!session.hasEverTapped) {
        final finalWait = (host.idleNudgeDelay * 3) ~/ 5;
        _timer = Timer(finalWait, _handleScriptedStage3);
      } else {
        _timer = Timer(host.idleNudgeDelay, _handleRoomIdle);
      }
      return;
    }
    _handleRoomIdle();
  }

  void _handleScriptedStage3() {
    if (!host.mounted || !host.hasActiveScript || session.hasEverTapped) return;
    session.idleEscalationStage = 3;
    host.update(() => host.render());
  }

  void _speakScriptedBeckon(TownRoomVisualBundle bundle) {
    final script = host.activeScript;
    if (script == null ||
        script.suppressIdleBeckonSpeech ||
        script.speechPrompt != null) {
      return;
    }
    final pack = host.services.townPack;
    final companionId = host.activeCompanionId;
    final companion = (pack != null && companionId != null)
        ? pack.npcs[companionId]
        : null;
    if (pack == null || companion == null) return;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: host.services.progress,
    );
    final questBeckon = <({TownDialogueRule rule, int score, bool hasClip})>[];
    for (final r in pack.dialogueRules) {
      if (r.dueWordSlot != null || r.template.contains('{')) continue;
      final c = r.criteria;
      if (!RoomLines.matchesSpeakerOrRole(c, companion)) continue;
      final clipRecorded =
          RoomLines.nonEmpty(r.clipId) != null &&
          RoomLines.isClipRecorded(
            pack,
            r.clipId,
            unrecordedClipIds: _prompts.unrecordedClipIds,
          );
      if (!clipRecorded) continue;
      if (c['event'] == 'quest' &&
          (c['beat'] == 'idle_beckon' || c['quest'] == 'idle_beckon') &&
          (c['room'] == null || c['room'] == bundle.layout.id)) {
        questBeckon.add((rule: r, score: 20, hasClip: true));
      }
    }
    if (questBeckon.isEmpty) return;
    final rule = RoomLines.pickScored(
      questBeckon,
      poolKey: 'scripted_idle_beckon:${bundle.layout.id}:${companion.id}',
      lineDeck: _prompts.lineDeck,
      activeStageOrder: stageOrder,
    );
    if (rule == null) return;
    final text = rule.template.trim();
    final clipId = rule.clipId;
    if (text.isNotEmpty) {
      session.companionWarmActive = true;
      session.companionPokeText = text;
      session.lastDialogueSpeakerId = companion.id;
      host.showCaption();
    }
    if (clipId != null && clipId.trim().isNotEmpty) {
      host.sayClip(clipId, fallbackText: text.isNotEmpty ? text : null);
    }
  }

  void _handleRoomIdle() {
    if (!host.hasActiveScript) return;
    final roomHost = host.roomHost;
    final bundle = _bundle;
    if (!host.mounted || roomHost == null || bundle == null) return;
    session.companionIdleWaveActive = false;
    roomHost.idle();
    host.syncCompanionToRoomPlay(bundle);
    host.update(() => host.render());
    if (_wavedThisStep && session.hasEverTapped) {
      _timer = Timer(host.idleNudgeDelay, _handleRoomIdle);
    }
  }

  void _handleIdleNudge() {
    if (host.hasActiveScript) return;
    if (!host.mounted ||
        !host.isA1KidMode ||
        host.effectiveActivePrompt != null ||
        host.isSleepTransitionActive ||
        host.isItemsDrawerOpen) {
      return;
    }
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    final bundle = _bundle;
    final companionId = host.activeCompanionId;
    final companion = companionId != null ? pack?.npcs[companionId] : null;
    if (snapshot == null ||
        pack == null ||
        bundle == null ||
        companion == null) {
      return;
    }

    final due = _prompts.nextInRoomReview(
      pack,
      snapshot,
      bundle.layout,
      progress: host.services.progress,
      nowMs: host.services.clock.nowMs,
    );
    final nextItem =
        due?.item ??
        TownA1Teacher.nextUnmetRoomItem(
          pack: pack,
          layout: bundle.layout,
          progress: host.services.progress,
          introducedItemIds: _prompts.introducedItemIds,
          preferUnintroduced: true,
          avoidDoorwayOverlap: true,
        );
    final topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    final doorwayId = nextItem == null
        ? TownA1Teacher.doorwayForNeedOrNextRoom(
            pack: pack,
            layout: bundle.layout,
            progress: host.services.progress,
            activeNeed: topNeed,
          )
        : null;
    if (nextItem == null && doorwayId == null) return;

    host.leadCompanionToTarget(
      bundle: bundle,
      targetItemId: nextItem?.id,
      targetDoorwayId: doorwayId,
    );
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: host.services.progress,
    );
    final beckonRule = TownA1Teacher.selectBeckonOrMoveRule(
      pack: pack,
      speaker: companion,
      room: bundle.layout,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      lineDeck: _prompts.lineDeck,
      activeStageOrder: stageOrder,
      forbiddenTargetItem: nextItem,
    );

    final text = beckonRule?.template.trim() ?? '';
    final clipId = beckonRule?.clipId;
    _prompts.beckoningActive = true;
    _prompts.comeCueIntroduced = TownA1Teacher.cueIntroducesComeVerb(
      pack: pack,
      rule: beckonRule,
      spokenText: text,
    );
    _prompts.guidanceBeat = TownA1GuidanceBeat(
      mode: nextItem != null
          ? TownA1TeachingMode.introduce
          : TownA1TeachingMode.needGuidance,
      text: text,
      clipId: clipId,
      targetItemId: nextItem?.id,
      targetDoorwayId: doorwayId,
      isRoomGreeting: false,
      introducesComeVerb: _prompts.comeCueIntroduced,
    );
    if (text.isNotEmpty) {
      if (session.companionPokeText != text) {
        onClearWordMeaning?.call();
      }
      session.companionWarmActive = true;
      session.companionPokeText = text;
      session.lastDialogueSpeakerId = companion.id;
    } else {
      onClearWordMeaning?.call();
      session.companionWarmActive = false;
      session.companionPokeText = null;
    }
    if (clipId != null && clipId.trim().isNotEmpty) {
      host.sayClip(clipId);
    }
    host.update(() => host.render());
    reset();
  }
}
