import 'dart:async';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/room_script_host.dart';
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
    session.micState = NocheMicState.ready;
    host.recordPlayActivity();
    _dispatchScript((h) => h.pickQuietBubble(optionId), renderIfDirect: true);
  }

  void toggleQuietMode() {
    final next = !session.quietMode;
    final hadActiveSpeech =
        session.activeSpeechTurn != null ||
        session.micState == NocheMicState.listening ||
        session.micState == NocheMicState.thinking;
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
    final turn = session.activeSpeechTurn;
    session.activeSpeechTurn = null;
    turn?.cancel();
  }

  /// Probes speech availability proactively on room entry so `isSpeechAvailable`
  /// is already cached false before a live slot starts when mic is unavailable.
  Future<void> probeAvailability() async {
    if (session.speechUnavailableThisSession) return;
    final available = await host.services.speech.available();
    if (!host.mounted || available) return;
    session.speechUnavailableThisSession = true;
    if (session.hasActiveScript && session.activeScript?.speechPrompt != null) {
      _notifyScriptSpeechUnavailable();
    }
  }

  Future<void> handleMicPressed() async {
    if (session.quietMode) return;
    final startPromptId = session.activeScript?.speechPrompt?.id;
    final hasScriptSpeech = startPromptId != null;
    if (session.micState != NocheMicState.ready &&
        session.micState != NocheMicState.notYet &&
        !(hasScriptSpeech && session.micState == NocheMicState.right)) {
      return;
    }
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null || pack == null) return;
    host.recordPlayActivity();
    if (hasScriptSpeech) onSuspendIdle?.call();
    try {
      await _runMicTurn(engine, pack, startPromptId);
    } finally {
      if (hasScriptSpeech &&
          host.mounted &&
          session.activeSpeechTurn == null &&
          session.micState != NocheMicState.listening &&
          session.micState != NocheMicState.thinking) {
        onResumeIdle?.call();
      }
    }
  }

  bool _isStale(int gen) =>
      !host.mounted || gen != session.speechGeneration || session.quietMode;

  void _notifyScriptSpeechUnavailable() {
    session.speechUnavailableThisSession = true;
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
      session.speechFeedbackText = null;
    });
  }

  Future<void> _runMicTurn(
    TownEngine engine,
    TownPack pack,
    String? startPromptId,
  ) async {
    final startGen = session.speechGeneration;
    final available = await host.services.speech.available();
    if (_isStale(startGen)) return;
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
        if (!_isStale(gen) && session.micState == NocheMicState.listening) {
          host.update(() => session.micState = NocheMicState.thinking);
        }
      }),
    );

    final result = await turn.result;
    if (_isStale(gen)) return;
    session.activeSpeechTurn = null;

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
      final isHardwareError =
          err.isNotEmpty && err != 'no-speech' && err != 'no_speech';
      var accepted = false;
      bool act(RoomScriptHost h) {
        if (isHardwareError) {
          session.speechUnavailableThisSession = true;
          h.notifySpeechUnavailable();
          return false;
        }
        return accepted = h.submitSpeechReply(
          transcript: result.topGuess ?? '',
          recognized: TownWordLookup.isUsableSpeechResult(result),
        );
      }

      _dispatchScript(act);
      if (!host.mounted) return;
      final stillHasPrompt = session.activeScript?.speechPrompt != null;
      host.update(() {
        session.micState = accepted
            ? (stillHasPrompt ? NocheMicState.ready : NocheMicState.right)
            : (stillHasPrompt ? NocheMicState.notYet : NocheMicState.ready);
        session.speechFeedbackText = null;
        if (accepted) {
          session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
        }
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
