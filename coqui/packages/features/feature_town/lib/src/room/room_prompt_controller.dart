import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';

/// A review the teacher can ask: the word, the skill, and its progress key.
typedef TeacherReview = ({TownItem item, Skill skill, String progressKey});

/// What Mamá does next when the teacher advances (see
/// [RoomPromptController.nextStep]).
sealed class TeacherStep {
  const TeacherStep();
}

/// Ask a due or recheck review.
final class TeacherAskReview extends TeacherStep {
  const TeacherAskReview(this.review);

  final TeacherReview review;
}

/// Introduce and model a word.
final class TeacherIntroduce extends TeacherStep {
  const TeacherIntroduce(this.beat);

  final TownA1GuidanceBeat beat;
}

/// Ask the learner to find an item already introduced.
final class TeacherAskFind extends TeacherStep {
  const TeacherAskFind(this.item);

  final TownItem item;
}

/// Guide toward a need or the next room.
final class TeacherGuide extends TeacherStep {
  const TeacherGuide(this.beat);

  final TownA1GuidanceBeat? beat;
}

/// The A1 teacher's prompt state and its pure next-step decisions. The screen
/// plays audio, moves the companion and renders; this class only decides and
/// remembers.
final class RoomPromptController {
  /// The local A1 prompt on screen, when the engine owns none.
  TownActivePrompt? localPrompt;

  /// The speaking prompt set aside while a wrong-item turn is on screen.
  TownActivePrompt? localSpeakingPrompt;

  /// Progress key the local prompt grades.
  String? progressKey;

  /// Items to check again later in this session.
  final Set<String> sessionRecheckIds = <String>{};

  /// Whether the local prompt asks a word just introduced.
  bool isIntro = false;

  /// Whether the teacher started the local prompt.
  bool fromTeacher = false;

  /// Whether the first pick of the local prompt has been graded.
  bool firstPickGraded = false;

  /// Whether the first pick of the local prompt was wrong.
  bool firstPickMissed = false;

  /// The non-blocking guidance beat on screen.
  TownA1GuidanceBeat? guidanceBeat;

  /// Items the teacher has introduced.
  final Set<String> introducedItemIds = <String>{};

  /// Key of the room the teacher last greeted on its own.
  String? lastAutoGreetedRoomKey;

  /// Clip IDs known to be unrecorded or that failed to load.
  final Set<String> unrecordedClipIds = <String>{};

  /// Shuffled-deck dialogue memory. Set once, before first use.
  late final TownA1LineDeck lineDeck;

  /// Whether the companion is beckoning the learner.
  bool beckoningActive = false;

  /// Whether the last cue introduced the "come" verb.
  bool comeCueIntroduced = false;

  /// Props met since the teacher last asked one.
  int metPropsSinceLastAsk = 0;

  /// Item the companion faces while guiding.
  String? guidedFaceItemId;

  /// Drops the local prompt and its grading state.
  void clearLocalPrompt() {
    localPrompt = null;
    localSpeakingPrompt = null;
    progressKey = null;
    isIntro = false;
    fromTeacher = false;
    firstPickGraded = false;
    firstPickMissed = false;
  }

  /// Builds the teacher's prompt for [targetItem] and [skill].
  TownActivePrompt buildTeacherPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required Skill skill,
    required bool quietMode,
    required TownNpc? speaker,
    required TownRoomLayout? room,
    required TownSnapshot? snapshot,
    required ProgressStore progress,
    required Set<String> unlockedStages,
  }) => TownA1Layer.buildA1InteractionPrompt(
    pack: pack,
    targetItem: targetItem,
    skill: skill,
    quietMode: quietMode,
    speaker: speaker,
    room: room,
    snapshot: snapshot,
    progress: progress,
    unlockedStages: unlockedStages,
    unrecordedClipIds: unrecordedClipIds,
    lineDeck: lineDeck,
  );

  /// Makes [prompt] the teacher's local prompt, replacing any guidance beat.
  void beginTeacherPrompt(
    TownActivePrompt prompt, {
    required String progressKey,
    required bool isIntro,
  }) {
    clearLocalPrompt();
    localPrompt = prompt;
    fromTeacher = true;
    this.progressKey = progressKey;
    this.isIntro = isIntro;
    guidanceBeat = null;
    comeCueIntroduced = false;
  }

  /// The item clip to fall back on when [prompt]'s clip cannot play; a
  /// speaking prompt has none, so the word is not given away.
  static String? promptFallbackClipId(
    TownActivePrompt? prompt,
    TownItem? targetItem,
  ) {
    if (prompt?.kind == TownPromptKind.speaking) return null;
    return targetItem?.forms['clipId'];
  }

  /// The next recheck or due review among [layout]'s askable props, trying
  /// [preferredArea] first.
  TeacherReview? nextInRoomReview(
    TownPack pack,
    TownSnapshot snapshot,
    TownRoomLayout layout, {
    required ProgressStore progress,
    required int Function() nowMs,
    NeedArea? preferredArea,
  }) {
    final askableItemIds = {
      for (final ta in layout.touchAreas)
        if (ta.itemId != null &&
            ta.itemId!.isNotEmpty &&
            pack.items[ta.itemId!] != null &&
            TownA1Teacher.isAskablePhysicalProp(
              item: pack.items[ta.itemId!]!,
              layout: layout,
            ))
          ta.itemId!,
    };
    if (preferredArea != null) {
      final areaRecheck = TownA1Layer.nextSessionRecheckItem(
        pack: pack,
        progress: progress,
        localRecheckIds: sessionRecheckIds,
        snapshot: snapshot,
        currentRoomId: snapshot.currentRoomId,
        preferredArea: preferredArea,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      if (areaRecheck != null &&
          areaRecheck.item.area == preferredArea &&
          askableItemIds.contains(areaRecheck.item.id)) {
        return (
          item: areaRecheck.item,
          skill: Skill.ear,
          progressKey: areaRecheck.progressKey,
        );
      }
      final areaDue = TownA1Layer.nextDueReview(
        pack: pack,
        progress: progress,
        nowMs: nowMs(),
        learnerLevel: snapshot.learnerLevel,
        snapshot: snapshot,
        currentRoomId: snapshot.currentRoomId,
        preferredArea: preferredArea,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      if (areaDue != null &&
          areaDue.item.area == preferredArea &&
          askableItemIds.contains(areaDue.item.id)) {
        return areaDue;
      }
    }
    final recheck = TownA1Layer.nextSessionRecheckItem(
      pack: pack,
      progress: progress,
      localRecheckIds: sessionRecheckIds,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
      inRoomOnly: true,
      allowedItemIds: askableItemIds,
    );
    if (recheck != null && askableItemIds.contains(recheck.item.id)) {
      return (
        item: recheck.item,
        skill: Skill.ear,
        progressKey: recheck.progressKey,
      );
    }
    final due = TownA1Layer.nextDueReview(
      pack: pack,
      progress: progress,
      nowMs: nowMs(),
      learnerLevel: snapshot.learnerLevel,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
      inRoomOnly: true,
      allowedItemIds: askableItemIds,
    );
    if (due != null && askableItemIds.contains(due.item.id)) {
      return due;
    }
    return null;
  }

  /// The next recheck or due review anywhere.
  TeacherReview? nextAnyReview(
    TownPack pack,
    TownSnapshot snapshot, {
    required ProgressStore progress,
    required int Function() nowMs,
  }) {
    final recheck = TownA1Layer.nextSessionRecheckItem(
      pack: pack,
      progress: progress,
      localRecheckIds: sessionRecheckIds,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
    if (recheck != null) {
      return (
        item: recheck.item,
        skill: Skill.ear,
        progressKey: recheck.progressKey,
      );
    }
    return TownA1Layer.nextDueReview(
      pack: pack,
      progress: progress,
      nowMs: nowMs(),
      learnerLevel: snapshot.learnerLevel,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
  }

  /// Decides what the teacher does next: a due review in the room (when
  /// [checkInRoomDueFirst]), then an unmet word, then any review, and last the
  /// need or next-room guidance. A word being introduced is added to
  /// [introducedItemIds].
  TeacherStep nextStep({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownNpc companion,
    required ProgressStore progress,
    required int Function() nowMs,
    required bool forceIntroduce,
    bool checkInRoomDueFirst = false,
    NeedArea? preferredArea,
  }) {
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: progress,
    );
    if (checkInRoomDueFirst) {
      final inRoomReview = nextInRoomReview(
        pack,
        snapshot,
        layout,
        progress: progress,
        nowMs: nowMs,
        preferredArea: preferredArea,
      );
      if (inRoomReview != null) {
        return TeacherAskReview(inRoomReview);
      }
    }

    final nextItem =
        TownA1Teacher.nextUnmetRoomItem(
          pack: pack,
          layout: layout,
          progress: progress,
          introducedItemIds: introducedItemIds,
          preferUnintroduced: true,
          avoidDoorwayOverlap: true,
        ) ??
        TownA1Teacher.nextUnmetNonPropA1Item(
          pack: pack,
          layout: layout,
          snapshot: snapshot,
          progress: progress,
          introducedItemIds: introducedItemIds,
          preferUnintroduced: true,
        );
    if (nextItem != null) {
      if (forceIntroduce || !introducedItemIds.contains(nextItem.id)) {
        introducedItemIds.add(nextItem.id);
        return TeacherIntroduce(
          TownA1Teacher.buildIntroduceBeat(
            pack: pack,
            companion: companion,
            layout: layout,
            targetItem: nextItem,
            unrecordedClipIds: unrecordedClipIds,
            lineDeck: lineDeck,
            activeStageOrder: stageOrder,
          ),
        );
      }
      return TeacherAskFind(nextItem);
    }

    final review =
        nextInRoomReview(
          pack,
          snapshot,
          layout,
          progress: progress,
          nowMs: nowMs,
          preferredArea: preferredArea,
        ) ??
        nextAnyReview(pack, snapshot, progress: progress, nowMs: nowMs);
    if (review != null) {
      return TeacherAskReview(review);
    }

    return TeacherGuide(
      TownA1Teacher.buildNeedOrNextRoomBeat(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        unrecordedClipIds: unrecordedClipIds,
        lineDeck: lineDeck,
        activeStageOrder: stageOrder,
      ),
    );
  }
}
