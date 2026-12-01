/// What one listening gave: the recogniser's alternatives, or an error code
/// (the Web Speech names: no-speech, not-allowed, network, aborted, ...), and the
/// ms from the start of listening to the first sound (juego.js, habEmpieza: `ms`).
class SpeechResult {
  SpeechResult({
    this.alternatives = const [],
    this.error,
    this.msToSound,
    this.confidence,
  });

  List<String> alternatives;
  String? error;
  int? msToSound;
  double? confidence;

  /// The top recognition alternative, or `null` when [alternatives] is empty.
  String? get topGuess => alternatives.isEmpty ? null : alternatives.first;

  /// Normalizes a raw platform confidence value to `(0.0, 1.0]`, or `null`
  /// when unavailable, unsupported (`hasRating == false`), non-finite, or `<= 0.0`.
  ///
  /// Adapter rules:
  /// - Mobile (`speech_to_text`): pass `hasRating: result.hasConfidenceRating`
  ///   and `result.confidence`.
  /// - Web Speech (`SpeechRecognitionAlternative.confidence`): browsers that
  ///   omit confidence (e.g. Android Chrome, Safari) report `0.0`, which maps
  ///   to `null`.
  static double? normalizeConfidence(double? raw, {bool hasRating = true}) {
    if (!hasRating || raw == null || !raw.isFinite || raw <= 0.0) {
      return null;
    }
    return raw > 1.0 ? 1.0 : raw;
  }
}

/// One listening, started by [SpeechListener.listen].
abstract interface class SpeechTurn {
  Future<SpeechResult> get result;
  Future<void> get speechEnd;
  void cancel();
}

/// Speech recognition (docs/hablar/01-decisiones.md).
abstract interface class SpeechListener {
  Future<bool> available();
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  });
}
