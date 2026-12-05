/// One sound at a time for a sheet (app.html: LOOP, `paraLeer`): a second touch
/// on what is playing stops it, a touch on another button replaces it, and
/// closing the sheet stops it.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/foundation.dart';

class ClipLoop extends ChangeNotifier {
  ClipLoop({required this.clips, required this.haptics, this.phoneVoice});

  final ClipPlayer clips;
  final Haptics haptics;
  final PhoneVoice? phoneVoice;

  // What is playing now is the run that has this number; a run that another
  // has overtaken, or that closing has ended, goes no further.
  int _loop = 0;
  bool _disposed = false;
  String? _playing;
  String? _speaking;
  final Map<String, Future<bool>> _ready = {};

  /// The clip that is playing now, or null.
  String? get playing => _playing;

  /// The word being spoken by the phone's voice now, or null.
  String? get speaking => _speaking;

  /// Whether either a clip or the phone's voice is currently active.
  bool get isActive => _playing != null || _speaking != null;

  /// Whether [phoneVoice] can currently speak [locale]. Never cached.
  bool canSpeak(String locale) {
    final voice = phoneVoice;
    if (voice == null) return false;
    try {
      return voice.canSpeak(locale);
    } on Object {
      return false;
    }
  }

  /// Makes [clipId] ready once. False when it cannot be made ready: the button
  /// for it hides.
  Future<bool> ready(String clipId) => _ready.putIfAbsent(clipId, () async {
    try {
      return !(await clips.preload([clipId])).contains(clipId);
    } on Object {
      return false; // a clip that cannot be made ready: its button hides
    }
  });

  /// Touch on the button of [clipId].
  void toggle(String clipId) {
    haptics.tick();
    final was = _playing == clipId;
    stopNow();
    if (was) return; // a second touch stops it
    final k = ++_loop;
    _setState(playing: clipId, speaking: null);
    unawaited(() async {
      final isReady = await ready(clipId);
      if (_loop != k) return;
      if (!isReady) {
        _setState(playing: null, speaking: null);
        return;
      }
      try {
        await clips.play(clipId);
      } on Object {
        // a clip that fails to play just ends
      }
      if (_loop == k) _setState(playing: null, speaking: null);
    }());
  }

  /// Touch on the phone-voice speaker for [text] in [locale].
  void toggleSpeak(String text, {required String locale}) {
    haptics.tick();
    final was = _speaking == text;
    if (was) {
      stopNow();
      return;
    }
    final voice = phoneVoice;
    if (voice == null || clips.muted || !canSpeak(locale)) {
      stopNow();
      return;
    }
    final k = ++_loop;
    unawaited(clips.stop());
    _setState(playing: null, speaking: text);
    try {
      final future = voice.speak(text, locale: locale);
      unawaited(
        future.then<void>(
          (_) {
            if (_loop == k) _setState(playing: null, speaking: null);
          },
          onError: (Object _) {
            if (_loop == k) _setState(playing: null, speaking: null);
          },
        ),
      );
    } on Object {
      if (_loop == k) _setState(playing: null, speaking: null);
    }
  }

  /// Whatever is playing stops, and no run of it goes on.
  void stopNow() {
    _loop++;
    unawaited(clips.stop());
    _stopPhoneVoice();
    _setState(playing: null, speaking: null);
  }

  /// The sheet closed: the same, once; nothing is notified after it.
  void closed() {
    if (_disposed) return;
    _loop++;
    unawaited(clips.stop());
    _stopPhoneVoice();
    _playing = null;
    _speaking = null;
  }

  void _stopPhoneVoice() => stopPhoneVoice(phoneVoice);

  void _setState({required String? playing, required String? speaking}) {
    if (_disposed || (_playing == playing && _speaking == speaking)) return;
    _playing = playing;
    _speaking = speaking;
    notifyListeners();
  }

  @override
  void dispose() {
    closed();
    _disposed = true;
    super.dispose();
  }
}

/// Stops [voice] without throwing or leaking an unhandled future error.
void stopPhoneVoice(PhoneVoice? voice) {
  if (voice == null) return;
  try {
    unawaited(voice.stop().catchError((Object _) {}));
  } on Object {
    // Stopping the phone's voice is best-effort and must not block sheet close.
  }
}
