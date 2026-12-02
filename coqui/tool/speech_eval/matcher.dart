import 'models.dart';
import 'normalizer.dart';

/// Recognizer errors representing infrastructure/permission/network failures
/// rather than valid speech-recognition outcomes.
const Set<String> infrastructureSpeechErrors = {
  'not-allowed',
  'service-not-allowed',
  'network',
  'audio-capture',
  'language-not-supported',
  'aborted',
};

/// Strict top-1 speech recognizer evaluator for Gate #3.
///
/// Always evaluates ONLY `trial.alternatives.first` (`alternatives[1..]` are
/// never inspected), mirrors `SpeechResult.normalizeConfidence` semantics where
/// `confidence == null` does not reject platforms without ratings, and applies
/// whole-token digit normalization and deterministic distractor matching.
final class Top1SpeechMatcher {
  Top1SpeechMatcher(this.suite, {double? minConfidenceOverride})
    : effectiveMinConfidence =
          minConfidenceOverride ?? suite.defaultMinConfidence {
    if (!effectiveMinConfidence.isFinite ||
        effectiveMinConfidence < 0.0 ||
        effectiveMinConfidence > 1.0) {
      throw RangeError.range(
        effectiveMinConfidence,
        0,
        1,
        'minConfidenceOverride',
      );
    }
  }

  final EvalSuite suite;
  final double effectiveMinConfidence;

  final Map<String, _CompiledPrompt> _compiledCache = {};

  TrialEvaluation evaluateTrial({
    required String sessionId,
    required String platform,
    required RecordedTrial trial,
  }) {
    final prompt = suite.promptById(trial.promptId);
    if (prompt == null) {
      throw FormatException(
        'Unknown promptId "${trial.promptId}" for suite "${suite.id}".',
      );
    }
    final compiled = _compiledCache.putIfAbsent(
      prompt.id,
      () => _compilePrompt(prompt),
    );

    final topGuess = trial.alternatives.isEmpty
        ? null
        : trial.alternatives.first;
    final normalizedPlatform = platform.trim().toLowerCase();
    final effectiveConfidence = normalizeConfidence(trial.confidence);

    if (trial.error != null && trial.error!.trim().isNotEmpty) {
      final normalizedErr = trial.error!.trim().toLowerCase();
      final isInfrastructureError = infrastructureSpeechErrors.contains(
        normalizedErr,
      );
      return _buildEvaluation(
        sessionId: sessionId,
        platform: normalizedPlatform,
        prompt: prompt,
        topGuess: topGuess,
        normalizedTokens: const [],
        confidence: effectiveConfidence,
        error: trial.error,
        isInfrastructureError: isInfrastructureError,
        outcome: SpeechEvalOutcome.unrecognized,
        matchedItemId: null,
        unrecognizedReason: UnrecognizedReason.asrError,
      );
    }

    if (effectiveConfidence != null &&
        effectiveConfidence < effectiveMinConfidence) {
      return _buildEvaluation(
        sessionId: sessionId,
        platform: normalizedPlatform,
        prompt: prompt,
        topGuess: topGuess,
        normalizedTokens: const [],
        confidence: effectiveConfidence,
        error: trial.error,
        outcome: SpeechEvalOutcome.unrecognized,
        matchedItemId: null,
        unrecognizedReason: UnrecognizedReason.lowConfidence,
      );
    }

    final tokens = tokenizeNormalized(
      topGuess,
      script: suite.script,
      digitWords: suite.digitWords,
    );
    if (tokens.isEmpty) {
      return _buildEvaluation(
        sessionId: sessionId,
        platform: normalizedPlatform,
        prompt: prompt,
        topGuess: topGuess,
        normalizedTokens: tokens,
        confidence: effectiveConfidence,
        error: trial.error,
        outcome: SpeechEvalOutcome.unrecognized,
        matchedItemId: null,
        unrecognizedReason: UnrecognizedReason.emptyTranscript,
      );
    }

    final targetMatched = compiled.acceptedFormTokens.any(
      (form) => containsTokenSequence(tokens, form),
    );

    String? bestDistractorId;
    var bestDistractorLength = -1;
    for (final distractor in compiled.distractors) {
      for (final form in distractor.forms) {
        if (containsTokenSequence(tokens, form)) {
          if (form.length > bestDistractorLength) {
            bestDistractorLength = form.length;
            bestDistractorId = distractor.id;
          }
        }
      }
    }

    final SpeechEvalOutcome outcome;
    final String? matchedItemId;
    final UnrecognizedReason? unrecognizedReason;

    if (targetMatched && bestDistractorId != null) {
      outcome = SpeechEvalOutcome.unrecognized;
      matchedItemId = null;
      unrecognizedReason = UnrecognizedReason.ambiguousMatch;
    } else if (targetMatched) {
      outcome = SpeechEvalOutcome.accepted;
      matchedItemId = prompt.targetId;
      unrecognizedReason = null;
    } else if (bestDistractorId != null) {
      outcome = SpeechEvalOutcome.wrongValidItem;
      matchedItemId = bestDistractorId;
      unrecognizedReason = null;
    } else {
      outcome = SpeechEvalOutcome.unrecognized;
      matchedItemId = null;
      unrecognizedReason = UnrecognizedReason.noMatch;
    }

    return _buildEvaluation(
      sessionId: sessionId,
      platform: normalizedPlatform,
      prompt: prompt,
      topGuess: topGuess,
      normalizedTokens: tokens,
      confidence: effectiveConfidence,
      error: trial.error,
      outcome: outcome,
      matchedItemId: matchedItemId,
      unrecognizedReason: unrecognizedReason,
    );
  }

  _CompiledPrompt _compilePrompt(EvalPrompt prompt) {
    final acceptedFormTokens = <List<String>>[];
    final acceptedKeys = <String>{};
    for (final form in prompt.acceptedForms) {
      final tokens = tokenizeNormalized(
        form,
        script: suite.script,
        digitWords: suite.digitWords,
      );
      if (tokens.isEmpty) continue;
      acceptedFormTokens.add(tokens);
      acceptedKeys.add(tokens.join('\u0000'));
    }

    final mergedRaw = <String, List<String>>{
      for (final entry in suite.sharedDistractors.entries)
        entry.key: entry.value,
      for (final entry in prompt.distractors.entries) entry.key: entry.value,
    };
    mergedRaw.remove(prompt.targetId);

    final sortedIds = mergedRaw.keys.toList()..sort();
    final distractors = <_CompiledDistractor>[];
    for (final id in sortedIds) {
      final forms = <List<String>>[];
      for (final rawForm in mergedRaw[id]!) {
        final tokens = tokenizeNormalized(
          rawForm,
          script: suite.script,
          digitWords: suite.digitWords,
        );
        if (tokens.isEmpty) continue;
        if (acceptedKeys.contains(tokens.join('\u0000'))) continue;
        forms.add(tokens);
      }
      if (forms.isNotEmpty) {
        distractors.add(_CompiledDistractor(id: id, forms: forms));
      }
    }

    return _CompiledPrompt(
      acceptedFormTokens: acceptedFormTokens,
      distractors: distractors,
    );
  }

  TrialEvaluation _buildEvaluation({
    required String sessionId,
    required String platform,
    required EvalPrompt prompt,
    required String? topGuess,
    required List<String> normalizedTokens,
    required double? confidence,
    required String? error,
    bool isInfrastructureError = false,
    required SpeechEvalOutcome outcome,
    required String? matchedItemId,
    required UnrecognizedReason? unrecognizedReason,
  }) {
    var isTrueAccept = false;
    var isFalseAccept = false;
    var isFalseReject = false;
    var isUnintelligibleHandled = false;
    var isUnintelligibleFalseMiss = false;

    if (!isInfrastructureError) {
      switch (prompt.intent) {
        case EvalTrialIntent.target:
          isTrueAccept = outcome == SpeechEvalOutcome.accepted;
          isFalseReject = !isTrueAccept;
        case EvalTrialIntent.wrongItem:
          isFalseAccept = outcome == SpeechEvalOutcome.accepted;
        case EvalTrialIntent.unintelligible:
          isFalseAccept = outcome == SpeechEvalOutcome.accepted;
          isUnintelligibleHandled = outcome == SpeechEvalOutcome.unrecognized;
          isUnintelligibleFalseMiss =
              outcome == SpeechEvalOutcome.wrongValidItem ||
              outcome == SpeechEvalOutcome.missed;
      }
    }

    return TrialEvaluation(
      sessionId: sessionId,
      platform: platform,
      promptId: prompt.id,
      category: prompt.category,
      intent: prompt.intent,
      targetId: prompt.targetId,
      topGuess: topGuess,
      normalizedTokens: normalizedTokens,
      confidence: confidence,
      error: error,
      isInfrastructureError: isInfrastructureError,
      outcome: outcome,
      matchedItemId: matchedItemId,
      unrecognizedReason: unrecognizedReason,
      isTrueAccept: isTrueAccept,
      isFalseAccept: isFalseAccept,
      isFalseReject: isFalseReject,
      isUnintelligibleHandled: isUnintelligibleHandled,
      isUnintelligibleFalseMiss: isUnintelligibleFalseMiss,
    );
  }
}

final class _CompiledPrompt {
  const _CompiledPrompt({
    required this.acceptedFormTokens,
    required this.distractors,
  });

  final List<List<String>> acceptedFormTokens;
  final List<_CompiledDistractor> distractors;
}

final class _CompiledDistractor {
  const _CompiledDistractor({required this.id, required this.forms});

  final String id;
  final List<List<String>> forms;
}
