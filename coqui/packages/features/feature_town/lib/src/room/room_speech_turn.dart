import 'dart:async';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_capture.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';

/// The speaking turn: Quiet mode, the listen lifecycle, grading a spoken reply
/// and the quiet reply bubbles.
final class RoomSpeechTurn {
  RoomSpeechTurn(
    this.host,
    this.session, {
    required this.onLocalA1Outcome,
    this.onActInRoom,
    this.onSuspendIdle,
    this.onResumeIdle,
    this.onClearWordMeaning,
  });

  final RoomScreenHost host;
  final RoomSession session;

  final void Function(bool Function(RoomScriptHost host) act, {bool sparkle})?
  onActInRoom;
  final VoidCallback? onSuspendIdle;
  final VoidCallback? onResumeIdle;
  final VoidCallback? onClearWordMeaning;
  final void Function({
    required TownPack pack,
    required String targetId,
    required RoomSpeechOutcome outcome,
  })
  onLocalA1Outcome;

  void _dispatchScript(
    bool Function(RoomScriptHost h) act, {
    bool renderIfDirect = false,
  }) {
    if (onActInRoom != null) {
      onActInRoom!(act, sparkle: false);
    } else if (session.hasActiveScript && session.roomHost != null) {
      act(session.roomHost!);
      if (renderIfDirect) host.render();
    }
  }

  /// Picks one scripted quiet/fallback bubble option for the active room script.
  void pickScriptBubble(String optionId) {
    if (!session.hasActiveScript || session.roomHost == null) return;
    cancel();
    host.recordPlayActivity();
    _dispatchScript((h) => h.pickQuietBubble(optionId), renderIfDirect: true);
  }

  void toggleQuietMode() {
    final next = !session.quietMode;
    final hadActiveSpeech = session.capturing;
    if (next) cancel();
    unawaited(
      TownSaveStore.persistQuietMode(
        host.services.storage(TownSaveStore.storageSpace),
        next,
      ),
    );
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
    if (next &&
        session.hasActiveScript &&
        session.activeScript?.speechPrompt != null) {
      _dispatchScript((h) {
        h.notifyQuietModeEnabled();
        return false;
      });
    }
    if (next && hadActiveSpeech) onResumeIdle?.call();
  }

  /// Stops listening and drops whatever the turn would still report.
  void cancel() {
    session.speechGeneration++;
    session.micState = NocheMicState.ready;
    final turn = session.activeSpeechTurn;
    session.activeSpeechTurn = null;
    turn?.cancel();
  }

  Future<void> probeAvailability() async {
    final generation = session.speechGeneration;
    final available = await RoomCapture.probe(host.services.speech);
    if (!host.mounted ||
        generation != session.speechGeneration ||
        available == null) {
      return;
    }
    session.speechProbedAvailable = available;
    if (available) {
      session.speechUnavailableThisSession = false;
      session.roomHost?.notifySpeechAvailable();
    }
    if (available || session.activeScript?.speechPrompt == null) return;
    _notifyScriptSpeechUnavailable();
  }

  Future<void> handleMicPressed() async {
    if (session.quietMode || session.capturing) return;
    if (host.audio.playingOrLoading) {
      if (session.hasActiveScript) return;
      host.audio.cancel();
    }
    final startPromptId = session.activeScript?.speechPrompt?.id;
    final hasScriptSpeech = startPromptId != null;
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null || pack == null) return;
    host.recordPlayActivity();
    if (hasScriptSpeech) onSuspendIdle?.call();
    final gen = ++session.speechGeneration;
    host.update(() {
      session.micState = NocheMicState.thinking;
      session.sparkleTicks = 0;
    });
    try {
      await _runMicTurn(engine, pack, startPromptId, gen);
    } on Object {
      if (!_isStale(gen)) {
        cancel();
        host.update(() => session.micState = NocheMicState.notYet);
      }
    } finally {
      if (hasScriptSpeech && host.mounted && !session.capturing) {
        onResumeIdle?.call();
      }
    }
  }

  bool _isStale(int gen) =>
      !host.mounted || gen != session.speechGeneration || session.quietMode;

  void _notifyScriptSpeechUnavailable() {
    session.speechProbedAvailable = false;
    _dispatchScript((h) {
      h.notifySpeechUnavailable();
      return false;
    });
    if (!host.mounted) return;
    final stillHasPrompt = session.activeScript?.speechPrompt != null;
    host.update(() {
      session.micState = stillHasPrompt
          ? NocheMicState.notYet
          : NocheMicState.ready;
      session.speechFeedbackText = TownWording.micUnavailable;
    });
  }

  Future<void> _runMicTurn(
    TownEngine engine,
    TownPack pack,
    String? startPromptId,
    int gen,
  ) async {
    final audioGen = host.audio.generation;
    final available = await RoomCapture.probe(host.services.speech);
    if (_isStale(gen)) return;
    if (available == null ||
        audioGen != host.audio.generation ||
        session.activeScript?.speechPrompt?.id != startPromptId) {
      host.update(() => session.micState = NocheMicState.ready);
      return;
    }
    if (!available) {
      if (startPromptId != null) {
        _notifyScriptSpeechUnavailable();
        return;
      }
      host.showCaption(scheduleFadeNow: true);
      onClearWordMeaning?.call();
      host.update(() {
        session.micState = NocheMicState.notYet;
        session.speechFeedbackText = TownWording.micUnavailable;
      });
      return;
    }
    session.speechProbedAvailable = true;

    final result = await RoomCapture.listen(host, session, pack, gen);
    if (_isStale(gen)) return;
    session.activeSpeechTurn = null;
    if (audioGen != host.audio.generation) {
      host.update(() => session.micState = NocheMicState.ready);
      return;
    }
    if (result.error == 'aborted') {
      host.update(() => session.micState = NocheMicState.ready);
      return;
    }
    host.recordPlayActivity();

    if (startPromptId != null) {
      if (session.activeScript?.speechPrompt?.id != startPromptId) {
        host.update(() => session.micState = NocheMicState.ready);
        return;
      }
      final err = result.error?.trim().toLowerCase() ?? '';
      if (RoomCapture.permanent.contains(err)) {
        session.speechUnavailableThisSession = true;
        _notifyScriptSpeechUnavailable();
        return;
      }
      if (err.isNotEmpty && err != 'no-speech' && err != 'no_speech') {
        host.update(() => session.micState = NocheMicState.notYet);
        return;
      }
      var outcome = ScriptSpeechOutcome.cancelled;
      _dispatchScript((h) {
        outcome = h.speechOutcome(
          transcript: result.topGuess ?? '',
          recognized: TownWordLookup.isUsableSpeechResult(result),
        );
        return outcome == ScriptSpeechOutcome.correct;
      });
      if (!host.mounted) return;
      final correct = outcome == ScriptSpeechOutcome.correct;
      host.update(() {
        session.micState = correct
            ? NocheMicState.right
            : session.activeScript?.speechPrompt != null
            ? NocheMicState.notYet
            : NocheMicState.ready;
        session.speechFeedbackText = null;
        session.sparkleTicks = correct && !host.services.reduceMotion ? 12 : 0;
        host.render();
      });
      return;
    }

    if (host.snapshot?.activePrompt == null &&
        host.prompts.localPrompt != null) {
      final targetId = host.prompts.localPrompt!.dueWordId ?? '';
      onLocalA1Outcome(
        pack: pack,
        targetId: targetId,
        outcome: evaluateLocalA1Speech(
          pack: pack,
          result: result,
          targetId: targetId,
          touchAreas: host.roomTouchAreas,
          lockedTouchAreaIds: host.lockedTouchAreaIds,
          homeItemIds: host.snapshot?.homeItemStates.keys ?? const <String>[],
        ),
      );
      return;
    }

    final event = engine.dispatch(SubmitSpeech(result));
    if (!host.mounted) return;
    if (event is TownSpeechOutcomeEvent) {
      onClearWordMeaning?.call();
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

  static RoomSpeechOutcome evaluateLocalA1Speech({
    required TownPack pack,
    required SpeechResult result,
    required String targetId,
    required Iterable<TownTouchArea> touchAreas,
    required Set<String> lockedTouchAreaIds,
    required Iterable<String> homeItemIds,
  }) => TownWordLookup.evaluateLocalA1Speech(
    pack: pack,
    result: result,
    targetId: targetId,
    touchAreas: touchAreas,
    lockedTouchAreaIds: lockedTouchAreaIds,
    homeItemIds: homeItemIds,
  );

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
