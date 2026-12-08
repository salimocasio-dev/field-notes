import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// The calm nudge after the learner has been idle: a scripted room's own idle
/// routine, or the A1 companion beckoning to the next thing.
final class RoomIdleNudge {
  RoomIdleNudge(this.host, this.session);

  final RoomScreenHost host;
  final RoomSession session;

  Timer? _timer;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  /// Stops the pending nudge.
  void cancel() => _timer?.cancel();

  void reset() {
    cancel();
    if (host.roomHost != null) {
      // A scripted room has its own calm routine instead of the A1 nudge.
      if (host.mounted) {
        _timer = Timer(host.idleNudgeDelay, _handleRoomIdle);
      }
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

  void _handleRoomIdle() {
    final roomHost = host.roomHost;
    final bundle = _bundle;
    if (!host.mounted || roomHost == null || bundle == null) return;
    roomHost.idle();
    host.syncCompanionToRoomPlay(bundle);
    host.update(() => host.render());
    reset();
  }

  void _handleIdleNudge() {
    if (host.roomHost != null) return;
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
      session.companionWarmActive = true;
      session.companionPokeText = text;
      session.lastDialogueSpeakerId = companion.id;
    } else {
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
