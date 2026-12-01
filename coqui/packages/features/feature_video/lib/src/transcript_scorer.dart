/// Migaku-style comprehension score for a transcript. Pure Dart: no Flutter.
library;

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

  /// Sentences with exactly one word the learner does not know.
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
  /// [normalize] is the course language's word rule; [knownWords] are
  /// normalized here the same way, so callers may pass raw words.
  TranscriptScorer({
    required String Function(String?) normalize,
    required Iterable<String> knownWords,
  }) : _normalize = normalize,
       _known = {
         for (final w in knownWords)
           if (normalize(w).trim().isNotEmpty) normalize(w).trim(),
       };

  final String Function(String?) _normalize;
  final Set<String> _known;

  static final _sentenceBreak = RegExp('[.!?¿¡…\n\r]+');
  static final _space = RegExp(r'\s+');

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
      final unknown = tokens.where((t) => !_known.contains(t)).length;
      total += tokens.length;
      known += tokens.length - unknown;
      if (unknown == 1) iPlusOne++;
    }
    return ComprehensionScore(
      totalTokens: total,
      knownTokens: known,
      iPlusOneSentences: iPlusOne,
    );
  }
}
