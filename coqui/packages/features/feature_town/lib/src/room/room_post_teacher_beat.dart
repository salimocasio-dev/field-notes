import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// The guidance beat that follows a teacher prompt answered right.
final class RoomPostTeacherBeat {
  RoomPostTeacherBeat(this.host, this.session);

  final RoomScreenHost host;
  final RoomSession session;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  TownA1GuidanceBeat? buildPostTeacherBeat({
    required TownPack pack,
    required TownNpc companion,
    String? celebrationText,
    String? celebrationClipId,
  }) {
    final snapshot = _snapshot;
    final bundle = _bundle;
    if (snapshot == null || bundle == null) return null;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: host.services.progress,
    );
    final nextItem = TownA1Teacher.nextUnmetRoomItem(
      pack: pack,
      layout: bundle.layout,
      progress: host.services.progress,
      introducedItemIds: _prompts.introducedItemIds,
      preferUnintroduced: true,
      avoidDoorwayOverlap: true,
    );
    if (nextItem != null) {
      host.leadCompanionToTarget(bundle: bundle, targetItemId: nextItem.id);
      _prompts.comeCueIntroduced = false;
      final text = (celebrationText != null && celebrationText.isNotEmpty)
          ? celebrationText
          : TownA1Teacher.spokenItemLabel(nextItem);
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.introduce,
        text: text,
        clipId: celebrationClipId,
        targetItemId: nextItem.id,
        isRoomGreeting: true,
      );
    }
    final nextNonProp = TownA1Teacher.nextUnmetNonPropA1Item(
      pack: pack,
      layout: bundle.layout,
      snapshot: snapshot,
      progress: host.services.progress,
      introducedItemIds: _prompts.introducedItemIds,
      preferUnintroduced: true,
    );
    final nextDoorBeat = TownA1Teacher.buildNeedOrNextRoomBeat(
      pack: pack,
      snapshot: snapshot,
      layout: bundle.layout,
      companion: companion,
      progress: host.services.progress,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      lineDeck: _prompts.lineDeck,
      activeStageOrder: stageOrder,
    );
    if (nextDoorBeat != null) {
      final hasCelebration =
          celebrationText != null && celebrationText.isNotEmpty;
      final spokenText = hasCelebration ? celebrationText : nextDoorBeat.text;
      if (nextDoorBeat.targetDoorwayId != null) {
        host.leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: nextDoorBeat.targetDoorwayId,
        );
        _prompts.beckoningActive = true;
        _prompts.comeCueIntroduced = hasCelebration
            ? TownA1Teacher.cueIntroducesComeVerb(
                pack: pack,
                spokenText: celebrationText,
              )
            : (nextDoorBeat.introducesComeVerb ||
                  TownA1Teacher.cueIntroducesComeVerb(
                    pack: pack,
                    spokenText: nextDoorBeat.text,
                  ));
      } else {
        _prompts.comeCueIntroduced = false;
      }
      return TownA1GuidanceBeat(
        mode: nextDoorBeat.mode,
        text: spokenText,
        clipId: celebrationClipId ?? nextDoorBeat.clipId,
        targetItemId: nextDoorBeat.targetItemId,
        targetDoorwayId: nextDoorBeat.targetDoorwayId,
        activeNeed: nextDoorBeat.activeNeed,
        isRoomGreeting: false,
        introducesComeVerb: _prompts.comeCueIntroduced,
      );
    }
    if (nextNonProp != null) {
      final doorwayId = TownA1Teacher.doorwayForNeedOrNextRoom(
        pack: pack,
        layout: bundle.layout,
        progress: host.services.progress,
        activeNeed: null,
      );
      final spokenText = (celebrationText != null && celebrationText.isNotEmpty)
          ? celebrationText
          : nextNonProp.lemma;
      if (doorwayId != null) {
        host.leadCompanionToTarget(bundle: bundle, targetDoorwayId: doorwayId);
        _prompts.beckoningActive = true;
        _prompts.comeCueIntroduced = TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          spokenText: spokenText,
        );
      } else {
        _prompts.comeCueIntroduced = false;
      }
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: spokenText,
        clipId: celebrationClipId,
        targetDoorwayId: doorwayId,
        isRoomGreeting: false,
        introducesComeVerb: _prompts.comeCueIntroduced,
      );
    }
    _prompts.comeCueIntroduced = false;
    if (celebrationText != null && celebrationText.isNotEmpty) {
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: celebrationText,
        clipId: celebrationClipId,
      );
    }
    return null;
  }
}
