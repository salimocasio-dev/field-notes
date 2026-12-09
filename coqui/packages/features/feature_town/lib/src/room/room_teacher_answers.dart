import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_post_teacher_beat.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Grading the learner's answers: a listening pick, and a spoken reply to a
/// local A1 prompt.
final class RoomTeacherAnswers {
  RoomTeacherAnswers(
    this.host,
    this.session,
    this.flow,
    this.postBeat,
    this.idleNudge,
  );

  final RoomScreenHost host;
  final RoomSession session;
  final RoomTeacherFlow flow;
  final RoomPostTeacherBeat postBeat;
  final RoomIdleNudge idleNudge;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  void handleListeningPick(String itemId) {
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null) return;
    host.recordPlayActivity();

    if (_snapshot?.activePrompt == null &&
        _prompts.localPrompt != null &&
        pack != null) {
      final prompt = _prompts.localPrompt!;
      final targetId = prompt.dueWordId ?? '';
      final gradeKey = TownA1Layer.resolveGradeProgressKey(
        pack,
        progressKey: _prompts.progressKey,
        targetId: targetId,
      );
      final speaker = host.activeCompanionNpc(pack);
      if (prompt.kind == TownPromptKind.wrongItemConfirm) {
        if (itemId == 'retry') {
          host.showCaption(scheduleFadeNow: true);
          host.update(() {
            if (_prompts.localSpeakingPrompt != null) {
              _prompts.localPrompt = _prompts.localSpeakingPrompt;
              _prompts.localSpeakingPrompt = null;
            }
            session.counterPlacedItemId = null;
            session.speechFeedbackText = null;
            session.micState = NocheMicState.ready;
            host.render();
          });
          return;
        }
        if (itemId == 'confirm_wrong' ||
            (session.counterPlacedItemId != null &&
                itemId == session.counterPlacedItemId)) {
          if (!_prompts.firstPickGraded) {
            _prompts.firstPickGraded = true;
            _prompts.firstPickMissed = true;
            if (gradeKey != null) {
              host.services.progress.answer(gradeKey, Skill.mouth, ok: false);
            }
          }
          host.update(() {
            session.counterPlacedItemId = null;
            session.speechFeedbackText = null;
            session.micState = NocheMicState.notYet;
            _prompts.clearLocalPrompt();
            host.refreshA1UnlockCache();
            host.render();
          });
          return;
        }
        return;
      }

      final correct = itemId == targetId;
      if (correct) {
        host.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);
        final wasFromTeacher = _prompts.fromTeacher;
        final wasMissed = _prompts.firstPickMissed;
        final targetItem = targetId.isNotEmpty ? pack.items[targetId] : null;
        if (!_prompts.firstPickMissed) {
          _prompts.firstPickGraded = true;
          if (_prompts.isIntro) {
            if (gradeKey != null) {
              final metItem =
                  targetItem ?? pack.itemsForProgressKey(gradeKey).first;
              TownA1Layer.recordItemMetInProgress(
                host.services.progress,
                metItem,
              );
              _prompts.sessionRecheckIds.add(gradeKey);
            }
          } else {
            if (gradeKey != null) {
              host.services.progress.answer(gradeKey, Skill.ear, ok: true);
              _prompts.sessionRecheckIds.remove(gradeKey);
            }
          }
        }
        final stageOrder = TownA1Teacher.activeA1StageOrder(
          pack: pack,
          progress: host.services.progress,
        );
        final acceptedRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'speech_accepted',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _prompts.unrecordedClipIds,
                lineDeck: _prompts.lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        final acceptedClipId =
            (acceptedRule?.clipId != null &&
                TownA1Teacher.isClipRecorded(
                  pack,
                  acceptedRule!.clipId,
                  unrecordedClipIds: _prompts.unrecordedClipIds,
                ))
            ? acceptedRule.clipId
            : null;

        if (wasFromTeacher &&
            !wasMissed &&
            !session.quietMode &&
            targetItem != null &&
            host.isA1KidMode) {
          session.heldCorrectionItemId = null;
          session.lastReactedTouchAreaId = itemId;
          session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
          host.refreshA1UnlockCache();
          if (acceptedClipId != null && acceptedClipId.isNotEmpty) {
            flow.startTeacherSpeakingPrompt(
              pack: pack,
              targetItem: targetItem,
              progressKey: gradeKey ?? targetItem.progressKey,
              playClip: false,
            );
            final speakingClip = _prompts.localPrompt?.clipId;
            unawaited(
              host.audio.say([
                RoomBeat(clipId: acceptedClipId),
                if (speakingClip != null && speakingClip.isNotEmpty)
                  RoomBeat(clipId: speakingClip),
              ]),
            );
          } else {
            flow.startTeacherSpeakingPrompt(
              pack: pack,
              targetItem: targetItem,
              progressKey: gradeKey ?? targetItem.progressKey,
            );
          }
        } else {
          if (acceptedClipId != null) {
            host.sayClip(acceptedClipId);
          }
          final nextBeat = (wasFromTeacher && speaker != null)
              ? postBeat.buildPostTeacherBeat(
                  pack: pack,
                  companion: speaker,
                  celebrationText: acceptedRule?.template,
                  celebrationClipId: acceptedRule?.clipId,
                )
              : null;
          host.update(() {
            session.heldCorrectionItemId = null;
            session.lastReactedTouchAreaId = itemId;
            session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
            _prompts.clearLocalPrompt();
            if (nextBeat != null && speaker != null) {
              _prompts.guidanceBeat = nextBeat;
              session.companionWarmActive = true;
              session.companionPokeText = nextBeat.text;
              session.lastDialogueSpeakerId = speaker.id;
            }
            host.refreshA1UnlockCache();
            host.render();
          });
          idleNudge.reset();
        }
      } else {
        if (!_prompts.firstPickGraded) {
          _prompts.firstPickGraded = true;
          _prompts.firstPickMissed = true;
          if (gradeKey != null) {
            host.services.progress.answer(gradeKey, Skill.ear, ok: false);
          }
        }
        final stageOrder = TownA1Teacher.activeA1StageOrder(
          pack: pack,
          progress: host.services.progress,
        );
        final bundle = _bundle;
        if (bundle != null && targetId.isNotEmpty) {
          host.leadCompanionToTarget(bundle: bundle, targetItemId: targetId);
        }
        final wrongRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'wrong_item',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _prompts.unrecordedClipIds,
                lineDeck: _prompts.lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        final targetItem = targetId.isNotEmpty ? pack.items[targetId] : null;
        String? retryText = wrongRule?.template;
        if (wrongRule?.clipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              wrongRule!.clipId,
              unrecordedClipIds: _prompts.unrecordedClipIds,
            )) {
          host.sayClip(wrongRule.clipId);
        } else if (speaker != null && targetItem != null) {
          final showLine = TownA1Teacher.resolveIntroduceLine(
            pack: pack,
            speaker: speaker,
            targetItem: targetItem,
            room: bundle?.layout,
            unrecordedClipIds: _prompts.unrecordedClipIds,
            lineDeck: _prompts.lineDeck,
            activeStageOrder: stageOrder,
          );
          retryText = showLine.text;
          if (showLine.clipId != null && showLine.clipId!.isNotEmpty) {
            host.sayClip(
              showLine.clipId,
              fallbackClipId: targetItem.forms['clipId'],
              fallbackText: TownA1Teacher.spokenItemLabel(targetItem),
            );
          }
        }
        host.update(() {
          session.heldCorrectionItemId = targetId.isNotEmpty ? targetId : null;
          if (retryText != null && retryText.isNotEmpty) {
            session.speechFeedbackText = retryText;
          }
          host.render();
        });
      }
      return;
    }

    final event = engine.dispatch(SubmitListeningPick(itemId));

    if (event is TownListeningOutcomeEvent) {
      final targetItem = pack?.items[event.targetWordId];
      if (event.correct) {
        host.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);
        host.sayClip(
          event.correctionClipId,
          fallbackClipId: targetItem?.forms['clipId'],
        );
        host.update(() {
          session.heldCorrectionItemId = null;
          session.lastReactedTouchAreaId = itemId;
          session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
          host.render();
        });
      } else {
        host.sayClip(
          event.correctionClipId,
          fallbackClipId: targetItem?.forms['clipId'],
        );
        host.update(() {
          session.heldCorrectionItemId = event.targetWordId;
          host.render();
        });
      }
      return;
    }

    host.update(() {
      host.render();
    });
  }

  void applyLocalA1SpeechOutcome({
    required TownPack pack,
    required String targetId,
    required RoomSpeechOutcome outcome,
  }) {
    host.recordPlayActivity();
    final gradeKey = TownA1Layer.resolveGradeProgressKey(
      pack,
      progressKey: _prompts.progressKey,
      targetId: targetId,
    );
    final speaker = host.activeCompanionNpc(pack);
    final wasFromTeacher = _prompts.fromTeacher;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: host.services.progress,
    );
    switch (outcome.kind) {
      case TownSpeechOutcomeKind.unrecognized:
        final unrecognizedRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'unrecognized',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _prompts.unrecordedClipIds,
                lineDeck: _prompts.lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        if (unrecognizedRule?.clipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              unrecognizedRule!.clipId,
              unrecordedClipIds: _prompts.unrecordedClipIds,
            )) {
          host.sayClip(unrecognizedRule.clipId);
        } else {
          host.showCaption(scheduleFadeNow: true);
        }
        host.update(() {
          session.micState = NocheMicState.notYet;
          session.speechFeedbackText =
              unrecognizedRule?.template ??
              pack.signs['prompt_unrecognized'] ??
              pack.language.micWords['notYet'];
          host.render();
        });
      case TownSpeechOutcomeKind.wrongValidItem:
        final wrongId = outcome.matchedItemId!;
        final wrongItem = pack.items[wrongId];
        final wrongLabel = wrongItem?.lemma ?? wrongId;
        _prompts.localSpeakingPrompt ??= _prompts.localPrompt;
        final retryLabel =
            pack.signs['option_retry'] ??
            pack.language.micWords['notYet'] ??
            'retry';
        host.showCaption(scheduleFadeNow: true);
        host.update(() {
          session.micState = NocheMicState.ready;
          session.counterPlacedItemId = wrongId;
          session.speechFeedbackText =
              pack.signs['prompt_wrong_item'] ?? wrongLabel;
          _prompts.localPrompt = TownActivePrompt(
            kind: TownPromptKind.wrongItemConfirm,
            speakerId: _prompts.localSpeakingPrompt!.speakerId,
            text: session.speechFeedbackText ?? wrongLabel,
            dueWordId: targetId,
            options: [
              TownPromptOption(
                id: 'confirm_wrong',
                label: wrongLabel,
                itemId: wrongId,
              ),
              TownPromptOption(id: 'retry', label: retryLabel),
            ],
            allowQuietBubbles: false,
          );
          host.render();
        });
      case TownSpeechOutcomeKind.missed:
        if (!_prompts.firstPickGraded) {
          _prompts.firstPickGraded = true;
          _prompts.firstPickMissed = true;
          if (gradeKey != null) {
            host.services.progress.answer(gradeKey, Skill.mouth, ok: false);
          }
        }
        final missedRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'speech_missed',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _prompts.unrecordedClipIds,
                lineDeck: _prompts.lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        if (missedRule?.clipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              missedRule!.clipId,
              unrecordedClipIds: _prompts.unrecordedClipIds,
            )) {
          host.sayClip(missedRule.clipId);
        } else {
          host.showCaption(scheduleFadeNow: true);
        }
        host.update(() {
          if (_prompts.localSpeakingPrompt != null) {
            _prompts.localPrompt = _prompts.localSpeakingPrompt;
            _prompts.localSpeakingPrompt = null;
          }
          session.counterPlacedItemId = null;
          session.micState = NocheMicState.notYet;
          session.speechFeedbackText =
              missedRule?.template ??
              pack.signs['prompt_unrecognized'] ??
              pack.language.micWords['notYet'];
          host.refreshA1UnlockCache();
          host.render();
        });
      case TownSpeechOutcomeKind.accepted:
        if (!_prompts.firstPickGraded) {
          _prompts.firstPickGraded = true;
          if (gradeKey != null) {
            host.services.progress.answer(gradeKey, Skill.mouth, ok: true);
            _prompts.sessionRecheckIds.remove(gradeKey);
          }
        }
        final acceptedRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'speech_accepted',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _prompts.unrecordedClipIds,
                lineDeck: _prompts.lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        if (acceptedRule?.clipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              acceptedRule!.clipId,
              unrecordedClipIds: _prompts.unrecordedClipIds,
            )) {
          host.sayClip(acceptedRule.clipId);
        } else {
          host.showCaption(scheduleFadeNow: true);
        }
        final nextBeat = (wasFromTeacher && speaker != null)
            ? postBeat.buildPostTeacherBeat(
                pack: pack,
                companion: speaker,
                celebrationText: acceptedRule?.template,
                celebrationClipId: acceptedRule?.clipId,
              )
            : null;
        host.update(() {
          session.micState = NocheMicState.right;
          session.counterPlacedItemId = null;
          session.speechFeedbackText = null;
          _prompts.clearLocalPrompt();
          if (nextBeat != null && speaker != null) {
            _prompts.guidanceBeat = nextBeat;
            session.companionWarmActive = true;
            session.companionPokeText = nextBeat.text;
            session.lastDialogueSpeakerId = speaker.id;
          }
          session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
          host.refreshA1UnlockCache();
          host.render();
        });
        idleNudge.reset();
    }
  }
}
