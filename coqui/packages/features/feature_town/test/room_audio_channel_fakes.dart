import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

/// A [ClipPlayer] whose plays end only when the test (or `stop`) says so.
final class ControlledClipPlayer implements ClipPlayer {
  /// Clips whose preload reports a failure.
  final Set<String> failing = <String>{};

  /// Clips whose preload waits until [releasePreload] is called for them.
  final Set<String> slowPreload = <String>{};

  /// Every clip `play` was asked for, in order.
  final List<String> played = <String>[];

  /// Every clip a preload reported as failed.
  final List<String> preloadFailuresReported = <String>[];

  final List<(String, Completer<bool>)> _active = [];
  final Map<String, List<Completer<void>>> _slow = {};
  int maxActive = 0;
  int stopCalls = 0;

  int get active => _active.length;
  List<String> get activeIds => [for (final a in _active) a.$1];

  /// Ends the oldest active play of [clipId].
  void finish(String clipId, {bool result = true}) {
    final i = _active.indexWhere((a) => a.$1 == clipId);
    if (i < 0) return;
    final entry = _active.removeAt(i);
    entry.$2.complete(result);
  }

  void finishAll() {
    for (final id in activeIds) {
      finish(id);
    }
  }

  void releasePreload(String clipId) {
    for (final c in _slow.remove(clipId) ?? const <Completer<void>>[]) {
      c.complete();
    }
  }

  void releaseAllPreloads() {
    for (final id in _slow.keys.toList()) {
      releasePreload(id);
    }
  }

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = clipIds.toList();
    for (final id in ids) {
      if (slowPreload.contains(id)) {
        final c = Completer<void>();
        (_slow[id] ??= []).add(c);
        await c.future;
      }
    }
    final failed = [
      for (final id in ids)
        if (failing.contains(id)) id,
    ];
    preloadFailuresReported.addAll(failed);
    return failed;
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    played.add(clipId);
    final c = Completer<bool>();
    _active.add((clipId, c));
    if (_active.length > maxActive) maxActive = _active.length;
    return c.future;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    final ending = List.of(_active);
    _active.clear();
    for (final a in ending) {
      a.$2.complete(false);
    }
  }

  @override
  Future<void> unlock() async {}

  @override
  void tone(
    double hz, {
    double at = 0,
    double dur = .1,
    String wave = 'square',
    double vol = .05,
    double? toHz,
  }) {}

  @override
  void noiseBurst({double vol = 1}) {}

  @override
  void loop(String name, bool on) {}

  @override
  bool muted = false;
}

/// Lets queued microtasks and short timers run.
Future<void> settle([int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}
