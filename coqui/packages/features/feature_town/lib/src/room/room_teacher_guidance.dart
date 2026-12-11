import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_replay_persistence.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';

/// Where the A1 teacher points the learner: the guidance on entering a room
/// and the guidance after a tap on a need badge.
final class RoomTeacherGuidance {
  RoomTeacherGuidance(
    this.host,
    this.session,
    this.flow,
    this.idleNudge,
    this.speech,
  );

  final RoomScreenHost host;
  final RoomSession session;
  final RoomTeacherFlow flow;
  final RoomIdleNudge idleNudge;
  final RoomSpeechTurn speech;

  /// NPC roles that count as family.
  static const Set<String> familyRoles = {
    'family',
    'father',
    'mother',
    'grandmother',
    'grandfather',
    'sister',
    'brother',
    'parent',
    'guardian',
  };

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void maybeTriggerA1RoomEntryGuidance({
    required bool canSetState,
    bool roomChanged = false,
  }) {
    final snapshot = _snapshot;
    if (!host.isA1KidMode ||
        host.hasActiveScript ||
        snapshot == null ||
        RoomReplayPersistence.pendingReplayRedirectRoomId(
              host.worldFlags,
              currentRoomId: snapshot.currentRoomId,
            ) !=
            null) {
      return;
    }
    final companionId = host.activeCompanionId;
    final pack = host.services.townPack;
    final bundle = _bundle;
    if (companionId == null ||
        pack == null ||
        bundle == null ||
        snapshot.activePrompt != null ||
        host.activeArrivalPlan != null ||
        _prompts.lastAutoGreetedRoomKey == host.loadedRoomKey) {
      return;
    }
    final companion = pack.npcs[companionId];
    if (companion == null) return;
    _prompts.lastAutoGreetedRoomKey = host.loadedRoomKey;
    _prompts.lineDeck.syncActiveNeeds(
      snapshot.areaNeeds,
      slumpTier: snapshot.slumpTier,
    );
    if (roomChanged) {
      final presentNpcs = TownA1Layer.npcsForRoom(
        pack: pack,
        snapshot: snapshot,
        layout: bundle.layout,
        isA1KidMode: true,
        lifeStage: host.resolvedLifeStage(),
        worldFlags: host.worldFlags,
        houseLoopActive: host.hasActiveScript,
      );
      final hasOtherFamily = presentNpcs.any(
        (n) => n.id != companion.id && familyRoles.contains(n.role),
      );
      if (hasOtherFamily) {
        final helloItem = pack.items['phrase_hello'];
        if (helloItem != null &&
            !TownA1Layer.isItemMetInProgress(
              host.services.progress,
              helloItem,
            )) {
          final metKey = TownA1Layer.recordItemMetInProgress(
            host.services.progress,
            helloItem,
          );
          if (metKey != null) {
            _prompts.sessionRecheckIds.add(metKey);
          }
        }
      }
    }
    final beat = TownA1Teacher.buildRoomEntryBeat(
      pack: pack,
      snapshot: snapshot,
      layout: bundle.layout,
      companion: companion,
      progress: host.services.progress,
      introducedItemIds: _prompts.introducedItemIds,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      nowMs: host.services.clock.nowMs(),
      localRecheckIds: _prompts.sessionRecheckIds,
      lineDeck: _prompts.lineDeck,
    );
    if (beat == null) return;
    _prompts.guidanceBeat = beat;
    if (beat.isWordModeled && beat.targetItemId != null) {
      _prompts.introducedItemIds.add(beat.targetItemId!);
    }
    if (beat.text.isNotEmpty) {
      session.companionWarmActive = true;
      session.companionPokeText = beat.text;
      session.lastDialogueSpeakerId = companion.id;
    } else {
      session.companionWarmActive = false;
      session.companionPokeText = null;
    }
    if (!host.services.reduceMotion || roomChanged || !beat.isRoomGreeting) {
      if (beat.mode == TownA1TeachingMode.introduce &&
          beat.targetItemId != null) {
        host.leadCompanionToTarget(
          bundle: bundle,
          targetItemId: beat.targetItemId,
        );
        _prompts.comeCueIntroduced = false;
      } else if (beat.targetDoorwayId != null) {
        host.leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: beat.targetDoorwayId,
        );
        _prompts.beckoningActive = true;
        _prompts.comeCueIntroduced =
            beat.introducesComeVerb ||
            TownA1Teacher.cueIntroducesComeVerb(
              pack: pack,
              spokenText: beat.text,
            );
      } else {
        _prompts.comeCueIntroduced = false;
      }
    } else {
      _prompts.comeCueIntroduced = false;
    }
    final targetItem = beat.targetItemId != null
        ? pack.items[beat.targetItemId!]
        : null;
    if (beat.clipId != null && beat.clipId!.isNotEmpty) {
      host.sayClip(
        beat.clipId,
        fallbackClipId: targetItem?.forms['clipId'],
        fallbackText: targetItem != null
            ? TownA1Teacher.spokenItemLabel(targetItem)
            : null,
      );
    }
    if (canSetState) {
      host.update(() => host.render());
    } else {
      host.render(notifyPaint: false);
    }
  }

  void handleTapNeedBadge(NeedArea area) {
    idleNudge.reset();
    final engine = host.services.townEngine;
    if (engine != null && engine.state.activePrompt != null) {
      speech.cancel();
      engine.dispatch(const WalkAway());
      host.snapshot = engine.state;
      if (_snapshot?.activePrompt != null) {
        return;
      }
    }
    speech.cancel();
    _prompts.clearLocalPrompt();
    session.heldCorrectionItemId = null;
    session.counterPlacedItemId = null;
    session.previewedQuietOptionId = null;
    session.micState = NocheMicState.ready;
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    final layout = bundle.layout;

    final inRoomReview = _prompts.nextInRoomReview(
      pack,
      snapshot,
      layout,
      progress: host.services.progress,
      nowMs: host.services.clock.nowMs,
      preferredArea: area,
    );
    if (inRoomReview != null && inRoomReview.item.area == area) {
      flow.startTeacherReviewPrompt(pack: pack, review: inRoomReview);
      return;
    }

    final kidMode = host.isA1KidMode;
    final badges = TownA1Layer.actionableNeedBadges(
      pack: pack,
      snapshot: snapshot,
      progress: host.services.progress,
      nowMs: host.services.clock.nowMs(),
      localRecheckIds: _prompts.sessionRecheckIds,
      unlockedStages: host.unlockedStages,
      suppressBillsNeed: kidMode,
    );
    final targetRoomIds = <String>{
      for (final b in badges)
        if (b.area == area) ...b.targetRoomIds,
    };
    final unlockedRoomIds = TownA1Layer.unlockedRoomIds(
      pack: pack,
      snapshot: snapshot,
      progress: host.services.progress,
      unlockedStages: host.unlockedStages,
    );
    final doorwayId =
        TownA1Teacher.doorwayTowardRooms(
          pack: pack,
          layout: layout,
          targetRoomIds: targetRoomIds,
          unlockedRoomIds: unlockedRoomIds,
        ) ??
        TownA1Teacher.doorwayForNeedOrNextRoom(
          pack: pack,
          layout: layout,
          progress: host.services.progress,
          activeNeed: area,
        );

    final companionId = host.activeCompanionId;
    final companion = companionId != null ? pack.npcs[companionId] : null;
    if (companion != null) {
      session.lastDialogueSpeakerId = companion.id;
      final rule =
          TownA1Teacher.selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: area,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: _prompts.unrecordedClipIds,
          ) ??
          TownA1Layer.selectGreetingRule(
            pack: pack,
            npc: companion,
            timeBlock: snapshot.timeBlock,
            buildingId: snapshot.currentBuildingId,
            roomId: layout.id,
            learnerLevel: snapshot.learnerLevel,
            unrecordedClipIds: _prompts.unrecordedClipIds,
          ) ??
          TownA1Layer.selectWarmPokeRule(pack: pack, companion: companion);
      final beatText = rule?.template ?? TownWording.companionWarmFallback;
      final beat = TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: beatText,
        clipId: rule?.clipId,
        targetDoorwayId: doorwayId,
        activeNeed: area,
        introducesComeVerb: TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          rule: rule,
          spokenText: beatText,
        ),
      );
      flow.applyTeacherGuidanceBeat(
        beat,
        companion,
        pack: pack,
        canSetState: true,
      );
      return;
    }

    host.update(() {
      _prompts.guidanceBeat = TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: '',
        targetDoorwayId: doorwayId,
        activeNeed: area,
      );
      host.render();
    });
  }
}
