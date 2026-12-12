import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_audio_preload.dart';

/// The room's voice: the audio channel, the lines it speaks, what a line puts
/// on screen, and the clips loaded ahead.
final class RoomVoiceLines {
  RoomVoiceLines(
    this.host,
    this.session,
    this.wordMeaning, {
    this.onRoomLineStart,
    this.onRoomLineComplete,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomWordMeaning wordMeaning;
  final void Function(RoomLine line)? onRoomLineStart;
  final void Function(RoomLine line)? onRoomLineComplete;

  /// The channel the room speaks through. The screen makes it and disposes it.
  late RoomAudioChannel audio;

  /// What the clips were last loaded ahead for.
  String? lastPreloadedAudioKey;
  String? _lastBeatLineKey;

  RoomPromptController get _prompts => host.prompts;

  RoomAudioChannel createAudioChannel() {
    return RoomAudioChannel(
      clips: host.services.clips,
      phoneVoice: host.services.phoneVoice,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      onBeatStart: (beat, clipId, usingFallback) {
        if (!host.mounted) return;
        final script = host.activeScript;
        final wasWindowGuestBeat =
            script?.forceWindowGuestForBeat(_lastBeatLineKey) ?? false;
        _lastBeatLineKey = beat.lineKey;
        final isWindowGuestBeat =
            script?.forceWindowGuestForBeat(beat.lineKey) ?? false;
        host.update(() {
          session.lastSpokenClipId = clipId;
          host.showCaption();
          if (isWindowGuestBeat || wasWindowGuestBeat) {
            host.render();
          }
        });
        final fallbackText = beat.fallbackText?.trim();
        if (usingFallback &&
            clipId != null &&
            fallbackText != null &&
            fallbackText.isNotEmpty) {
          _applyFallbackSubtitleText(fallbackText, clipId);
        }
      },
      onSequenceEnd: () {
        if (host.mounted) {
          _clearLastBeatKey();
          host.scheduleCaptionAutoFade();
          if (session.tips != null) host.update(() {});
          host.notifyActivitySettled();
        }
      },
      onBecameIdle: () {
        if (host.mounted) {
          _clearLastBeatKey();
          host.notifyActivitySettled();
        }
      },
    );
  }

  void _clearLastBeatKey() {
    final wasWindowGuestBeat =
        host.activeScript?.forceWindowGuestForBeat(_lastBeatLineKey) ?? false;
    _lastBeatLineKey = null;
    if (wasWindowGuestBeat) {
      host.update(() => host.render());
    }
  }

  void cancelRoomAudio() {
    _lastBeatLineKey = null;
    audio.cancel();
  }

  void sayClip(
    String? clipId, {
    String? fallbackClipId,
    String? fallbackText,
    String? speakerId,
    bool replay = false,
  }) {
    if (replay && session.hasActiveScript && audio.isBusy) return;
    // A replay of the line already on the caption keeps what that line asked
    // for, so its beat start re-opens the card under the same fold rule.
    if (!replay) {
      session.replayLine = null;
      session
        ..captionAsksForAction = false
        ..captionTargetWordIds = const <String>{};
    }
    unawaited(
      audio.say([
        RoomBeat(
          speakerId: speakerId,
          clipId: clipId,
          fallbackClipId: fallbackClipId,
          fallbackText: fallbackText,
        ),
      ]),
    );
  }

  /// One script call's lines, spoken one after another.
  void sayRoomLines(
    List<RoomLine> lines, {
    void Function(Set<String> keys)? onInterrupted,
  }) {
    if (session.captionAsksForAction && lines.isNotEmpty) {
      session.clearCaption();
      wordMeaning.clearSelectedWordMeaning();
    }
    var completed = 0;
    final playback = audio.say([
      for (final line in lines)
        RoomBeat(
          speakerId: line.speakerId,
          lineKey: line.lineKey,
          text: line.text,
          clipId: line.clipId,
          fallbackText: line.text,
          onStart: () {
            session.replayLine = (line: line, clipId: audio.currentClipId);
            _showRoomLine(line);
            onRoomLineStart?.call(line);
          },
          onComplete: () {
            completed++;
            onRoomLineComplete?.call(line);
          },
        ),
    ]);
    // say() settles even when cancel or another sequence skips onSequenceEnd.
    // A completion callback may itself have queued the next request.
    unawaited(
      playback.whenComplete(() {
        if (!host.mounted || completed == lines.length) return;
        onInterrupted?.call({
          for (final line in lines.skip(completed)) ?line.lineKey,
        });
      }),
    );
  }

  void repeatLine(RoomLine line, String? clipId) {
    if (audio.isBusy || session.capturing) return;
    unawaited(
      audio.say([
        RoomBeat(
          speakerId: line.speakerId,
          lineKey: line.lineKey,
          text: line.text,
          clipId: clipId,
          onStart: () => _showRoomLine(line),
        ),
      ]),
    );
  }

  void _showRoomLine(RoomLine line) {
    if (!host.mounted) return;
    host.update(() {
      wordMeaning.clearSelectedWordMeaning();
      session.freeTapLabel = null;
      session.speechFeedbackText = null;
      session.lockedInteractionHint = null;
      session.lastDialogueSpeakerId = line.speakerId;
      session.captionAsksForAction = line.asksForAction;
      session.captionTargetWordIds = {...line.highlightWordIds};
      final spokenText = line.text;
      if (spokenText != null && spokenText.isNotEmpty) {
        if (line.speakerId == host.activeCompanionId) {
          session.companionWarmActive = true;
          session.companionPokeText = spokenText;
          session.dialogueText = null;
        } else {
          session.dialogueText = spokenText;
          session.companionWarmActive = false;
          session.companionPokeText = null;
        }
      }
      host.showCaption();
    });
  }

  void preloadRoomClips({
    required TownPack pack,
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required List<TownNpc> presentNpcs,
    required TownNpc? activeCompanion,
  }) {
    final ids = TownRoomAudioPreload.selectRoomClipIds(
      pack: pack,
      layout: layout,
      snapshot: snapshot,
      presentNpcs: presentNpcs,
      activeCompanion: activeCompanion,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      scriptedRoom: session.hasActiveScript,
    );
    if (ids.isEmpty) return;
    unawaited(
      Future.sync(() => host.services.clips.preload(ids))
          .timeout(RoomAudioChannel.preloadLimit)
          .then((failed) {
            if (!host.mounted || failed.isEmpty) return;
            _prompts.unrecordedClipIds.addAll(failed);
          }, onError: (Object _) {}),
    );
  }

  void _applyFallbackSubtitleText(String text, String clipId) {
    if (!host.mounted) return;
    host.update(() {
      wordMeaning.clearSelectedWordMeaning();
      if (_prompts.localPrompt != null) {
        _prompts.localPrompt = TownActivePrompt(
          kind: _prompts.localPrompt!.kind,
          speakerId: _prompts.localPrompt!.speakerId,
          text: text,
          clipId: clipId,
          dueWordId: _prompts.localPrompt!.dueWordId,
          options: _prompts.localPrompt!.options,
          allowQuietBubbles: _prompts.localPrompt!.allowQuietBubbles,
        );
      }
      if (_prompts.guidanceBeat != null) {
        _prompts.guidanceBeat = TownA1GuidanceBeat(
          mode: _prompts.guidanceBeat!.mode,
          text: text,
          clipId: clipId,
          targetItemId: _prompts.guidanceBeat!.targetItemId,
          targetDoorwayId: _prompts.guidanceBeat!.targetDoorwayId,
          activeNeed: _prompts.guidanceBeat!.activeNeed,
          isRoomGreeting: _prompts.guidanceBeat!.isRoomGreeting,
          introducesComeVerb: _prompts.guidanceBeat!.introducesComeVerb,
          isWordModeled: _prompts.guidanceBeat!.isWordModeled,
        );
      }
      if (session.companionPokeText != null) {
        session.companionPokeText = text;
      }
      if (session.dialogueText != null) {
        session.dialogueText = text;
      }
      if (session.freeTapLabel != null) {
        session.freeTapLabel = text;
      }
      host.render();
    });
  }
}
