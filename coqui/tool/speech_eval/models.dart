import 'normalizer.dart';

/// Prompt category for Gate #3 speech accuracy evaluation.
enum EvalCategory {
  minimalPair('minimal_pair', 'Minimal Pairs'),
  spokenNumber('spoken_number', 'Spoken Numbers'),
  prVocab('pr_vocab', 'PR Vocabulary'),
  unintelligible('unintelligible', 'Unintelligible / Noise');

  const EvalCategory(this.jsonValue, this.label);

  final String jsonValue;
  final String label;

  static EvalCategory fromJson(Object? raw) {
    for (final value in EvalCategory.values) {
      if (value.jsonValue == raw) return value;
    }
    throw FormatException('Unknown EvalCategory: $raw');
  }
}

/// Expected intent of a trial in an evaluation suite.
enum EvalTrialIntent {
  target('target'),
  wrongItem('wrong_item'),
  unintelligible('unintelligible');

  const EvalTrialIntent(this.jsonValue);

  final String jsonValue;

  static EvalTrialIntent fromJson(Object? raw) {
    for (final value in EvalTrialIntent.values) {
      if (value.jsonValue == raw) return value;
    }
    throw FormatException('Unknown EvalTrialIntent: $raw');
  }
}

/// Top-1 speech matching outcome, matching `TownSpeechOutcomeKind` JSON names.
enum SpeechEvalOutcome {
  accepted('accepted'),
  wrongValidItem('wrong_valid_item'),
  unrecognized('unrecognized'),
  missed('missed');

  const SpeechEvalOutcome(this.jsonValue);

  final String jsonValue;

  static SpeechEvalOutcome fromJson(Object? raw) {
    for (final value in SpeechEvalOutcome.values) {
      if (value.jsonValue == raw) return value;
    }
    throw FormatException('Unknown SpeechEvalOutcome: $raw');
  }
}

/// Why a trial resolved to [SpeechEvalOutcome.unrecognized].
enum UnrecognizedReason {
  asrError('asr_error'),
  emptyTranscript('empty_transcript'),
  lowConfidence('low_confidence'),
  noMatch('no_match'),
  ambiguousMatch('ambiguous_match');

  const UnrecognizedReason(this.jsonValue);

  final String jsonValue;
}

/// Per-platform Gate #3 verdict.
enum PlatformVerdict {
  pass('pass'),
  fail('fail'),
  incomplete('incomplete');

  const PlatformVerdict(this.jsonValue);

  final String jsonValue;
}

/// Overall Gate #3 go/no-go recommendation.
enum GateRecommendation {
  goPlatformSpeech('go_platform_speech'),
  noGoSwitchToOnDevice('no_go_switch_to_on_device'),
  incomplete('incomplete');

  const GateRecommendation(this.jsonValue);

  final String jsonValue;
}

/// A single prompt in an [EvalSuite].
final class EvalPrompt {
  EvalPrompt({
    required this.id,
    required this.category,
    required this.intent,
    required this.targetId,
    required this.promptDisplay,
    this.expectedSpoken,
    required List<String> acceptedForms,
    Map<String, List<String>> distractors = const {},
    this.notes,
  }) : acceptedForms = List<String>.unmodifiable(acceptedForms),
       distractors = _freezeDistractors(distractors) {
    if (id.trim().isEmpty) {
      throw const FormatException('EvalPrompt.id must be non-empty.');
    }
    if (targetId.trim().isEmpty) {
      throw FormatException('EvalPrompt($id).targetId must be non-empty.');
    }
    if (promptDisplay.trim().isEmpty) {
      throw FormatException('EvalPrompt($id).promptDisplay must be non-empty.');
    }
    if (intent != EvalTrialIntent.unintelligible &&
        this.acceptedForms.isEmpty) {
      throw FormatException(
        'EvalPrompt($id).acceptedForms must be non-empty for $intent.',
      );
    }
  }

  factory EvalPrompt.fromJson(Object? raw) {
    final map = _requireMap(raw, 'EvalPrompt');
    final id = _requireNonEmptyString(map, 'id', 'EvalPrompt');
    return EvalPrompt(
      id: id,
      category: EvalCategory.fromJson(map['category']),
      intent: EvalTrialIntent.fromJson(map['intent']),
      targetId: _requireNonEmptyString(map, 'targetId', 'EvalPrompt($id)'),
      promptDisplay: _requireNonEmptyString(
        map,
        'promptDisplay',
        'EvalPrompt($id)',
      ),
      expectedSpoken: _optionalString(map, 'expectedSpoken', 'EvalPrompt($id)'),
      acceptedForms: _requireStringList(
        map,
        'acceptedForms',
        'EvalPrompt($id)',
      ),
      distractors: _optionalDistractors(map, 'distractors', 'EvalPrompt($id)'),
      notes: _optionalString(map, 'notes', 'EvalPrompt($id)'),
    );
  }

  final String id;
  final EvalCategory category;
  final EvalTrialIntent intent;
  final String targetId;
  final String promptDisplay;
  final String? expectedSpoken;
  final List<String> acceptedForms;
  final Map<String, List<String>> distractors;
  final String? notes;

  Map<String, Object?> toJson() => {
    'id': id,
    'category': category.jsonValue,
    'intent': intent.jsonValue,
    'targetId': targetId,
    'promptDisplay': promptDisplay,
    if (expectedSpoken != null) 'expectedSpoken': expectedSpoken,
    'acceptedForms': acceptedForms,
    if (distractors.isNotEmpty) 'distractors': distractors,
    if (notes != null) 'notes': notes,
  };
}

/// Checked-in or custom speech evaluation prompt suite (`schemaVersion == 1`).
final class EvalSuite {
  EvalSuite({
    required this.schemaVersion,
    required this.id,
    required this.languageCode,
    this.script = 'Latn',
    required this.locale,
    this.unrecognizedReply = 'unrecognized',
    this.defaultMinConfidence = 0.35,
    Map<String, String> digitWords = const {},
    Map<String, List<String>> sharedDistractors = const {},
    required List<EvalPrompt> prompts,
  }) : digitWords = Map<String, String>.unmodifiable(digitWords),
       sharedDistractors = _freezeDistractors(sharedDistractors),
       prompts = List<EvalPrompt>.unmodifiable(prompts) {
    if (schemaVersion != 1) {
      throw FormatException(
        'EvalSuite.schemaVersion must be 1 (got $schemaVersion).',
      );
    }
    if (id.trim().isEmpty) {
      throw const FormatException('EvalSuite.id must be non-empty.');
    }
    if (languageCode.trim().isEmpty) {
      throw const FormatException('EvalSuite.languageCode must be non-empty.');
    }
    if (script.trim().isEmpty) {
      throw const FormatException('EvalSuite.script must be non-empty.');
    }
    if (locale.trim().isEmpty) {
      throw const FormatException('EvalSuite.locale must be non-empty.');
    }
    if (!defaultMinConfidence.isFinite ||
        defaultMinConfidence < 0.0 ||
        defaultMinConfidence > 1.0) {
      throw FormatException(
        'EvalSuite.defaultMinConfidence must be in [0.0, 1.0] (got $defaultMinConfidence).',
      );
    }
    if (this.prompts.isEmpty) {
      throw const FormatException('EvalSuite.prompts must not be empty.');
    }
    final seen = <String>{};
    for (final prompt in this.prompts) {
      if (!seen.add(prompt.id)) {
        throw FormatException('Duplicate EvalPrompt id "${prompt.id}".');
      }
    }
  }

  factory EvalSuite.fromJson(Object? raw) {
    final map = _requireMap(raw, 'EvalSuite');
    final version = _requireInt(map, 'schemaVersion', 'EvalSuite');
    final promptsRaw = map['prompts'];
    if (promptsRaw is! List) {
      throw const FormatException('EvalSuite.prompts must be a JSON array.');
    }
    final digitWordsRaw = map['digitWords'];
    final digitWords = <String, String>{};
    if (digitWordsRaw != null) {
      if (digitWordsRaw is! Map) {
        throw const FormatException(
          'EvalSuite.digitWords must be a JSON object.',
        );
      }
      for (final entry in digitWordsRaw.entries) {
        if (entry.key is! String || entry.value is! String) {
          throw const FormatException(
            'EvalSuite.digitWords entries must be String -> String.',
          );
        }
        digitWords[entry.key as String] = entry.value as String;
      }
    }
    final defaultMinConfRaw = map['defaultMinConfidence'];
    double defaultMinConf = 0.35;
    if (defaultMinConfRaw != null) {
      if (defaultMinConfRaw is! num) {
        throw const FormatException(
          'EvalSuite.defaultMinConfidence must be a number.',
        );
      }
      defaultMinConf = defaultMinConfRaw.toDouble();
    }

    return EvalSuite(
      schemaVersion: version,
      id: _requireNonEmptyString(map, 'id', 'EvalSuite'),
      languageCode: _requireNonEmptyString(map, 'languageCode', 'EvalSuite'),
      script: _optionalString(map, 'script', 'EvalSuite') ?? 'Latn',
      locale: _requireNonEmptyString(map, 'locale', 'EvalSuite'),
      unrecognizedReply:
          _optionalString(map, 'unrecognizedReply', 'EvalSuite') ??
          'unrecognized',
      defaultMinConfidence: defaultMinConf,
      digitWords: digitWords,
      sharedDistractors: _optionalDistractors(
        map,
        'sharedDistractors',
        'EvalSuite',
      ),
      prompts: [for (final item in promptsRaw) EvalPrompt.fromJson(item)],
    );
  }

  final int schemaVersion;
  final String id;
  final String languageCode;
  final String script;
  final String locale;
  final String unrecognizedReply;
  final double defaultMinConfidence;
  final Map<String, String> digitWords;
  final Map<String, List<String>> sharedDistractors;
  final List<EvalPrompt> prompts;

  late final Map<String, EvalPrompt> promptsById = Map.unmodifiable({
    for (final p in prompts) p.id: p,
  });

  EvalPrompt? promptById(String id) => promptsById[id];

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'languageCode': languageCode,
    'script': script,
    'locale': locale,
    'unrecognizedReply': unrecognizedReply,
    'defaultMinConfidence': defaultMinConfidence,
    'digitWords': digitWords,
    'sharedDistractors': sharedDistractors,
    'prompts': [for (final p in prompts) p.toJson()],
  };
}

/// One recorded speech recognition trial from a live device or fixture.
final class RecordedTrial {
  RecordedTrial({
    required this.promptId,
    List<String> alternatives = const [],
    num? confidence,
    num? rawConfidence,
    bool hasConfidenceRating = true,
    this.error,
    this.msToSound,
    this.audioClip,
    this.notes,
  }) : hasConfidenceRating = hasConfidenceRating,
       alternatives = List<String>.unmodifiable(alternatives),
       rawConfidence = (rawConfidence ?? confidence)?.toDouble(),
       confidence = normalizeConfidence(
         confidence ?? rawConfidence,
         hasRating: hasConfidenceRating,
       ) {
    if (promptId.trim().isEmpty) {
      throw const FormatException('RecordedTrial.promptId must be non-empty.');
    }
  }

  factory RecordedTrial.fromJson(Object? raw) {
    final map = _requireMap(raw, 'RecordedTrial');
    final promptId = _requireNonEmptyString(map, 'promptId', 'RecordedTrial');

    final List<String> alternatives;
    if (map['alternatives'] != null) {
      alternatives = _requireStringList(
        map,
        'alternatives',
        'RecordedTrial($promptId)',
      );
    } else {
      final topGuess = _optionalString(
        map,
        'topGuess',
        'RecordedTrial($promptId)',
      );
      alternatives = (topGuess != null && topGuess.isNotEmpty)
          ? [topGuess]
          : const [];
    }

    final hasRatingRaw = map['hasConfidenceRating'];
    final bool hasRating;
    if (hasRatingRaw == null) {
      hasRating = true;
    } else if (hasRatingRaw is bool) {
      hasRating = hasRatingRaw;
    } else {
      throw FormatException(
        'RecordedTrial($promptId).hasConfidenceRating must be a bool.',
      );
    }

    final rawConfNum = _optionalNum(
      map,
      'rawConfidence',
      'RecordedTrial($promptId)',
    );
    final confNum = _optionalNum(map, 'confidence', 'RecordedTrial($promptId)');
    final effectiveRawConf = rawConfNum ?? confNum;
    final effectiveConf = confNum ?? rawConfNum;

    return RecordedTrial(
      promptId: promptId,
      alternatives: alternatives,
      confidence: effectiveConf,
      rawConfidence: effectiveRawConf,
      hasConfidenceRating: hasRating,
      error: _optionalString(map, 'error', 'RecordedTrial($promptId)'),
      msToSound: _optionalInt(map, 'msToSound', 'RecordedTrial($promptId)'),
      audioClip: _optionalString(map, 'audioClip', 'RecordedTrial($promptId)'),
      notes: _optionalString(map, 'notes', 'RecordedTrial($promptId)'),
    );
  }

  final String promptId;
  final List<String> alternatives;
  final double? confidence;
  final double? rawConfidence;
  final bool hasConfidenceRating;
  final String? error;
  final int? msToSound;
  final String? audioClip;
  final String? notes;

  Map<String, Object?> toJson() => {
    'promptId': promptId,
    'alternatives': alternatives,
    if (confidence != null) 'confidence': confidence,
    if (rawConfidence != null) 'rawConfidence': rawConfidence,
    if (!hasConfidenceRating) 'hasConfidenceRating': hasConfidenceRating,
    if (error != null) 'error': error,
    if (msToSound != null) 'msToSound': msToSound,
    if (audioClip != null) 'audioClip': audioClip,
    if (notes != null) 'notes': notes,
  };
}

/// One recorded session of trials on a specific platform (`schemaVersion == 1`).
final class RecordedSession {
  RecordedSession({
    required this.schemaVersion,
    required this.sessionId,
    required String platform,
    this.captureMode,
    this.device,
    this.locale,
    this.speakerId,
    this.recordedAt,
    required List<RecordedTrial> trials,
  }) : platform = platform.trim().toLowerCase(),
       trials = List<RecordedTrial>.unmodifiable(trials) {
    if (schemaVersion != 1) {
      throw FormatException(
        'RecordedSession.schemaVersion must be 1 (got $schemaVersion).',
      );
    }
    if (sessionId.trim().isEmpty) {
      throw const FormatException(
        'RecordedSession.sessionId must be non-empty.',
      );
    }
    if (this.platform.isEmpty) {
      throw const FormatException(
        'RecordedSession.platform must be non-empty.',
      );
    }
  }

  factory RecordedSession.fromJson(Object? raw) {
    final map = _requireMap(raw, 'RecordedSession');
    final version = _requireInt(map, 'schemaVersion', 'RecordedSession');
    final sessionId = _requireNonEmptyString(
      map,
      'sessionId',
      'RecordedSession',
    );
    final trialsRaw = map['trials'];
    if (trialsRaw is! List) {
      throw FormatException(
        'RecordedSession($sessionId).trials must be a JSON array.',
      );
    }

    return RecordedSession(
      schemaVersion: version,
      sessionId: sessionId,
      platform: _requireNonEmptyString(
        map,
        'platform',
        'RecordedSession($sessionId)',
      ),
      captureMode: _optionalString(
        map,
        'captureMode',
        'RecordedSession($sessionId)',
      ),
      device: _optionalString(map, 'device', 'RecordedSession($sessionId)'),
      locale: _optionalString(map, 'locale', 'RecordedSession($sessionId)'),
      speakerId: _optionalString(
        map,
        'speakerId',
        'RecordedSession($sessionId)',
      ),
      recordedAt: _optionalString(
        map,
        'recordedAt',
        'RecordedSession($sessionId)',
      ),
      trials: [for (final item in trialsRaw) RecordedTrial.fromJson(item)],
    );
  }

  /// Parses either a single session JSON object or a JSON array of sessions.
  static List<RecordedSession> listFromJson(Object? raw) {
    if (raw is List) {
      return [for (final item in raw) RecordedSession.fromJson(item)];
    }
    if (raw is Map) {
      return [RecordedSession.fromJson(raw)];
    }
    throw const FormatException(
      'Session file must contain a JSON object or JSON array of sessions.',
    );
  }

  final int schemaVersion;
  final String sessionId;
  final String platform;
  final String? captureMode;
  final String? device;
  final String? locale;
  final String? speakerId;
  final String? recordedAt;
  final List<RecordedTrial> trials;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'sessionId': sessionId,
    'platform': platform,
    if (captureMode != null) 'captureMode': captureMode,
    if (device != null) 'device': device,
    if (locale != null) 'locale': locale,
    if (speakerId != null) 'speakerId': speakerId,
    if (recordedAt != null) 'recordedAt': recordedAt,
    'trials': [for (final t in trials) t.toJson()],
  };
}

/// Gate #3 pass/fail thresholds.
final class EvalThresholds {
  const EvalThresholds({
    this.maxFalseAcceptRate = 0.05,
    this.minTrueAcceptRate = 0.85,
    this.minConfidence = 0.35,
    this.requiredPlatforms = const ['android', 'ios'],
    this.requireFullSuiteCoverage = true,
  });

  final double maxFalseAcceptRate;
  final double minTrueAcceptRate;
  final double minConfidence;
  final List<String> requiredPlatforms;
  final bool requireFullSuiteCoverage;

  Map<String, Object?> toJson() => {
    'maxFalseAcceptRate': maxFalseAcceptRate,
    'minTrueAcceptRate': minTrueAcceptRate,
    'minConfidence': minConfidence,
    'requiredPlatforms': requiredPlatforms,
    'requireFullSuiteCoverage': requireFullSuiteCoverage,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EvalThresholds) return false;
    if (maxFalseAcceptRate != other.maxFalseAcceptRate ||
        minTrueAcceptRate != other.minTrueAcceptRate ||
        minConfidence != other.minConfidence ||
        requireFullSuiteCoverage != other.requireFullSuiteCoverage ||
        requiredPlatforms.length != other.requiredPlatforms.length) {
      return false;
    }
    for (var i = 0; i < requiredPlatforms.length; i++) {
      if (requiredPlatforms[i] != other.requiredPlatforms[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    maxFalseAcceptRate,
    minTrueAcceptRate,
    minConfidence,
    Object.hashAll(requiredPlatforms),
    requireFullSuiteCoverage,
  );

  @override
  String toString() =>
      'EvalThresholds(maxFalseAcceptRate: $maxFalseAcceptRate, '
      'minTrueAcceptRate: $minTrueAcceptRate, '
      'minConfidence: $minConfidence, '
      'requiredPlatforms: $requiredPlatforms, '
      'requireFullSuiteCoverage: $requireFullSuiteCoverage)';
}

/// Evaluation result for a single [RecordedTrial].
final class TrialEvaluation {
  TrialEvaluation({
    required this.sessionId,
    required this.platform,
    required this.promptId,
    required this.category,
    required this.intent,
    required this.targetId,
    required this.topGuess,
    required List<String> normalizedTokens,
    required this.confidence,
    required this.error,
    this.isInfrastructureError = false,
    required this.outcome,
    required this.matchedItemId,
    required this.unrecognizedReason,
    required this.isTrueAccept,
    required this.isFalseAccept,
    required this.isFalseReject,
    required this.isUnintelligibleHandled,
    required this.isUnintelligibleFalseMiss,
  }) : normalizedTokens = List<String>.unmodifiable(normalizedTokens);

  final String sessionId;
  final String platform;
  final String promptId;
  final EvalCategory category;
  final EvalTrialIntent intent;
  final String targetId;
  final String? topGuess;
  final List<String> normalizedTokens;
  final double? confidence;
  final String? error;
  final bool isInfrastructureError;
  final SpeechEvalOutcome outcome;
  final String? matchedItemId;
  final UnrecognizedReason? unrecognizedReason;
  final bool isTrueAccept;
  final bool isFalseAccept;
  final bool isFalseReject;
  final bool isUnintelligibleHandled;
  final bool isUnintelligibleFalseMiss;

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'platform': platform,
    'promptId': promptId,
    'category': category.jsonValue,
    'intent': intent.jsonValue,
    'targetId': targetId,
    'topGuess': topGuess,
    'normalizedTokens': normalizedTokens,
    'confidence': confidence,
    'error': error,
    'isInfrastructureError': isInfrastructureError,
    'outcome': outcome.jsonValue,
    'matchedItemId': matchedItemId,
    'unrecognizedReason': unrecognizedReason?.jsonValue,
    'isTrueAccept': isTrueAccept,
    'isFalseAccept': isFalseAccept,
    'isFalseReject': isFalseReject,
    'isUnintelligibleHandled': isUnintelligibleHandled,
    'isUnintelligibleFalseMiss': isUnintelligibleFalseMiss,
  };
}

/// Aggregated counts and rates over a set of [TrialEvaluation]s.
final class MetricsBucket {
  const MetricsBucket({
    required this.totalTrials,
    required this.targetTrials,
    required this.wrongItemTrials,
    required this.unintelligibleTrials,
    required this.negativeTrials,
    required this.trueAccepts,
    required this.falseAccepts,
    required this.wrongItemFalseAccepts,
    required this.unintelligibleFalseAccepts,
    required this.falseRejects,
    required this.targetWrongItemCount,
    required this.targetUnrecognizedCount,
    required this.unrecognizedTotal,
    required this.unintelligibleHandledCount,
    required this.unintelligibleFalseMissCount,
    this.infrastructureErrorTrials = 0,
  });

  factory MetricsBucket.fromEvaluations(List<TrialEvaluation> evaluations) {
    var totalTrials = 0;
    var targetTrials = 0;
    var wrongItemTrials = 0;
    var unintelligibleTrials = 0;
    var trueAccepts = 0;
    var falseAccepts = 0;
    var wrongItemFalseAccepts = 0;
    var unintelligibleFalseAccepts = 0;
    var falseRejects = 0;
    var targetWrongItemCount = 0;
    var targetUnrecognizedCount = 0;
    var unrecognizedTotal = 0;
    var unintelligibleHandledCount = 0;
    var unintelligibleFalseMissCount = 0;
    var infrastructureErrorTrials = 0;

    for (final e in evaluations) {
      if (e.isInfrastructureError) {
        infrastructureErrorTrials++;
        continue;
      }
      totalTrials++;
      if (e.outcome == SpeechEvalOutcome.unrecognized) {
        unrecognizedTotal++;
      }
      switch (e.intent) {
        case EvalTrialIntent.target:
          targetTrials++;
          if (e.isTrueAccept) trueAccepts++;
          if (e.isFalseReject) falseRejects++;
          if (e.outcome == SpeechEvalOutcome.wrongValidItem) {
            targetWrongItemCount++;
          } else if (e.outcome == SpeechEvalOutcome.unrecognized) {
            targetUnrecognizedCount++;
          }
        case EvalTrialIntent.wrongItem:
          wrongItemTrials++;
          if (e.isFalseAccept) {
            falseAccepts++;
            wrongItemFalseAccepts++;
          }
        case EvalTrialIntent.unintelligible:
          unintelligibleTrials++;
          if (e.isFalseAccept) {
            falseAccepts++;
            unintelligibleFalseAccepts++;
          }
          if (e.isUnintelligibleHandled) unintelligibleHandledCount++;
          if (e.isUnintelligibleFalseMiss) unintelligibleFalseMissCount++;
      }
    }

    return MetricsBucket(
      totalTrials: totalTrials,
      targetTrials: targetTrials,
      wrongItemTrials: wrongItemTrials,
      unintelligibleTrials: unintelligibleTrials,
      negativeTrials: wrongItemTrials + unintelligibleTrials,
      trueAccepts: trueAccepts,
      falseAccepts: falseAccepts,
      wrongItemFalseAccepts: wrongItemFalseAccepts,
      unintelligibleFalseAccepts: unintelligibleFalseAccepts,
      falseRejects: falseRejects,
      targetWrongItemCount: targetWrongItemCount,
      targetUnrecognizedCount: targetUnrecognizedCount,
      unrecognizedTotal: unrecognizedTotal,
      unintelligibleHandledCount: unintelligibleHandledCount,
      unintelligibleFalseMissCount: unintelligibleFalseMissCount,
      infrastructureErrorTrials: infrastructureErrorTrials,
    );
  }

  final int totalTrials;
  final int targetTrials;
  final int wrongItemTrials;
  final int unintelligibleTrials;
  final int negativeTrials;
  final int trueAccepts;
  final int falseAccepts;
  final int wrongItemFalseAccepts;
  final int unintelligibleFalseAccepts;
  final int falseRejects;
  final int targetWrongItemCount;
  final int targetUnrecognizedCount;
  final int unrecognizedTotal;
  final int unintelligibleHandledCount;
  final int unintelligibleFalseMissCount;
  final int infrastructureErrorTrials;

  double? get trueAcceptRate =>
      targetTrials == 0 ? null : trueAccepts / targetTrials;
  double? get falseAcceptRate =>
      negativeTrials == 0 ? null : falseAccepts / negativeTrials;
  double? get wrongItemFalseAcceptRate =>
      wrongItemTrials == 0 ? null : wrongItemFalseAccepts / wrongItemTrials;
  double? get unintelligibleFalseAcceptRate => unintelligibleTrials == 0
      ? null
      : unintelligibleFalseAccepts / unintelligibleTrials;
  double? get falseRejectRate =>
      targetTrials == 0 ? null : falseRejects / targetTrials;
  double? get unrecognizedRate =>
      totalTrials == 0 ? null : unrecognizedTotal / totalTrials;
  double? get targetUnrecognizedRate =>
      targetTrials == 0 ? null : targetUnrecognizedCount / targetTrials;
  double? get unintelligibleHandledRate => unintelligibleTrials == 0
      ? null
      : unintelligibleHandledCount / unintelligibleTrials;

  Map<String, Object?> toJson() => {
    'totalTrials': totalTrials,
    'targetTrials': targetTrials,
    'wrongItemTrials': wrongItemTrials,
    'unintelligibleTrials': unintelligibleTrials,
    'negativeTrials': negativeTrials,
    'trueAccepts': trueAccepts,
    'falseAccepts': falseAccepts,
    'wrongItemFalseAccepts': wrongItemFalseAccepts,
    'unintelligibleFalseAccepts': unintelligibleFalseAccepts,
    'falseRejects': falseRejects,
    'targetWrongItemCount': targetWrongItemCount,
    'targetUnrecognizedCount': targetUnrecognizedCount,
    'unrecognizedTotal': unrecognizedTotal,
    'unintelligibleHandledCount': unintelligibleHandledCount,
    'unintelligibleFalseMissCount': unintelligibleFalseMissCount,
    'infrastructureErrorTrials': infrastructureErrorTrials,
    'trueAcceptRate': trueAcceptRate,
    'falseAcceptRate': falseAcceptRate,
    'wrongItemFalseAcceptRate': wrongItemFalseAcceptRate,
    'unintelligibleFalseAcceptRate': unintelligibleFalseAcceptRate,
    'falseRejectRate': falseRejectRate,
    'unrecognizedRate': unrecognizedRate,
    'targetUnrecognizedRate': targetUnrecognizedRate,
    'unintelligibleHandledRate': unintelligibleHandledRate,
  };
}

/// Gate #3 scorecard for a single platform.
final class PlatformScorecard {
  PlatformScorecard({
    required this.platform,
    required this.sessionCount,
    List<String> captureModes = const [],
    required this.coveredPromptCount,
    required this.expectedPromptCount,
    List<String> missingPromptIds = const [],
    required this.metrics,
    required Map<EvalCategory, MetricsBucket> byCategory,
    required this.verdict,
    required List<String> failureReasons,
  }) : captureModes = List<String>.unmodifiable(captureModes),
       missingPromptIds = List<String>.unmodifiable(missingPromptIds),
       byCategory = Map<EvalCategory, MetricsBucket>.unmodifiable(byCategory),
       failureReasons = List<String>.unmodifiable(failureReasons);

  final String platform;
  final int sessionCount;
  final List<String> captureModes;
  final int coveredPromptCount;
  final int expectedPromptCount;
  final List<String> missingPromptIds;
  final MetricsBucket metrics;
  final Map<EvalCategory, MetricsBucket> byCategory;
  final PlatformVerdict verdict;
  final List<String> failureReasons;

  Map<String, Object?> toJson() => {
    'platform': platform,
    'sessionCount': sessionCount,
    'captureModes': captureModes,
    'coveredPromptCount': coveredPromptCount,
    'expectedPromptCount': expectedPromptCount,
    'missingPromptIds': missingPromptIds,
    'metrics': metrics.toJson(),
    'byCategory': {
      for (final entry in byCategory.entries)
        entry.key.jsonValue: entry.value.toJson(),
    },
    'verdict': verdict.jsonValue,
    'failureReasons': failureReasons,
  };
}

/// Complete Gate #3 evaluation scorecard across all sessions and platforms.
final class EvalScorecard {
  EvalScorecard({
    required this.suiteId,
    required this.thresholds,
    required this.sessionCount,
    required this.overall,
    required Map<EvalCategory, MetricsBucket> byCategory,
    required List<PlatformScorecard> byPlatform,
    required List<TrialEvaluation> evaluations,
    required this.recommendation,
    required this.summaryReason,
    required List<String> advisoryWarnings,
  }) : byCategory = Map<EvalCategory, MetricsBucket>.unmodifiable(byCategory),
       byPlatform = List<PlatformScorecard>.unmodifiable(byPlatform),
       evaluations = List<TrialEvaluation>.unmodifiable(evaluations),
       advisoryWarnings = List<String>.unmodifiable(advisoryWarnings);

  final String suiteId;
  final EvalThresholds thresholds;
  final int sessionCount;
  final MetricsBucket overall;
  final Map<EvalCategory, MetricsBucket> byCategory;
  final List<PlatformScorecard> byPlatform;
  final List<TrialEvaluation> evaluations;
  final GateRecommendation recommendation;
  final String summaryReason;
  final List<String> advisoryWarnings;

  Map<String, Object?> toJson() => {
    'suiteId': suiteId,
    'thresholds': thresholds.toJson(),
    'sessionCount': sessionCount,
    'overall': overall.toJson(),
    'byCategory': {
      for (final entry in byCategory.entries)
        entry.key.jsonValue: entry.value.toJson(),
    },
    'byPlatform': [for (final p in byPlatform) p.toJson()],
    'evaluations': [for (final e in evaluations) e.toJson()],
    'recommendation': recommendation.jsonValue,
    'summaryReason': summaryReason,
    'advisoryWarnings': advisoryWarnings,
  };
}

Map<String, Object?> _requireMap(Object? raw, String context) {
  if (raw is! Map) {
    throw FormatException('$context must be a JSON object.');
  }
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    if (entry.key is! String) {
      throw FormatException('$context keys must be strings.');
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}

String _requireNonEmptyString(
  Map<String, Object?> map,
  String key,
  String context,
) {
  final value = map[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$context.$key must be a non-empty string.');
  }
  return value;
}

String? _optionalString(Map<String, Object?> map, String key, String context) {
  final value = map[key];
  if (value == null) return null;
  if (value is! String) {
    throw FormatException('$context.$key must be a string.');
  }
  return value;
}

int _requireInt(Map<String, Object?> map, String key, String context) {
  final value = map[key];
  if (value is! int) {
    throw FormatException('$context.$key must be an integer.');
  }
  return value;
}

int? _optionalInt(Map<String, Object?> map, String key, String context) {
  final value = map[key];
  if (value == null) return null;
  if (value is! int) {
    throw FormatException('$context.$key must be an integer.');
  }
  return value;
}

num? _optionalNum(Map<String, Object?> map, String key, String context) {
  final value = map[key];
  if (value == null) return null;
  if (value is! num) {
    throw FormatException('$context.$key must be a number.');
  }
  return value;
}

List<String> _requireStringList(
  Map<String, Object?> map,
  String key,
  String context,
) {
  final value = map[key];
  if (value is! List) {
    throw FormatException('$context.$key must be a JSON array of strings.');
  }
  return [
    for (final item in value)
      if (item is String)
        item
      else
        throw FormatException('$context.$key must contain only strings.'),
  ];
}

Map<String, List<String>> _optionalDistractors(
  Map<String, Object?> map,
  String key,
  String context,
) {
  final raw = map[key];
  if (raw == null) return const {};
  final obj = _requireMap(raw, '$context.$key');
  return {
    for (final entry in obj.entries)
      entry.key: _requireStringList(obj, entry.key, '$context.$key'),
  };
}

Map<String, List<String>> _freezeDistractors(
  Map<String, List<String>> source,
) => Map<String, List<String>>.unmodifiable({
  for (final entry in source.entries)
    entry.key: List<String>.unmodifiable(entry.value),
});
