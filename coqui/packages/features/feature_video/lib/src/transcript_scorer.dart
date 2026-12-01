/// Migaku-style comprehension score for a transcript. Pure Dart: no Flutter.
library;

import 'package:feature_video/src/transcripts/cue_parser.dart';

/// How one transcript reads for one learner.
class ComprehensionScore {
  const ComprehensionScore({
    required this.totalTokens,
    required this.knownTokens,
    required this.iPlusOneSentences,
  });

  /// Every word in the transcript, repeats counted.
  final int totalTokens;

  /// How many of them the learner knows.
  final int knownTokens;

  /// Sentences with exactly one new word (no progress record at all), the
  /// same i+1 rule as the transcript panel.
  final int iPlusOneSentences;

  /// Share of known words, 0 to 100. An empty transcript is 0.
  double get knownPercent =>
      totalTokens == 0 ? 0 : knownTokens * 100 / totalTokens;

  /// The 95 to 98 per cent band that reads as comprehensible input.
  bool get inSweetSpot => knownPercent >= 95 && knownPercent <= 98;

  /// How far the score is from the sweet spot; 0 inside it.
  double get distanceFromSweetSpot {
    final p = knownPercent;
    if (p < 95) return 95 - p;
    if (p > 98) return p - 98;
    return 0;
  }
}

/// Scores a transcript against the words a learner knows.
class TranscriptScorer {
  /// [normalize] is the course language's word rule; [knownWords] (answered
  /// right) and [seenWords] (any progress record) are normalized here the same
  /// way, so callers may pass raw words. A known word is always seen. With no
  /// [seenWords], only the known words are seen.
  TranscriptScorer({
    required String Function(String?) normalize,
    required Iterable<String> knownWords,
    Iterable<String> seenWords = const [],
  }) : _normalize = normalize,
       _known = _keys(knownWords, normalize) {
    _seen.addAll(_known);
    _seen.addAll(_keys(seenWords, normalize));
  }

  static Set<String> _keys(
    Iterable<String> words,
    String Function(String?) normalize,
  ) => {
    for (final w in words)
      if (normalize(w).trim().isNotEmpty) normalize(w).trim(),
  };

  final String Function(String?) _normalize;
  final Set<String> _known;
  final _seen = <String>{};

  static final _sentenceBreak = RegExp('[.!?¿¡؟…\n\r]+');
  static final _space = RegExp(r'\s+');

  /// Scores a `.vtt` or `.srt` subtitle track by parsing its cues first so
  /// headers, cue ids, and timestamps never count as words. Falls back to
  /// [score] when [raw] has no timed cues.
  ComprehensionScore scoreSubtitles(String raw) {
    final cues = parseSubtitles(raw);
    if (cues.isNotEmpty) {
      return score(cues.map((c) => c.text).join('\n'));
    }
    return score(raw);
  }

  ComprehensionScore score(String transcript) {
    var total = 0;
    var known = 0;
    var iPlusOne = 0;
    for (final sentence in transcript.split(_sentenceBreak)) {
      final tokens = [
        for (final t in _normalize(sentence).split(_space))
          if (t.isNotEmpty) t,
      ];
      if (tokens.isEmpty) continue;
      total += tokens.length;
      known += tokens.where(_known.contains).length;
      if (tokens.where((t) => !_seen.contains(t)).length == 1) iPlusOne++;
    }
    return ComprehensionScore(
      totalTokens: total,
      knownTokens: known,
      iPlusOneSentences: iPlusOne,
    );
  }
}
