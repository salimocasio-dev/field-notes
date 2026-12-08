import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// What Mamá does next when the learner taps them and no prompt is on screen.
final class RoomMamaBeats {
  RoomMamaBeats(this.host, this.session, this.flow);

  final RoomScreenHost host;
  final RoomSession session;
  final RoomTeacherFlow flow;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void advanceMamaTeacherBeat(
    TownPack pack,
    TownNpc companion, {
    TownEvent? event,
    required bool canSetState,
  }) {
    final snapshot = _snapshot;
    final bundle = _bundle;
    if (snapshot == null || bundle == null) return;
    final layout = bundle.layout;
    final progress = host.services.progress;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: progress,
    );
    _prompts.lineDeck.syncActiveNeeds(
      snapshot.areaNeeds,
      slumpTier: snapshot.slumpTier,
    );
    var effectiveNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    if (effectiveNeed == null && snapshot.slumpTier != SlumpTier.none) {
      effectiveNeed = NeedArea.tired;
    }

    if (effectiveNeed != null) {
      final alreadySpoken = _prompts.lineDeck.hasSpokenNeedCue(effectiveNeed);
      final candidate = TownA1Teacher.needItemInRoom(
        pack: pack,
        layout: layout,
        need: effectiveNeed,
      );
      final unmetNeedItem =
          (candidate != null &&
              TownA1Teacher.isAskablePhysicalProp(
                item: candidate,
                layout: layout,
              ) &&
              !TownA1Layer.isItemMetInProgress(progress, candidate))
          ? candidate
          : null;
      final review = unmetNeedItem == null
          ? _prompts.nextInRoomReview(
              pack,
              snapshot,
              layout,
              progress: host.services.progress,
              nowMs: host.services.clock.nowMs,
              preferredArea: effectiveNeed,
            )
          : null;

      if (alreadySpoken) {
        if (review != null && review.item.area == effectiveNeed) {
          flow.startTeacherReviewPrompt(
            pack: pack,
            review: review,
            canSetState: canSetState,
          );
          return;
        }
        final roomTarget =
            unmetNeedItem ??
            TownA1Teacher.nextUnmetRoomItem(
              pack: pack,
              layout: layout,
              progress: progress,
              introducedItemIds: _prompts.introducedItemIds,
              preferUnintroduced: true,
              avoidDoorwayOverlap: true,
            );
        if (roomTarget != null) {
          if (!_prompts.introducedItemIds.contains(roomTarget.id)) {
            _prompts.introducedItemIds.add(roomTarget.id);
            final introBeat = TownA1Teacher.buildIntroduceBeat(
              pack: pack,
              companion: companion,
              layout: layout,
              targetItem: roomTarget,
              unrecordedClipIds: _prompts.unrecordedClipIds,
              lineDeck: _prompts.lineDeck,
              activeStageOrder: stageOrder,
            );
            flow.applyTeacherGuidanceBeat(
              introBeat,
              companion,
              fallbackEvent: event,
              pack: pack,
              canSetState: canSetState,
              moveToTarget: false,
            );
            return;
          }
          flow.startTeacherListeningPrompt(
            pack: pack,
            targetItem: roomTarget,
            isIntro: true,
            canSetState: canSetState,
          );
          return;
        }
        if (review != null) {
          flow.startTeacherReviewPrompt(
            pack: pack,
            review: review,
            canSetState: canSetState,
          );
          return;
        }
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: stageOrder,
          needCueAlreadySpoken: true,
        );
        flow.applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      final hasNeedCue =
          TownA1Teacher.selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: effectiveNeed,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: _prompts.unrecordedClipIds,
          ) !=
          null;
      if (hasNeedCue &&
          (unmetNeedItem != null ||
              (review != null && review.item.area == effectiveNeed))) {
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: stageOrder,
        );
        flow.applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      final needDoorway = TownA1Teacher.doorwayForNeedOrNextRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        activeNeed: effectiveNeed,
      );
      if (needDoorway != null) {
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: stageOrder,
        );
        flow.applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      if (review != null && review.item.area == effectiveNeed) {
        flow.startTeacherReviewPrompt(
          pack: pack,
          review: review,
          canSetState: canSetState,
        );
        return;
      }

      final roomTarget =
          unmetNeedItem ??
          TownA1Teacher.nextUnmetRoomItem(
            pack: pack,
            layout: layout,
            progress: progress,
            introducedItemIds: _prompts.introducedItemIds,
            preferUnintroduced: true,
            avoidDoorwayOverlap: true,
          );
      if (roomTarget != null) {
        if (!_prompts.introducedItemIds.contains(roomTarget.id)) {
          _prompts.introducedItemIds.add(roomTarget.id);
          final introBeat = TownA1Teacher.buildIntroduceBeat(
            pack: pack,
            companion: companion,
            layout: layout,
            targetItem: roomTarget,
            unrecordedClipIds: _prompts.unrecordedClipIds,
            lineDeck: _prompts.lineDeck,
            activeStageOrder: stageOrder,
          );
          flow.applyTeacherGuidanceBeat(
            introBeat,
            companion,
            fallbackEvent: event,
            pack: pack,
            canSetState: canSetState,
          );
          return;
        }
        flow.startTeacherListeningPrompt(
          pack: pack,
          targetItem: roomTarget,
          isIntro: true,
          canSetState: canSetState,
        );
        return;
      }

      if (review != null) {
        flow.startTeacherReviewPrompt(
          pack: pack,
          review: review,
          canSetState: canSetState,
        );
        return;
      }

      final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
      flow.applyTeacherGuidanceBeat(
        beat,
        companion,
        fallbackEvent: event,
        pack: pack,
        canSetState: canSetState,
      );
      return;
    }

    if (_prompts.guidanceBeat == null ||
        _prompts.guidanceBeat!.isRoomGreeting) {
      flow.advanceTeacherNextOrReview(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        event: event,
        canSetState: canSetState,
        forceIntroduce: true,
        checkInRoomDueFirst: true,
        preferredArea: effectiveNeed,
      );
      return;
    }

    if (_prompts.guidanceBeat!.mode == TownA1TeachingMode.introduce) {
      TownItem? targetItem;
      final guidedId = _prompts.guidanceBeat!.targetItemId;
      if (guidedId != null) {
        final candidate = pack.items[guidedId];
        if (candidate != null &&
            !TownA1Layer.isItemMetInProgress(progress, candidate)) {
          targetItem = candidate;
        }
      }
      targetItem ??=
          TownA1Teacher.nextUnmetRoomItem(
            pack: pack,
            layout: layout,
            progress: progress,
            avoidDoorwayOverlap: true,
          ) ??
          TownA1Teacher.nextUnmetNonPropA1Item(
            pack: pack,
            layout: layout,
            snapshot: snapshot,
            progress: progress,
          );
      if (targetItem != null) {
        if (!_prompts.guidanceBeat!.isWordModeled ||
            !_prompts.introducedItemIds.contains(targetItem.id)) {
          _prompts.introducedItemIds.add(targetItem.id);
          final introBeat = TownA1Teacher.buildIntroduceBeat(
            pack: pack,
            companion: companion,
            layout: layout,
            targetItem: targetItem,
            unrecordedClipIds: _prompts.unrecordedClipIds,
            lineDeck: _prompts.lineDeck,
            activeStageOrder: stageOrder,
          );
          flow.applyTeacherGuidanceBeat(
            introBeat,
            companion,
            fallbackEvent: event,
            pack: pack,
            canSetState: canSetState,
            moveToTarget: false,
          );
          return;
        }
        flow.startTeacherListeningPrompt(
          pack: pack,
          targetItem: targetItem,
          isIntro: true,
          canSetState: canSetState,
        );
        return;
      }

      final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
      flow.applyTeacherGuidanceBeat(
        beat,
        companion,
        fallbackEvent: event,
        pack: pack,
        canSetState: canSetState,
      );
      return;
    }

    // Mode 4 (needGuidance / room complete): advance to any newly unmet
    // room prop or non-prop A1 item, due/recheck review, or replay Mode 4.
    flow.advanceTeacherNextOrReview(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      companion: companion,
      progress: progress,
      event: event,
      canSetState: canSetState,
      forceIntroduce: false,
      checkInRoomDueFirst: true,
      preferredArea: effectiveNeed,
    );
  }
}
