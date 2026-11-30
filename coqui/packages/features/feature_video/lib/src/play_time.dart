/// Counts the time a video really plays: only while the player says it is
/// playing (not paused, not buffering, not ended).
class PlayTimeCounter {
  PlayTimeCounter(this._nowMs);

  final int Function() _nowMs;

  int? _since;
  int _pendingMs = 0;
  int _countedMs = 0;

  /// Whether the clock is running.
  bool get running => _since != null;

  /// Starts the clock (playing) or stops it (anything else).
  void setPlaying(bool playing) {
    if (playing) {
      _since ??= _nowMs();
    } else {
      _tally();
      _since = null;
    }
  }

  /// Every ms played since this counter was made, including the running stretch.
  int get playedMs {
    final since = _since;
    if (since == null) return _countedMs;
    final run = _nowMs() - since;
    return _countedMs + (run > 0 ? run : 0);
  }

  /// The minutes played since the last call, and starts that count again.
  /// The clock keeps running if the video still plays.
  double takeMinutes() {
    _tally();
    final m = _pendingMs / 6e4;
    _pendingMs = 0;
    return m;
  }

  void _tally() {
    final since = _since;
    if (since == null) return;
    final now = _nowMs();
    final run = now - since;
    if (run > 0) {
      _pendingMs += run;
      _countedMs += run;
    }
    _since = now;
  }
}
