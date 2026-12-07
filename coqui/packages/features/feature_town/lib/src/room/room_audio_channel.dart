import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/foundation.dart';

/// One spoken line in a room: the caption, the clip(s) that voice it and the
/// words it proves.
final class RoomBeat {
  const RoomBeat({
    this.speakerId,
    this.text,
    this.clipId,
    this.fallbackClipId,
    this.fallbackText,
    this.provesWordIds = const <String>[],
    this.onStart,
    this.guard,
  });

  final String? speakerId;

  /// The caption line.
  final String? text;
  final String? clipId;
  final String? fallbackClipId;

  /// The caption to show when the fallback clip is the one that plays.
  final String? fallbackText;

  /// Words proven when this beat starts, not before.
  final List<String> provesWordIds;

  /// Runs exactly when this beat becomes current (the UI swap).
  final VoidCallback? onStart;

  /// Checked right before the beat starts. False drops this beat and the rest
  /// of the sequence, without [RoomAudioChannel.onSequenceEnd].
  final bool Function()? guard;
}

/// The only place in feature_town that plays or stops voice for a room. One
/// voice at a time: every [say], one-shot or [cancel] bumps a generation,
/// stops the player at once and drops whatever was queued.
///
/// Only a failed `preload` marks a clip unrecorded. A `play` that returns
/// false (stopped by the next line, or by a cancel) never blacklists a clip.
final class RoomAudioChannel extends ChangeNotifier {
  RoomAudioChannel({
    required this.clips,
    required this.unrecordedClipIds,
    this.phoneVoice,
    this.onWordsProven,
    this.onBeatStart,
    this.onSequenceEnd,
    this.gap = const Duration(milliseconds: 250), // non-motion
  });

  final ClipPlayer clips;
  final PhoneVoice? phoneVoice;

  /// Shared with the screen. The channel only ever adds to it.
  final Set<String> unrecordedClipIds;
  final void Function(List<String> wordIds)? onWordsProven;
  final void Function(RoomBeat beat, String? clipId, bool usingFallback)?
  onBeatStart;
  final VoidCallback? onSequenceEnd;
  final Duration gap;

  int _generation = 0;
  int? _activeGlossGen;
  Timer? _gapTimer;
  Completer<void>? _gapCompleter;
  Future<void>? _pendingVoiceStop;
  RoomBeat? _current;
  String? _currentClipId;
  bool _disposed = false;

  RoomBeat? get current => _current;

  /// The clip actually playing for [current] (primary or fallback), or null
  /// for a silent beat.
  String? get currentClipId => _currentClipId;

  /// Plays [beats] strictly in order, replacing anything running or queued.
  Future<void> say(List<RoomBeat> beats) async {
    if (_disposed) return;
    final gen = _interrupt();
    _clearCurrent();
    for (var i = 0; i < beats.length; i++) {
      final beat = beats[i];
      var usingFallback = false;
      var clipId = await _usable(beat.clipId);
      if (clipId == null) {
        if (_stale(gen)) return;
        clipId = await _usable(beat.fallbackClipId);
        usingFallback = clipId != null;
      }
      if (_stale(gen)) return;
      await clips.stop();
      if (_stale(gen)) return;
      final guard = beat.guard;
      if (guard != null && !guard()) {
        _clearCurrent();
        return;
      }
      _current = beat;
      _currentClipId = clipId;
      notifyListeners();
      // The beat's own UI swap first, so a fallback caption set from
      // onBeatStart is never overwritten by it.
      beat.onStart?.call();
      onBeatStart?.call(beat, clipId, usingFallback);
      if (beat.provesWordIds.isNotEmpty) {
        onWordsProven?.call(beat.provesWordIds);
      }
      if (_stale(gen)) return;
      if (clipId != null) {
        // Never blacklist from play: false only means it was stopped.
        await clips.play(clipId);
      }
      if (_stale(gen)) return;
      if (i < beats.length - 1) {
        await _wait();
        if (_stale(gen)) return;
      }
    }
    _clearCurrent();
    onSequenceEnd?.call();
  }

  /// A tapped word's gloss: interrupts the voice but keeps the caption.
  Future<void> sayWordGloss(String clipId) => playOneShotEffectClip(clipId);

  /// Stops any active or pending word-gloss clip or phone-voice playback
  /// without interrupting unrelated room dialogue.
  void stopWordGloss() {
    if (_disposed) return;
    if (_activeGlossGen == _generation) {
      _interrupt();
      return;
    }
    final voiceStop = _stopPhoneVoice();
    _pendingVoiceStop = voiceStop;
    unawaited(voiceStop);
  }

  /// Speaks [text] using the offline [phoneVoice] when available and unmuted.
  Future<void> sayWordWithPhoneVoice(
    String text, {
    required String locale,
  }) async {
    if (_disposed) return;
    final trimmed = text.trim();
    if (!_canSpeakPhoneVoice(trimmed, locale)) return;
    final gen = _interrupt();
    _activeGlossGen = gen;
    await _speakAtGeneration(gen, trimmed, locale);
  }

  /// Plays [clipId] if recorded, otherwise falls back to speaking
  /// [fallbackText] with [phoneVoice].
  Future<void> sayWordGlossWithFallback(
    String? clipId, {
    required String fallbackText,
    required String locale,
  }) async {
    if (_disposed) return;
    final id = clipId?.trim();
    if (id != null && id.isNotEmpty && !unrecordedClipIds.contains(id)) {
      final gen = _interrupt();
      _activeGlossGen = gen;
      final failed = await clips.preload(<String>[id]);
      if (!failed.contains(id)) {
        if (_stale(gen)) return;
        await clips.stop();
        if (_stale(gen)) return;
        await clips.play(id);
        if (_activeGlossGen == gen) _activeGlossGen = null;
        if (!_stale(gen)) onSequenceEnd?.call();
        return;
      }
      unrecordedClipIds.add(id);
      if (_stale(gen)) return;
      final trimmed = fallbackText.trim();
      if (!_canSpeakPhoneVoice(trimmed, locale)) {
        if (_activeGlossGen == gen) _activeGlossGen = null;
        if (!_stale(gen)) onSequenceEnd?.call();
        return;
      }
      await _speakAtGeneration(gen, trimmed, locale);
      return;
    }
    await sayWordWithPhoneVoice(fallbackText, locale: locale);
  }

  /// Plays one clip over nothing else, leaving [current] untouched.
  Future<void> playOneShotEffectClip(String clipId) async {
    if (_disposed) return;
    final gen = _interrupt();
    final id = clipId.trim();
    if (id.isEmpty || unrecordedClipIds.contains(id)) {
      onSequenceEnd?.call();
      return;
    }
    final failed = await clips.preload(<String>[id]);
    if (failed.contains(id)) {
      unrecordedClipIds.add(id);
      if (!_stale(gen)) onSequenceEnd?.call();
      return;
    }
    if (_stale(gen)) return;
    await clips.stop();
    if (_stale(gen)) return;
    await clips.play(id);
    if (_stale(gen)) return;
    onSequenceEnd?.call();
  }

  /// Drops running and queued speech. No [onSequenceEnd].
  void cancel() {
    if (_disposed) return;
    _interrupt();
    _clearCurrent();
  }

  @override
  void dispose() {
    if (_disposed) return;
    cancel();
    _disposed = true;
    super.dispose();
  }

  bool _stale(int gen) => _disposed || gen != _generation;

  int _interrupt() {
    _generation++;
    _activeGlossGen = null;
    _gapTimer?.cancel();
    _gapTimer = null;
    final waiting = _gapCompleter;
    _gapCompleter = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    unawaited(clips.stop());
    final voiceStop = _stopPhoneVoice();
    _pendingVoiceStop = voiceStop;
    unawaited(voiceStop);
    return _generation;
  }

  Future<void> _stopPhoneVoice() async {
    final voice = phoneVoice;
    if (voice == null) return;
    try {
      await voice.stop();
    } on Object {
      // Best-effort offline voice stop.
    }
  }

  bool _canSpeakPhoneVoice(String trimmedText, String locale) {
    final voice = phoneVoice;
    if (trimmedText.isEmpty || voice == null || clips.muted) return false;
    try {
      return voice.canSpeak(locale);
    } on Object {
      return false;
    }
  }

  Future<void> _speakAtGeneration(
    int gen,
    String trimmedText,
    String locale,
  ) async {
    final voice = phoneVoice;
    if (voice == null) {
      if (_activeGlossGen == gen) _activeGlossGen = null;
      return;
    }
    await clips.stop();
    await _pendingVoiceStop;
    if (_stale(gen)) return;
    if (clips.muted) {
      if (_activeGlossGen == gen) _activeGlossGen = null;
      return;
    }
    try {
      await voice.speak(trimmedText, locale: locale);
    } on Object {
      // Best-effort offline voice playback.
    }
    if (_activeGlossGen == gen) _activeGlossGen = null;
    if (!_stale(gen)) onSequenceEnd?.call();
  }

  void _clearCurrent() {
    if (_current == null && _currentClipId == null) return;
    _current = null;
    _currentClipId = null;
    if (!_disposed) notifyListeners();
  }

  /// The clip to play for [raw], or null when it is blank, already known
  /// unrecorded, or fails to preload (which records it).
  Future<String?> _usable(String? raw) async {
    final id = raw?.trim();
    if (id == null || id.isEmpty || unrecordedClipIds.contains(id)) {
      return null;
    }
    final failed = await clips.preload(<String>[id]);
    if (failed.contains(id)) {
      unrecordedClipIds.add(id);
      return null;
    }
    return id;
  }

  Future<void> _wait() {
    final done = Completer<void>();
    _gapCompleter = done;
    _gapTimer = Timer(gap, () {
      _gapTimer = null;
      _gapCompleter = null;
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }
}
