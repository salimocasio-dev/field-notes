import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/wording.dart';

/// The speaking turn: Quiet mode, the listen lifecycle, grading a spoken reply
/// and the quiet reply bubbles.
final class RoomSpeechTurn {
  RoomSpeechTurn(this.host, this.session, {required this.onLocalA1Outcome});

  final RoomScreenHost host;
  final RoomSession session;

  /// The teacher's answer to a spoken reply to a local A1 prompt.
  final void Function({
    required TownPack pack,
    required String targetId,
    required RoomSpeechOutcome outcome,
  })
  onLocalA1Outcome;

  void toggleQuietMode() {
    final next = !session.quietMode;
    if (next) {
      cancel();
    }
    host.services.townEngine?.dispatch(SetQuietMode(next));
    host.update(() {
      session.quietMode = next;
      if (next) {
        session.micState = NocheMicState.ready;
        final prompts = host.prompts;
        if (host.snapshot?.activePrompt == null &&
            prompts.localPrompt != null &&
            (prompts.localPrompt!.kind == TownPromptKind.speaking ||
                prompts.localPrompt!.kind == TownPromptKind.wrongItemConfirm)) {
          prompts.clearLocalPrompt();
          session.counterPlacedItemId = null;
          session.speechFeedbackText = null;
          host.render();
        }
      }
    });
  }

  /// Stops listening and drops whatever the turn would still report.
  void cancel() {
    session.speechGeneration++;
    final turn = session.activeSpeechTurn;
    session.activeSpeechTurn = null;
    turn?.cancel();
  }

  Future<void> handleMicPressed() async {
    if (session.quietMode) return;
    if (session.micState != NocheMicState.ready &&
        session.micState != NocheMicState.notYet) {
      return;
    }
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null || pack == null) return;
    host.recordPlayActivity();

    final available = await host.services.speech.available();
    if (!host.mounted || session.quietMode) return;
    if (!available) {
      host.showCaption(scheduleFadeNow: true);
      host.update(() {
        session.micState = NocheMicState.notYet;
        session.speechFeedbackText = TownWording.micUnavailable;
      });
      return;
    }

    final gen = ++session.speechGeneration;
    host.update(() {
      session.micState = NocheMicState.listening;
      session.speechFeedbackText = null;
    });

    final turn = host.services.speech.listen(
      locale: pack.language.recognitionLocale,
      limit: host.speechTimeout,
      maxAlternatives: 1,
    );
    session.activeSpeechTurn = turn;

    unawaited(
      turn.speechEnd.then((_) {
        if (!host.mounted ||
            gen != session.speechGeneration ||
            session.quietMode) {
          return;
        }
        if (session.micState == NocheMicState.listening) {
          host.update(() => session.micState = NocheMicState.thinking);
        }
      }),
    );

    final result = await turn.result;
    if (!host.mounted || gen != session.speechGeneration || session.quietMode) {
      return;
    }
    session.activeSpeechTurn = null;

    if (result.error == 'aborted') {
      host.update(() => session.micState = NocheMicState.ready);
      return;
    }
    host.recordPlayActivity();

    if (host.snapshot?.activePrompt == null &&
        host.prompts.localPrompt != null) {
      final targetId = host.prompts.localPrompt!.dueWordId ?? '';
      final outcome = evaluateLocalA1Speech(
        pack: pack,
        result: result,
        targetId: targetId,
        touchAreas: host.roomTouchAreas,
        lockedTouchAreaIds: host.lockedTouchAreaIds,
        homeItemIds: host.snapshot?.homeItemStates.keys ?? const <String>[],
      );
      onLocalA1Outcome(pack: pack, targetId: targetId, outcome: outcome);
      return;
    }

    final event = engine.dispatch(SubmitSpeech(result));
    if (!host.mounted) return;

    if (event is TownSpeechOutcomeEvent) {
      host.sayClip(event.clipId);
      host.update(() {
        switch (event.kind) {
          case TownSpeechOutcomeKind.accepted:
            session.micState = NocheMicState.right;
            session.counterPlacedItemId = null;
            session.speechFeedbackText = event.responseText;
            session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
          case TownSpeechOutcomeKind.wrongValidItem:
            session.micState = NocheMicState.ready;
            session.counterPlacedItemId = event.matchedItemId;
            session.speechFeedbackText = event.responseText;
          case TownSpeechOutcomeKind.unrecognized:
          case TownSpeechOutcomeKind.missed:
            session.micState = NocheMicState.notYet;
            session.speechFeedbackText =
                event.responseText ??
                pack.signs['prompt_unrecognized'] ??
                pack.language.micWords['notYet'];
        }
        host.render();
      });
      return;
    }

    host.update(() {
      session.micState = NocheMicState.ready;
      host.render();
    });
  }

  /// Grades [result] against [targetId]: the target, another item that can be
  /// said in this room, a miss, or nothing usable heard.
  static RoomSpeechOutcome evaluateLocalA1Speech({
    required TownPack pack,
    required SpeechResult result,
    required String targetId,
    required Iterable<TownTouchArea> touchAreas,
    required Set<String> lockedTouchAreaIds,
    required Iterable<String> homeItemIds,
  }) {
    if (result.error != null && result.error!.trim().isNotEmpty) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final confidence = result.confidence;
    if (confidence != null && (!confidence.isFinite || confidence < 0.5)) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final topGuess = result.topGuess;
    if (topGuess == null) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final spokenNorm = pack.language.normalize(topGuess).trim();
    if (spokenNorm.isEmpty) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }

    final targetItem = pack.items[targetId];
    if (targetItem != null &&
        matchesSpokenItem(pack.language, spokenNorm, targetItem)) {
      return (kind: TownSpeechOutcomeKind.accepted, matchedItemId: targetId);
    }

    final roomItems = <String>{
      for (final ta in touchAreas)
        if (!lockedTouchAreaIds.contains(ta.id) &&
            ta.itemId != null &&
            ta.itemId != targetId)
          ta.itemId!,
      for (final id in homeItemIds)
        if (id != targetId) id,
    };
    final sortedRoomItems = roomItems.toList()..sort();
    for (final id in sortedRoomItems) {
      final item = pack.items[id];
      if (item != null && matchesSpokenItem(pack.language, spokenNorm, item)) {
        return (kind: TownSpeechOutcomeKind.wrongValidItem, matchedItemId: id);
      }
    }

    return (kind: TownSpeechOutcomeKind.missed, matchedItemId: null);
  }

  /// Whether [spokenNorm] is the item's lemma, one of its forms (gender and
  /// article are not words for it) or a synonym.
  static bool matchesSpokenItem(
    Language language,
    String spokenNorm,
    TownItem item,
  ) {
    if (language.normalize(item.lemma).trim() == spokenNorm) return true;
    for (final entry in item.forms.entries) {
      if (entry.key == 'gender' || entry.key == 'article') continue;
      if (language.normalize(entry.value).trim() == spokenNorm) return true;
    }
    for (final syn in item.synonyms) {
      if (language.normalize(syn).trim() == spokenNorm) return true;
    }
    return false;
  }

  // Engine contract (coqui_world TownWorldEngine._handleSubmitQuietBubble):
  // SubmitQuietBubble is intentionally a two-tap arm-then-confirm command.
  // Tap 1 (onPreview) dispatches SubmitQuietBubble(choice.id) to arm
  // `_armedQuietBubbleOptionId` WITHOUT clearing `_activePrompt` (returning
  // TownQuietReplyEvent for audio preview; tapping a different bubble
  // re-arms without submitting). Tap 2 (onConfirm) dispatches
  // SubmitQuietBubble(choice.id) with the same optionId to confirm and call
  // `_clearPromptState(emitSnapshot: true)` (zero mastery credit; never calls
  // ProgressStore.answer). Verified by town_room_test.dart two-tap test.
  void previewQuietOption(TownQuietReplyChoice choice) {
    if (host.snapshot?.learnerLevel == CefrLevel.a1) return;
    host.recordPlayActivity();
    host.update(() => session.previewedQuietOptionId = choice.id);
    final event = host.services.townEngine?.dispatch(
      SubmitQuietBubble(choice.id),
    );
    final clipId = (choice.clipId != null && choice.clipId!.isNotEmpty)
        ? choice.clipId
        : (event is TownQuietReplyEvent ? event.clipId : null);
    if (clipId != null && clipId.isNotEmpty) {
      unawaited(host.audio.playOneShotEffectClip(clipId));
    }
  }

  void confirmQuietOption(TownQuietReplyChoice choice) {
    if (host.snapshot?.learnerLevel == CefrLevel.a1) return;
    host.recordPlayActivity();
    host.update(() => session.previewedQuietOptionId = null);
    host.services.townEngine?.dispatch(SubmitQuietBubble(choice.id));
  }
}
