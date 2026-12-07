/// Records course words heard when subtitle lines finish playing continuously.
/// Pure Dart: no Flutter.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';

/// A timestamped playback position snapshot emitted by the player wrapper.
class PlaybackSample {
  const PlaybackSample({
    required this.seq,
    required this.seconds,
    required this.playing,
    required this.rate,
    required this.nowMs,
    this.seek = false,
    this.closing = false,
  });

  /// Monotonic counter so [ValueNotifier] listeners receive equal-position
  /// state transitions.
  final int seq;
  final double seconds;
  final bool playing;
  final double rate;
  final int nowMs;
  final bool seek;

  /// True for the final position reading captured right as playback
  /// transitions out of `VideoPlayState.playing`.
  final bool closing;
}

/// Resolves subtitle tokens strictly against the course's words.
class CourseWordResolver {
  CourseWordResolver(CourseCatalog course) : _language = course.language {
    final catalog = course as Object;
    final repaso = catalog is RepasoCatalog ? catalog.repaso : null;
    for (final word in repaso?.words ?? const <RepasoWord>[]) {
      _add(word.word);
    }
    for (final pair in course.pairs) {
      _add(pair.word);
    }
    for (final item in course.levelItems) {
      _add(item.word);
    }
  }

  final Language _language;
  final Map<String, String> _exact = <String, String>{};
  final Map<String, String> _normalized = <String, String>{};

  void _add(String word) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return;
    _exact.putIfAbsent(trimmed.toLowerCase(), () => word);
    final edgeTrimmed = WordLookup.trimEdges(trimmed).toLowerCase();
    if (edgeTrimmed.isNotEmpty) {
      _exact.putIfAbsent(edgeTrimmed, () => word);
    }
    final norm = _language.normalize(WordLookup.trimEdges(trimmed)).trim();
    if (norm.isNotEmpty) {
      _normalized.putIfAbsent(norm, () => word);
    }
  }

  /// Returns the canonical course word matching [rawToken], or null when
  /// [rawToken] is not a course word.
  String? resolve(String rawToken) {
    final exactHit = _exact[rawToken.toLowerCase()];
    if (exactHit != null) return exactHit;
    final edgeTrimmed = WordLookup.trimEdges(rawToken).toLowerCase();
    if (edgeTrimmed.isNotEmpty) {
      final edgeHit = _exact[edgeTrimmed];
      if (edgeHit != null) return edgeHit;
    }
    final norm = _language.normalize(WordLookup.trimEdges(rawToken)).trim();
    if (norm.isEmpty) return null;
    return _normalized[norm];
  }

  /// Returns the distinct canonical course words appearing in [line].
  Set<String> courseWordsIn(String line) {
    final words = <String>{};
    for (final token in _language.tokens(line)) {
      final resolved = resolve(token.text);
      if (resolved != null) {
        words.add(resolved);
      }
    }
    return words;
  }
}

/// Tracks continuous playback over a viewing's subtitle cues and credits each
/// finished cue's course words once per line per viewing.
class SubtitleHeardTracker {
  SubtitleHeardTracker({required CourseCatalog course, required this._progress})
    : _resolver = CourseWordResolver(course);

  final CourseWordResolver _resolver;
  final ProgressStore _progress;

  List<Cue> _cues = const [];
  final Set<int> _countedIndices = <int>{};
  final List<({double start, double end})> _playedSpans = [];
  double? _lastSeconds;
  int? _lastWallMs;
  double? _pausedAtSeconds;

  /// Resets all per-viewing state for a new track or viewing.
  void reset(List<Cue> cues) {
    _cues = cues;
    _countedIndices.clear();
    _playedSpans.clear();
    _pausedAtSeconds = null;
    clearAnchor();
  }

  /// Replaces cues on initial async load of a bundled track while preserving
  /// any active playback anchor and played spans from the current viewing.
  /// Resets all state if cues were already loaded.
  void setCues(List<Cue> cues) {
    if (_cues.isNotEmpty) {
      reset(cues);
      return;
    }
    _cues = cues;
    _countedIndices.clear();
  }

  /// Clears the continuous-playback anchor without forgetting counted lines or
  /// played spans for the current viewing.
  void clearAnchor() {
    _lastSeconds = null;
    _lastWallMs = null;
  }

  void _discardUnfinished() {
    _playedSpans.clear();
    _pausedAtSeconds = null;
    clearAnchor();
  }

  /// Processes [sample] and returns the course words credited for any cues
  /// completed by this continuous playback step.
  List<String> record(PlaybackSample sample) {
    if (!sample.seconds.isFinite || sample.seconds < 0) {
      if (sample.seek) {
        _discardUnfinished();
      } else if (!sample.playing) {
        clearAnchor();
      }
      return const [];
    }
    if (sample.seek) {
      _discardUnfinished();
      if (sample.playing) {
        _lastSeconds = sample.seconds;
        _lastWallMs = sample.nowMs;
      }
      return const [];
    }
    if (!sample.playing && !sample.closing) {
      if (_lastSeconds != null) {
        _pausedAtSeconds = _lastSeconds;
      }
      clearAnchor();
      return const [];
    }
    if (_lastSeconds == null || _lastWallMs == null) {
      if (sample.playing) {
        if (_pausedAtSeconds != null &&
            (sample.seconds - _pausedAtSeconds!).abs() > 0.5) {
          _playedSpans.clear();
        }
        _pausedAtSeconds = null;
        _lastSeconds = sample.seconds;
        _lastWallMs = sample.nowMs;
      } else {
        clearAnchor();
      }
      return const [];
    }

    final fromSec = _lastSeconds!;
    final toSec = sample.seconds;
    final dtMedia = toSec - fromSec;
    final dtWallSec = math.max(0, sample.nowMs - _lastWallMs!) / 1000.0;
    final effectiveRate = sample.rate > 0 ? sample.rate : 1.0;
    final maxNatural = (dtWallSec * 1.25 + 0.75) * effectiveRate;

    if (sample.playing) {
      _lastSeconds = toSec;
      _lastWallMs = sample.nowMs;
      _pausedAtSeconds = null;
    } else {
      _pausedAtSeconds = toSec;
      clearAnchor();
    }

    if (dtMedia == 0) {
      return const [];
    }
    if (dtMedia < 0 || dtMedia > maxNatural) {
      _playedSpans.clear();
      if (!sample.playing) {
        _pausedAtSeconds = null;
      }
      return const [];
    }

    _addPlayedSpan(fromSec, toSec);

    final credited = <String>[];
    for (var i = 0; i < _cues.length; i++) {
      if (_countedIndices.contains(i)) continue;
      final cue = _cues[i];
      final startSec = cue.start.inMilliseconds / 1000.0;
      final endSec = cue.end.inMilliseconds / 1000.0;
      final cueLen = endSec - startSec;
      if (cueLen <= 0) continue;
      if (fromSec < endSec &&
          toSec >= endSec - 1e-9 &&
          _playedCoverage(startSec, endSec) >= cueLen * 0.5 - 1e-9) {
        _countedIndices.add(i);
        for (final word in _resolver.courseWordsIn(cue.text)) {
          _progress.heard(word);
          credited.add(word);
        }
      }
    }

    if (credited.isNotEmpty) {
      _progress.flush();
    }
    return credited;
  }

  void _addPlayedSpan(double start, double end) {
    var s = start;
    var e = end;
    final next = <({double start, double end})>[];
    var inserted = false;
    for (final span in _playedSpans) {
      if (span.end < s - 1e-6) {
        next.add(span);
      } else if (e < span.start - 1e-6) {
        if (!inserted) {
          next.add((start: s, end: e));
          inserted = true;
        }
        next.add(span);
      } else {
        s = math.min(s, span.start);
        e = math.max(e, span.end);
      }
    }
    if (!inserted) {
      next.add((start: s, end: e));
    }
    _playedSpans
      ..clear()
      ..addAll(next);
  }

  double _playedCoverage(double startSec, double endSec) {
    var total = 0.0;
    for (final span in _playedSpans) {
      final overlap =
          math.min(span.end, endSec) - math.max(span.start, startSec);
      if (overlap > 0) total += overlap;
    }
    return total;
  }
}
