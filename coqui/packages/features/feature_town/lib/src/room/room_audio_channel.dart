import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/foundation.dart';

/// One spoken line in a room: the caption and the clip(s) that voice it.
final class RoomBeat {
  const RoomBeat({
    this.speakerId,
    this.lineKey,
    this.text,
    this.clipId,
    this.fallbackClipId,
    this.fallbackText,
    this.onStart,
    this.onComplete,
    this.guard,
  });

  final String? speakerId;
  final String? lineKey;

  /// The caption line.
  final String? text;
  final String? clipId;
  final String? fallbackClipId;

  /// The caption to show when the fallback clip is the one that plays.
  final String? fallbackText;

  /// Runs exactly when this beat becomes current (the UI swap).
  final VoidCallback? onStart;

  /// Runs right after this beat finishes playing (before any inter-beat gap).
  final VoidCallback? onComplete;

  /// Checked right before the beat starts. False drops this beat and the rest
  /// of the sequence, without [RoomAudioChannel.onSequenceEnd].
  final bool Function()? guard;
}

final class _PendingWordGloss {
  _PendingWordGloss({
    this.clipId,
    this.fallbackText,
    this.locale,
    required this.done,
  });

  final String? clipId;
  final String? fallbackText;
  final String? locale;
  final Completer<void> done;
}

/// The only place in feature_town that plays or stops voice for a room. One
/// voice at a time: every [say], one-shot or [cancel] bumps a generation,
/// stops the player at once and drops whatever was queued. Word-gloss taps
/// while dialogue is playing queue cleanly behind the active dialogue.
///
/// Only a failed `preload` marks a clip unrecorded. A `play` that returns
/// false (stopped by the next line, or by a cancel) never blacklists a clip.
final class RoomAudioChannel extends ChangeNotifier {
  RoomAudioChannel({
    required this.clips,
    required this.unrecordedClipIds,
    this.phoneVoice,
    this.onBeatStart,
    this.onSequenceEnd,
    this.onBecameIdle,
    this.gap = const Duration(milliseconds: 250), // non-motion
    Duration Function(RoomBeat beat)? silentBeatDuration,
  }) : silentBeatDuration = silentBeatDuration ?? defaultSilentBeatDuration;

  /// Default silent-beat hold when a beat has no playable audio clip.
  static Duration defaultSilentBeatDuration(RoomBeat beat) {
    final trimmed = (beat.text ?? beat.fallbackText ?? '').trim();
    if (trimmed.isEmpty) return Duration.zero;
    final words = trimmed
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final ms = (1200 + words * 220).clamp(1500, 3200);
    return Duration(milliseconds: ms); // non-motion
  }

  final ClipPlayer clips;
  final PhoneVoice? phoneVoice;

  /// Shared with the screen. The channel only ever adds to it.
  final Set<String> unrecordedClipIds;
  final void Function(RoomBeat beat, String? clipId, bool usingFallback)?
  onBeatStart;
  final VoidCallback? onSequenceEnd;

  /// Called whenever the channel transitions to idle (normal end, guard drop,
  /// or [cancel]).
  final VoidCallback? onBecameIdle;
  final Duration gap;
  final Duration Function(RoomBeat beat) silentBeatDuration;

  static const preloadLimit = Duration(seconds: 4); // non-motion
  static const playbackLimit = Duration(seconds: 15); // non-motion
  void Function()? _cancelAwait;
  bool get playingOrLoading =>
      isBusy || _activeGlossGen != null || _effectActive;
  bool _effectActive = false;
  int _generation = 0;
  int get generation => _generation;

  // Release even a lost adapter completion on replacement. Late events
  // cannot stop a newer clip or fire progression callbacks.
  Future<T?> _bounded<T>(Future<T> Function() operation, Duration limit) async {
    final done = Completer<T?>();
    void cancel() {
      if (!done.isCompleted) done.complete(null);
    }

    _cancelAwait = cancel;
    final timer = Timer(limit, cancel);
    try {
      unawaited(
        Future.sync(operation).then<void>((v) {
          if (!done.isCompleted) done.complete(v);
        }, onError: (Object _) => cancel()),
      );
      return await done.future;
    } finally {
      timer.cancel();
      if (identical(_cancelAwait, cancel)) _cancelAwait = null;
    }
  }

  Future<void> _stop() async {
    try {
      await clips.stop().timeout(preloadLimit);
    } on Object {
      // Continue with captions if the device is offline.
    }
  }

  Future<bool> _play(String id, int gen) async {
    final ok = await _bounded(() => clips.play(id), playbackLimit);
    if (ok == null && !_stale(gen)) await _stop();
    return ok == true;
  }

  int? _activeGlossGen;
  bool _sayActive = false;
  bool _trailingGlossCancelled = false;
  _PendingWordGloss? _queuedGloss;
  Timer? _gapTimer;
  Completer<void>? _gapCompleter;
  Future<void>? _pendingVoiceStop;
  RoomBeat? _current;
  String? _currentClipId;
  bool _disposed = false;

  RoomBeat? get current => _current;

  /// Whether a `say` call is preloading, stopping, or actively speaking a beat.
  bool get isBusy => _sayActive || _current != null;

  /// The clip actually playing for [current] (primary or fallback), or null
  /// for a silent beat.
  String? get currentClipId => _currentClipId;

  /// Plays [beats] strictly in order, replacing anything running or queued.
  Future<void> say(List<RoomBeat> beats) async {
    if (_disposed) return;
    final gen = _interrupt();
    _sayActive = true;
    _clearCurrent();
    try {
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
        await _stop();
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
        if (_stale(gen)) return;
        // Run the reading interval alongside playback. A late failure
        // only waits for the unexpired part of the interval.
        final reading = _waitFor(silentBeatDuration(beat));
        final played = clipId != null && await _play(clipId, gen);
        if (_stale(gen)) return;
        if (!played) {
          await reading;
        } else {
          _finishGap();
        }
        if (_stale(gen)) return;
        beat.onComplete?.call();
        if (_stale(gen)) return;
        if (i < beats.length - 1) {
          await _wait();
          if (_stale(gen)) return;
        }
      }
      _clearCurrent();
      while (_queuedGloss != null && !_stale(gen)) {
        final gloss = _queuedGloss!;
        _queuedGloss = null;
        _activeGlossGen = gen;
        _trailingGlossCancelled = false;
        try {
          await _wait();
          if (_stale(gen)) return;
          if (_trailingGlossCancelled) break;
          await _playQueuedGloss(gen, gloss);
        } finally {
          if (_activeGlossGen == gen) _activeGlossGen = null;
          _trailingGlossCancelled = false;
          if (!gloss.done.isCompleted) gloss.done.complete();
        }
      }
      if (!_stale(gen)) {
        _sayActive = false;
        onSequenceEnd?.call();
      }
    } finally {
      if (_generation == gen) {
        _sayActive = false;
        _clearCurrent();
        final leftover = _queuedGloss;
        _queuedGloss = null;
        if (leftover != null && !leftover.done.isCompleted) {
          leftover.done.complete();
        }
        if (!_disposed && !isBusy) {
          onBecameIdle?.call();
        }
      }
    }
  }

  Future<void> _enqueueGloss({
    String? clipId,
    String? fallbackText,
    String? locale,
  }) {
    final prev = _queuedGloss;
    if (prev != null && !prev.done.isCompleted) prev.done.complete();
    final pending = _PendingWordGloss(
      clipId: clipId,
      fallbackText: fallbackText,
      locale: locale,
      done: Completer<void>(),
    );
    _queuedGloss = pending;
    return pending.done.future;
  }

  Future<void> _playQueuedGloss(int gen, _PendingWordGloss gloss) async {
    _activeGlossGen = gen;
    try {
      final id = gloss.clipId?.trim();
      if (id != null && id.isNotEmpty && !unrecordedClipIds.contains(id)) {
        final failed = await _bounded(() => clips.preload([id]), preloadLimit);
        if (failed != null && !failed.contains(id)) {
          if (_stale(gen) || _trailingGlossCancelled) return;
          await _stop();
          if (_stale(gen) || _trailingGlossCancelled) return;
          await _play(id, gen);
          return;
        }
        if (failed != null) unrecordedClipIds.add(id);
        if (_stale(gen) || _trailingGlossCancelled) return;
      }
      if (_stale(gen) || _trailingGlossCancelled) return;
      final text = gloss.fallbackText?.trim();
      final locale = gloss.locale;
      if (text != null && locale != null && _canSpeakPhoneVoice(text, locale)) {
        await _speakPhoneVoiceOnly(gen, text, locale);
      }
    } finally {
      if (_activeGlossGen == gen) _activeGlossGen = null;
      if (!gloss.done.isCompleted) gloss.done.complete();
    }
  }

  /// A tapped word's gloss: queues behind active dialogue without interrupting
  /// it, or plays immediately when no dialogue is running.
  Future<void> sayWordGloss(String clipId) {
    if (_disposed) return Future<void>.value();
    if (_sayActive) return _enqueueGloss(clipId: clipId);
    return _playStandaloneClipGloss(clipId);
  }

  /// Stops any active or pending word-gloss clip or phone-voice playback
  /// without interrupting unrelated room dialogue.
  void stopWordGloss() {
    if (_disposed) return;
    final queued = _queuedGloss;
    _queuedGloss = null;
    if (queued != null && !queued.done.isCompleted) queued.done.complete();
    if (_activeGlossGen == _generation) {
      if (_sayActive) {
        _trailingGlossCancelled = true;
        _activeGlossGen = null;
        _stopGapAndPlayback();
        return;
      }
      _interrupt();
      return;
    }
    final voiceStop = _stopPhoneVoice();
    _pendingVoiceStop = voiceStop;
    unawaited(voiceStop);
  }

  /// Speaks [text] using the offline [phoneVoice] when available and unmuted,
  /// queueing behind active dialogue rather than interrupting it.
  Future<void> sayWordWithPhoneVoice(
    String text, {
    required String locale,
  }) async {
    if (_disposed) return;
    final trimmed = text.trim();
    if (!_canSpeakPhoneVoice(trimmed, locale)) return;
    if (_sayActive) {
      await _enqueueGloss(fallbackText: trimmed, locale: locale);
      return;
    }
    final gen = _interrupt();
    _activeGlossGen = gen;
    await _speakAtGeneration(gen, trimmed, locale);
  }

  /// Plays [clipId] if recorded, otherwise falls back to speaking
  /// [fallbackText] with [phoneVoice], queueing behind active dialogue.
  Future<void> sayWordGlossWithFallback(
    String? clipId, {
    required String fallbackText,
    required String locale,
  }) async {
    if (_disposed) return;
    if (_sayActive) {
      await _enqueueGloss(
        clipId: clipId,
        fallbackText: fallbackText,
        locale: locale,
      );
      return;
    }
    final id = clipId?.trim();
    if (id != null && id.isNotEmpty && !unrecordedClipIds.contains(id)) {
      final gen = _interrupt();
      _activeGlossGen = gen;
      final failed = await _bounded(() => clips.preload([id]), preloadLimit);
      if (failed != null && !failed.contains(id)) {
        if (_stale(gen)) return;
        await _stop();
        if (_stale(gen)) return;
        await _play(id, gen);
        if (_activeGlossGen == gen) _activeGlossGen = null;
        return;
      }
      if (failed != null) unrecordedClipIds.add(id);
      if (_stale(gen)) return;
      final trimmed = fallbackText.trim();
      if (!_canSpeakPhoneVoice(trimmed, locale)) {
        if (_activeGlossGen == gen) _activeGlossGen = null;
        return;
      }
      await _speakAtGeneration(gen, trimmed, locale);
      return;
    }
    await sayWordWithPhoneVoice(fallbackText, locale: locale);
  }

  Future<void> _playStandaloneClipGloss(String clipId) async {
    if (_disposed) return;
    final gen = _interrupt();
    _activeGlossGen = gen;
    final id = clipId.trim();
    if (id.isEmpty || unrecordedClipIds.contains(id)) {
      if (_activeGlossGen == gen) _activeGlossGen = null;
      return;
    }
    final failed = await _bounded(() => clips.preload([id]), preloadLimit);
    if (failed == null || failed.contains(id)) {
      if (failed != null) unrecordedClipIds.add(id);
      if (_activeGlossGen == gen) _activeGlossGen = null;
      return;
    }
    if (_stale(gen)) return;
    await _stop();
    if (_stale(gen)) return;
    await _play(id, gen);
    if (_activeGlossGen == gen) _activeGlossGen = null;
  }

  /// Plays one clip over nothing else, leaving [current] untouched.
  Future<void> playOneShotEffectClip(String clipId) async {
    if (_disposed) return;
    final gen = _interrupt();
    _effectActive = true;
    try {
      final id = clipId.trim();
      if (id.isEmpty || unrecordedClipIds.contains(id)) {
        onSequenceEnd?.call();
        return;
      }
      final failed = await _bounded(() => clips.preload([id]), preloadLimit);
      if (failed == null || failed.contains(id)) {
        if (failed != null) unrecordedClipIds.add(id);
        if (!_stale(gen)) onSequenceEnd?.call();
        return;
      }
      if (_stale(gen)) return;
      await _stop();
      if (_stale(gen)) return;
      await _play(id, gen);
      if (_stale(gen)) return;
      onSequenceEnd?.call();
    } finally {
      if (!_stale(gen)) _effectActive = false;
    }
  }

  /// Drops running and queued speech. No [onSequenceEnd].
  void cancel() {
    if (_disposed) return;
    _interrupt();
    _clearCurrent();
    if (!_disposed && !isBusy) {
      onBecameIdle?.call();
    }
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
    _cancelAwait?.call();
    _effectActive = false;
    _generation++;
    _activeGlossGen = null;
    _sayActive = false;
    _trailingGlossCancelled = false;
    final queued = _queuedGloss;
    _queuedGloss = null;
    if (queued != null && !queued.done.isCompleted) queued.done.complete();
    _stopGapAndPlayback();
    return _generation;
  }

  void _finishGap() {
    _gapTimer?.cancel();
    _gapTimer = null;
    final waiting = _gapCompleter;
    _gapCompleter = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  void _stopGapAndPlayback() {
    _finishGap();
    unawaited(_stop());
    final voiceStop = _stopPhoneVoice();
    _pendingVoiceStop = voiceStop;
    unawaited(voiceStop);
  }

  Future<void> _stopPhoneVoice() async {
    final voice = phoneVoice;
    if (voice == null) return;
    try {
      await voice.stop().timeout(preloadLimit);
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

  Future<void> _speakPhoneVoiceOnly(
    int gen,
    String trimmedText,
    String locale,
  ) async {
    final voice = phoneVoice;
    if (voice == null) return;
    await _stop();
    await _pendingVoiceStop;
    if (_stale(gen) || _trailingGlossCancelled || clips.muted) return;
    try {
      await voice.speak(trimmedText, locale: locale).timeout(playbackLimit);
    } on Object {
      // Best-effort offline voice playback.
    }
  }

  Future<void> _speakAtGeneration(
    int gen,
    String trimmedText,
    String locale,
  ) async {
    if (phoneVoice == null) {
      if (_activeGlossGen == gen) _activeGlossGen = null;
      return;
    }
    await _speakPhoneVoiceOnly(gen, trimmedText, locale);
    if (_activeGlossGen == gen) _activeGlossGen = null;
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
    final failed = await _bounded(() => clips.preload([id]), preloadLimit);
    if (failed == null || failed.contains(id)) {
      if (failed != null) unrecordedClipIds.add(id);
      return null;
    }
    return id;
  }

  Future<void> _wait() => _waitFor(gap);

  Future<void> _waitFor(Duration duration) {
    if (duration <= Duration.zero) return Future<void>.value();
    final done = Completer<void>();
    _gapCompleter = done;
    _gapTimer = Timer(duration, () {
      _gapTimer = null;
      _gapCompleter = null;
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }
}
