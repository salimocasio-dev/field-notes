/// The phone's voice: what says a learner's own word, which has no recording.
///
/// A spoken line is a clip like any other, with an id that starts [_prefix] ([phoneVoiceId]), so the session and the
/// screen ask the one player for it. [PhoneVoiceClips] wraps the real player: a spoken id goes to the voice, every
/// other call to the player.
///
/// The voice itself is handed in as plain functions (a feature may not add a plugin), and may be missing: then every
/// spoken id is reported as not ready and does not play.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_review/src/motion.dart';

/// Says [text] in [locale] (a recogniser locale, `es-US`); completes true when it was said to its end, false when it
/// was stopped or could not be said.
typedef SpeakText = Future<bool> Function(
  String text, {
  required String locale,
});

/// Stops the voice.
typedef StopSpeaking = Future<void> Function();

/// Whether the phone has a voice for [locale], answered at once.
typedef CanSpeakText = bool Function(String locale);

const String _prefix = 'voz:';

/// The clip id of [text] said by the phone's voice.
String phoneVoiceId(String text) => '$_prefix$text';

/// The text a spoken clip id says, or null when [id] is a recording's.
String? phoneVoiceText(String id) =>
    id.startsWith(_prefix) ? id.substring(_prefix.length) : null;

/// The real player with the phone's voice beside it.
class PhoneVoiceClips implements ClipPlayer {
  PhoneVoiceClips({
    required this.inner,
    required this.locale,
    required this.wait,
    this.speakText,
    this.stopSpeaking,
    this.canSpeakText,
  });

  /// The player of the recordings and the made sounds.
  final ClipPlayer inner;

  /// The course's recogniser locale: the voice to ask for.
  final String locale;

  /// The host's wait: how long a voice may take before it is given up.
  final Future<void> Function(Duration d) wait;

  final SpeakText? speakText;
  final StopSpeaking? stopSpeaking;
  final CanSpeakText? canSpeakText;

  /// The line the voice is saying now; completed false to give it up.
  Completer<bool>? _turn;

  /// Whether there is a voice for this course now.
  bool get hasVoice {
    if (speakText == null) return false;
    try {
      return canSpeakText?.call(locale) ?? true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> unlock() => inner.unlock();

  @override
  Future<List<String>> preload(Iterable<String> clipIds) {
    final ids = clipIds.toList();
    final recorded = [
      for (final id in ids)
        if (phoneVoiceText(id) == null) id,
    ];
    if (recorded.length == ids.length) return inner.preload(ids);
    return () async {
      final failed = (await inner.preload(recorded)).toSet();
      final voice = hasVoice;
      return [
        for (final id in {...ids})
          if (failed.contains(id) || (!voice && phoneVoiceText(id) != null)) id,
      ];
    }();
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    final text = phoneVoiceText(clipId);
    return text == null
        ? inner.play(clipId, limit: limit)
        : _speak(text, limit);
  }

  Future<bool> _speak(String text, Duration? limit) async {
    if (muted || !hasVoice) return false;
    // a line still being said is stopped first: a voice may queue them
    unawaited(_giveUp());
    final turn = _turn = Completer<bool>();
    void finish(bool said) {
      if (!turn.isCompleted) turn.complete(said);
    }

    void startLimit() {
      // a voice that never says it has ended must not freeze a review
      unawaited(
        wait(limit ?? ReviewMotion.voiceLimit(text.length)).then((_) {
          if (!turn.isCompleted && identical(_turn, turn)) {
            unawaited(_giveUp());
          }
        }),
      );
    }

    final pending = _pendingStop;
    if (pending != null) {
      // the old line's stop must be over first, or it may cancel this one; the limit covers the wait
      startLimit();
      await Future.any<void>([pending, turn.future]);
      if (turn.isCompleted) {
        if (identical(_turn, turn)) _turn = null;
        return false;
      }
    }

    try {
      unawaited(
        speakText!(
          text,
          locale: locale,
        ).then<void>(finish, onError: (Object _) => finish(false)),
      );
    } catch (_) {
      finish(false);
    }
    if (pending == null && !turn.isCompleted) startLimit();
    final said = await turn.future;
    if (identical(_turn, turn)) _turn = null;
    return said;
  }

  /// The stop of the line given up last, while it is not over.
  Future<void>? _pendingStop;

  /// The line being said ends here, not said to its end.
  Future<void> _giveUp() async {
    final turn = _turn;
    if (turn == null) return;
    _turn = null;
    if (turn.isCompleted) return;
    turn.complete(false);
    // the stop is asked at once; what a next line waits for is this stop and every earlier one
    final earlier = _pendingStop;
    final stopping = () async {
      try {
        await stopSpeaking?.call();
      } catch (_) {
        // a voice that cannot be stopped is left alone
      }
    }();
    final both = earlier == null
        ? stopping
        : Future.wait<void>([earlier, stopping]).then<void>((_) {});
    _pendingStop = both;
    await both;
    if (identical(_pendingStop, both)) _pendingStop = null;
  }

  @override
  Future<void> stop() async {
    final voice = _giveUp();
    await inner.stop();
    await voice;
  }

  @override
  bool get muted => inner.muted;

  @override
  set muted(bool value) {
    inner.muted = value;
    if (value) unawaited(_giveUp());
  }

  @override
  void tone(
    double hz, {
    double at = 0,
    double dur = .1,
    String wave = 'square',
    double vol = .05,
    double? toHz,
  }) => inner.tone(hz, at: at, dur: dur, wave: wave, vol: vol, toHz: toHz);

  @override
  void noiseBurst({double vol = 1}) => inner.noiseBurst(vol: vol);

  @override
  void loop(String name, bool on) => inner.loop(name, on);
}
