/// One sound at a time for a sheet (app.html: LOOP, `paraLeer`): a second touch
/// on what is playing stops it, a touch on another button replaces it, and
/// closing the sheet stops it.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/foundation.dart';

class ClipLoop extends ChangeNotifier {
  ClipLoop({required this.clips, required this.haptics});

  final ClipPlayer clips;
  final Haptics haptics;

  // What is playing now is the run that has this number; a run that another
  // has overtaken, or that closing has ended, goes no further.
  int _loop = 0;
  bool _disposed = false;
  String? _playing;
  final Map<String, Future<bool>> _ready = {};

  /// The clip that is playing now, or null.
  String? get playing => _playing;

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
    _setPlaying(clipId);
    unawaited(() async {
      final isReady = await ready(clipId);
      if (_loop != k) return;
      if (!isReady) {
        _setPlaying(null);
        return;
      }
      try {
        await clips.play(clipId);
      } on Object {
        // a clip that fails to play just ends
      }
      if (_loop == k) _setPlaying(null);
    }());
  }

  /// Whatever is playing stops, and no run of it goes on.
  void stopNow() {
    _loop++;
    unawaited(clips.stop());
    _setPlaying(null);
  }

  /// The sheet closed: the same, once; nothing is notified after it.
  void closed() {
    if (_disposed) return;
    _loop++;
    unawaited(clips.stop());
  }

  void _setPlaying(String? id) {
    if (_disposed || _playing == id) return;
    _playing = id;
    notifyListeners();
  }

  @override
  void dispose() {
    closed();
    _disposed = true;
    super.dispose();
  }
}
