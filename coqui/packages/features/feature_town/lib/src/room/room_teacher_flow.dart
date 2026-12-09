import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// The A1 teacher's turn: showing a guidance beat, asking the listening,
/// speaking and review prompts, and choosing the next step.
final class RoomTeacherFlow {
  RoomTeacherFlow(this.host, this.session, this.idleNudge);

  final RoomScreenHost host;
  final RoomSession session;
  final RoomIdleNudge idleNudge;

  int _companionPokeCycle = 0;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void applyTeacherGuidanceBeat(
    TownA1GuidanceBeat? beat,
    TownNpc companion, {
    TownEvent? fallbackEvent,
    required TownPack pack,
    required bool canSetState,
    bool moveToTarget = true,
  }) {
    String? line = beat?.text;
    String? clipId = beat?.clipId;
    final hasSilentGuidedTarget =
        beat != null &&
        (beat.targetItemId != null || beat.targetDoorwayId != null) &&
        beat.text.trim().isEmpty;
    if (!hasSilentGuidedTarget && (line == null || line.isEmpty)) {
      if (fallbackEvent is TownDialogueEvent && fallbackEvent.text.isNotEmpty) {
        line = fallbackEvent.text;
        clipId ??= fallbackEvent.clipId;
      } else {
        final warmRule = TownA1Layer.selectWarmPokeRule(
          pack: pack,
          companion: companion,
          cycleIndex: _companionPokeCycle++,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: TownA1Teacher.activeA1StageOrder(
            pack: pack,
            progress: host.services.progress,
          ),
        );
        if (warmRule != null) {
          line = warmRule.template;
          clipId ??= warmRule.clipId;
        } else if (beat == null) {
          line = '';
        }
      }
    }
    host.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
    final targetItem = beat?.targetItemId != null
        ? pack.items[beat!.targetItemId!]
        : null;
    if (clipId != null && clipId.isNotEmpty) {
      host.sayClip(
        clipId,
        fallbackClipId: targetItem?.forms['clipId'],
        fallbackText: targetItem != null
            ? TownA1Teacher.spokenItemLabel(targetItem)
            : null,
      );
    }

    final resolvedText = line ?? '';
    final bundle = _bundle;
    if (moveToTarget && bundle != null && beat != null) {
      if (beat.mode != TownA1TeachingMode.pointAndFind &&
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
            resolvedText.isNotEmpty &&
            (beat.introducesComeVerb ||
                TownA1Teacher.cueIntroducesComeVerb(
                  pack: pack,
                  spokenText: resolvedText,
                ));
      } else {
        _prompts.comeCueIntroduced = false;
      }
    } else {
      _prompts.comeCueIntroduced = false;
    }

    _prompts.guidanceBeat =
        beat ??
        TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: resolvedText,
          clipId: clipId,
        );
    session.companionWarmActive = resolvedText.isNotEmpty;
    session.companionWarmTicks =
        (resolvedText.isNotEmpty && !host.services.reduceMotion) ? 18 : 0;
    session.companionPokeText = resolvedText.isNotEmpty ? resolvedText : null;
    session.dialogueText = null;
    session.speechFeedbackText = null;
    session.heldCorrectionItemId = null;
    session.lockedInteractionHint = null;
    if (canSetState) {
      host.update(() => host.render());
    } else {
      host.render(notifyPaint: false);
    }
  }

  void startTeacherListeningPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required bool isIntro,
    String? progressKey,
    bool canSetState = true,
    bool playClip = true,
  }) {
    if (host.roomHost != null) return;
    idleNudge.cancel();
    final speaker = host.activeCompanionNpc(pack);
    final prompt = _prompts.buildTeacherPrompt(
      pack: pack,
      targetItem: targetItem,
      skill: Skill.ear,
      quietMode: session.quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: _snapshot,
      progress: host.services.progress,
      unlockedStages: host.unlockedStages,
    );
    if (playClip) {
      host.sayClip(
        prompt.clipId,
        fallbackClipId: RoomPromptController.promptFallbackClipId(
          prompt,
          targetItem,
        ),
        fallbackText: TownA1Teacher.spokenItemLabel(targetItem),
      );
    }
    final resolvedProgressKey =
        TownA1Layer.resolveGradeProgressKey(
          pack,
          progressKey: progressKey,
          targetId: targetItem.id,
        ) ??
        targetItem.progressKey;
    _showTeacherPrompt(
      prompt,
      progressKey: resolvedProgressKey,
      isIntro: isIntro,
      canSetState: canSetState,
    );
  }

  void startTeacherSpeakingPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required String progressKey,
    bool canSetState = true,
    bool playClip = true,
  }) {
    if (host.roomHost != null) return;
    idleNudge.cancel();
    final speaker = host.activeCompanionNpc(pack);
    final prompt = _prompts.buildTeacherPrompt(
      pack: pack,
      targetItem: targetItem,
      skill: Skill.mouth,
      quietMode: session.quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: _snapshot,
      progress: host.services.progress,
      unlockedStages: host.unlockedStages,
    );
    if (playClip) {
      host.sayClip(prompt.clipId);
    }
    final resolvedProgressKey =
        TownA1Layer.resolveGradeProgressKey(
          pack,
          progressKey: progressKey,
          targetId: targetItem.id,
        ) ??
        targetItem.progressKey;
    _showTeacherPrompt(
      prompt,
      progressKey: resolvedProgressKey,
      isIntro: false,
      canSetState: canSetState,
    );
  }

  void _showTeacherPrompt(
    TownActivePrompt prompt, {
    required String progressKey,
    required bool isIntro,
    required bool canSetState,
  }) {
    void apply() {
      _prompts.beginTeacherPrompt(
        prompt,
        progressKey: progressKey,
        isIntro: isIntro,
      );
      session.companionWarmActive = false;
      session.companionPokeText = null;
      session.freeTapLabel = null;
      session.dialogueText = null;
      session.lockedInteractionHint = null;
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.speechFeedbackText = null;
      session.micState = NocheMicState.ready;
      host.render();
    }

    if (canSetState) {
      host.update(apply);
    } else {
      apply();
    }
  }

  void startTeacherReviewPrompt({
    required TownPack pack,
    required TeacherReview review,
    bool canSetState = true,
  }) {
    if (!session.quietMode && review.skill == Skill.mouth) {
      startTeacherSpeakingPrompt(
        pack: pack,
        targetItem: review.item,
        progressKey: review.progressKey,
        canSetState: canSetState,
      );
    } else {
      startTeacherListeningPrompt(
        pack: pack,
        targetItem: review.item,
        isIntro: false,
        progressKey: review.progressKey,
        canSetState: canSetState,
      );
    }
  }

  void advanceTeacherNextOrReview({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownNpc companion,
    required ProgressStore progress,
    required TownEvent? event,
    required bool canSetState,
    required bool forceIntroduce,
    bool checkInRoomDueFirst = false,
    NeedArea? preferredArea,
  }) {
    final step = _prompts.nextStep(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      companion: companion,
      progress: progress,
      nowMs: host.services.clock.nowMs,
      forceIntroduce: forceIntroduce,
      checkInRoomDueFirst: checkInRoomDueFirst,
      preferredArea: preferredArea,
    );
    switch (step) {
      case TeacherAskReview(:final review):
        startTeacherReviewPrompt(
          pack: pack,
          review: review,
          canSetState: canSetState,
        );
      case TeacherIntroduce(:final beat):
        applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
          moveToTarget: false,
        );
      case TeacherAskFind(:final item):
        startTeacherListeningPrompt(
          pack: pack,
          targetItem: item,
          isIntro: true,
          canSetState: canSetState,
        );
      case TeacherGuide(:final beat):
        applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
    }
  }

  void handleStartA1DueReview() {
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    if (snapshot == null || pack == null || !host.isA1KidMode) return;
    final speaker = host.activeCompanionNpc(pack);
    final review = _prompts.nextAnyReview(
      pack,
      snapshot,
      progress: host.services.progress,
      nowMs: host.services.clock.nowMs,
    );
    if (review == null) return;

    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: review.item,
      skill: review.skill,
      quietMode: session.quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: snapshot,
      progress: host.services.progress,
      unlockedStages: host.unlockedStages,
      unrecordedClipIds: _prompts.unrecordedClipIds,
    );
    host.sayClip(
      prompt.clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        prompt,
        review.item,
      ),
    );
    host.update(() {
      _prompts.clearLocalPrompt();
      _prompts.localPrompt = prompt;
      _prompts.progressKey = review.progressKey;
      _prompts.guidanceBeat = null;
      _prompts.comeCueIntroduced = false;
      session.companionWarmActive = false;
      session.companionPokeText = null;
      session.lockedInteractionHint = null;
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.speechFeedbackText = null;
      session.micState = NocheMicState.ready;
      host.render();
    });
  }
}
