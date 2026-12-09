import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/widgets.dart';

/// Counts active play time in Town: only while the screen is visible and
/// within an idle window after the latest interaction.
class TownPlayTimeCounter {
  static const int defaultIdleWindowMs = 60000;

  TownPlayTimeCounter(this._nowMs, {this.idleWindowMs = defaultIdleWindowMs})
    : assert(idleWindowMs > 0);

  final int Function() _nowMs;
  final int idleWindowMs;

  bool _visible = false;
  int? _lastActivityMs;
  int? _countedThroughMs;
  int _pendingMs = 0;
  int _countedMs = 0;

  bool get visible => _visible;

  /// Whether an active play window is currently running.
  bool get running {
    final last = _lastActivityMs;
    if (!_visible || last == null) return false;
    final now = _nowMs();
    return now >= last && now < last + idleWindowMs;
  }

  /// Total active milliseconds counted so far, including any open idle window.
  int get playedMs {
    final last = _lastActivityMs;
    final through = _countedThroughMs;
    if (!_visible || last == null || through == null) return _countedMs;
    final now = _nowMs();
    if (now <= through) return _countedMs;
    final activeEnd = math.min(now, last + idleWindowMs);
    return _countedMs + (activeEnd > through ? activeEnd - through : 0);
  }

  /// Updates whether the screen is visible; hiding tallies and closes the window.
  void setVisible(bool visible) {
    if (visible == _visible) return;
    if (!visible) {
      _tallyAt(_nowMs());
      _visible = false;
      _lastActivityMs = null;
      _countedThroughMs = null;
    } else {
      _visible = true;
      _lastActivityMs = null;
      _countedThroughMs = null;
    }
  }

  /// Marks a user interaction and opens or extends the active idle window.
  void recordActivity() {
    if (!_visible) return;
    final now = _nowMs();
    _tallyAt(now);
    _lastActivityMs = now;
    _countedThroughMs = now;
  }

  /// Returns active minutes accrued since the last call and resets the pending bucket.
  double takeMinutes() {
    _tallyAt(_nowMs());
    final m = _pendingMs / 6e4;
    _pendingMs = 0;
    return m;
  }

  void _tallyAt(int now) {
    if (!_visible) return;
    final last = _lastActivityMs;
    final through = _countedThroughMs;
    if (last == null || through == null) return;
    if (now <= through) return;
    final activeEnd = math.min(now, last + idleWindowMs);
    if (activeEnd > through) {
      final run = activeEnd - through;
      _pendingMs += run;
      _countedMs += run;
      _countedThroughMs = activeEnd;
    }
    if (now >= last + idleWindowMs) {
      _lastActivityMs = null;
      _countedThroughMs = null;
    }
  }
}

/// Tracks active Town screen play time across visibility, app lifecycle, and
/// periodic flushes to [ProgressStore.addLearningMinutes] (never streak days).
class TownPlayTimeTracker with WidgetsBindingObserver {
  // Periodic play-time flush interval.
  static const defaultFlushInterval = Duration(seconds: 30); // non-motion

  TownPlayTimeTracker({
    required this._progress,
    required this._clock,
    this.flushInterval = defaultFlushInterval,
    this.idleWindowMs = TownPlayTimeCounter.defaultIdleWindowMs,
  }) : _counter = TownPlayTimeCounter(
         _clock.nowMs,
         idleWindowMs: idleWindowMs,
       ) {
    _appForeground = _isForegroundState(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
  }

  final Duration flushInterval;
  final int idleWindowMs;

  ProgressStore _progress;
  Clock _clock;
  TownPlayTimeCounter _counter;

  bool _screenVisible = false;
  late bool _appForeground;
  bool _disposed = false;
  Timer? _flushTimer;

  static bool _isForegroundState(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  /// Sets whether the host screen is currently active and visible.
  void setScreenVisible(bool visible) {
    if (_disposed || visible == _screenVisible) return;
    _screenVisible = visible;
    _syncCounterVisibility();
  }

  void _syncCounterVisibility() {
    final nextVisible = _screenVisible && _appForeground;
    if (nextVisible == _counter.visible) return;
    if (!nextVisible) {
      _counter.setVisible(false);
      flush();
      _stopFlushTimer();
    } else {
      _counter.setVisible(true);
    }
  }

  /// Records a learner interaction when the screen is active.
  void recordActivity() {
    if (_disposed || !_counter.visible) return;
    _counter.recordActivity();
    _ensureFlushTimer();
  }

  /// Flushes accrued learning minutes without marking a streak day.
  void flush() {
    if (_disposed) return;
    final m = _counter.takeMinutes();
    if (m > 0) {
      _progress.addLearningMinutes(m);
    }
  }

  /// Flushes to the old store and switches to updated [progress] / [clock] instances.
  void updateServices({required ProgressStore progress, required Clock clock}) {
    if (_disposed) return;
    if (identical(_progress, progress) && identical(_clock, clock)) return;
    flush();
    _progress = progress;
    if (!identical(_clock, clock)) {
      final wasVisible = _counter.visible;
      _stopFlushTimer();
      _clock = clock;
      _counter = TownPlayTimeCounter(_clock.nowMs, idleWindowMs: idleWindowMs);
      _counter.setVisible(wasVisible);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    final nextForeground = _isForegroundState(state);
    if (nextForeground == _appForeground) return;
    _appForeground = nextForeground;
    _syncCounterVisibility();
  }

  /// Stops timers/observers and flushes any remaining active minutes.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopFlushTimer();
    WidgetsBinding.instance.removeObserver(this);
    _counter.setVisible(false);
    final m = _counter.takeMinutes();
    if (m > 0) {
      _progress.addLearningMinutes(m);
    }
  }

  void _ensureFlushTimer() {
    _flushTimer ??= Timer.periodic(flushInterval, _onFlushTick);
  }

  void _stopFlushTimer() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  void _onFlushTick(Timer _) {
    if (_disposed) {
      _stopFlushTimer();
      return;
    }
    flush();
    if (!_counter.running) {
      _stopFlushTimer();
    }
  }
}
