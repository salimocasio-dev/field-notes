import 'matcher.dart';
import 'models.dart';

/// Aggregates top-1 trial evaluations into a Gate #3 [EvalScorecard].
final class SpeechEvalScorer {
  const SpeechEvalScorer();

  EvalScorecard score({
    required EvalSuite suite,
    required List<RecordedSession> sessions,
    EvalThresholds thresholds = const EvalThresholds(),
  }) {
    final matcher = Top1SpeechMatcher(
      suite,
      minConfidenceOverride: thresholds.minConfidence,
    );

    final evaluations = <TrialEvaluation>[];
    final evalsByPlatform = <String, List<TrialEvaluation>>{};
    final sessionCountByPlatform = <String, int>{};
    final captureModesByPlatform = <String, Set<String>>{};

    for (final session in sessions) {
      final platform = session.platform;
      sessionCountByPlatform[platform] =
          (sessionCountByPlatform[platform] ?? 0) + 1;
      final modeSet = captureModesByPlatform.putIfAbsent(platform, () => {});
      final mode = session.captureMode?.trim() ?? '';
      if (mode.isNotEmpty) {
        modeSet.add(mode);
      }
      final platformList = evalsByPlatform.putIfAbsent(platform, () => []);
      for (final trial in session.trials) {
        final evaluation = matcher.evaluateTrial(
          sessionId: session.sessionId,
          platform: platform,
          trial: trial,
        );
        evaluations.add(evaluation);
        platformList.add(evaluation);
      }
    }

    final overall = MetricsBucket.fromEvaluations(evaluations);
    final overallByCategory = _groupByCategory(evaluations);

    final sortedPlatforms = evalsByPlatform.keys.toList()..sort();
    final platformScorecards = <PlatformScorecard>[];
    final platformMap = <String, PlatformScorecard>{};

    for (final platform in sortedPlatforms) {
      final platformEvals = evalsByPlatform[platform]!;
      final metrics = MetricsBucket.fromEvaluations(platformEvals);
      final byCategory = _groupByCategory(platformEvals);
      final captureModes =
          (captureModesByPlatform[platform]?.toList() ?? <String>[])..sort();
      final coveredPromptIds = <String>{
        for (final e in platformEvals)
          if (!e.isInfrastructureError) e.promptId,
      };
      final missingPromptIds = [
        for (final p in suite.prompts)
          if (!coveredPromptIds.contains(p.id)) p.id,
      ];

      final thresholdFailureReasons = <String>[];
      if (metrics.negativeTrials > 0) {
        final faRate = metrics.falseAcceptRate!;
        if (faRate > thresholds.maxFalseAcceptRate) {
          thresholdFailureReasons.add(
            'False accept rate ${_pct(faRate)} '
            '(${metrics.falseAccepts}/${metrics.negativeTrials}) '
            'exceeds ${_pct(thresholds.maxFalseAcceptRate)} limit.',
          );
        }
      }
      if (metrics.targetTrials > 0) {
        final taRate = metrics.trueAcceptRate!;
        if (taRate < thresholds.minTrueAcceptRate) {
          thresholdFailureReasons.add(
            'True accept rate ${_pct(taRate)} '
            '(${metrics.trueAccepts}/${metrics.targetTrials}) '
            'is below ${_pct(thresholds.minTrueAcceptRate)} minimum.',
          );
        }
      }

      final incompleteReasons = <String>[];
      if (metrics.targetTrials == 0) {
        incompleteReasons.add('Missing target trials (0 recorded).');
      }
      if (metrics.negativeTrials == 0) {
        incompleteReasons.add(
          'Missing negative trials (0 wrong_item/unintelligible recorded).',
        );
      }
      if (thresholds.requireFullSuiteCoverage && missingPromptIds.isNotEmpty) {
        final preview = missingPromptIds.take(5).join(', ');
        final suffix = missingPromptIds.length > 5 ? ', ...' : '';
        incompleteReasons.add(
          'Incomplete suite coverage: recorded '
          '${coveredPromptIds.length}/${suite.prompts.length} prompts '
          '(missing: $preview$suffix).',
        );
      }

      final failureReasons = <String>[
        ...thresholdFailureReasons,
        ...incompleteReasons,
      ];
      final PlatformVerdict verdict;
      if (thresholdFailureReasons.isNotEmpty) {
        verdict = PlatformVerdict.fail;
      } else if (incompleteReasons.isNotEmpty) {
        verdict = PlatformVerdict.incomplete;
      } else {
        verdict = PlatformVerdict.pass;
      }

      final scorecard = PlatformScorecard(
        platform: platform,
        sessionCount: sessionCountByPlatform[platform] ?? 0,
        captureModes: captureModes,
        coveredPromptCount: coveredPromptIds.length,
        expectedPromptCount: suite.prompts.length,
        missingPromptIds: missingPromptIds,
        metrics: metrics,
        byCategory: byCategory,
        verdict: verdict,
        failureReasons: failureReasons,
      );
      platformScorecards.add(scorecard);
      platformMap[platform] = scorecard;
    }

    final requiredPlatforms = <String>[];
    for (final raw in thresholds.requiredPlatforms) {
      final normalized = raw.trim().toLowerCase();
      if (normalized.isNotEmpty && !requiredPlatforms.contains(normalized)) {
        requiredPlatforms.add(normalized);
      }
    }

    final GateRecommendation recommendation;
    final String summaryReason;

    if (requiredPlatforms.isEmpty) {
      if (platformScorecards.isEmpty) {
        recommendation = GateRecommendation.incomplete;
        summaryReason = 'No recorded sessions were provided.';
      } else {
        final failing = [
          for (final p in platformScorecards)
            if (p.verdict == PlatformVerdict.fail) p.platform,
        ];
        final incomplete = [
          for (final p in platformScorecards)
            if (p.verdict == PlatformVerdict.incomplete) p.platform,
        ];
        if (failing.isNotEmpty) {
          recommendation = GateRecommendation.noGoSwitchToOnDevice;
          summaryReason =
              'Platform(s) failed Gate #3 thresholds: ${failing.join(', ')}.';
        } else if (incomplete.isNotEmpty) {
          recommendation = GateRecommendation.incomplete;
          summaryReason =
              'Platform(s) have incomplete Gate #3 coverage: ${incomplete.join(', ')}.';
        } else {
          recommendation = GateRecommendation.goPlatformSpeech;
          summaryReason =
              'All present platforms (${sortedPlatforms.join(', ')}) passed Gate #3 thresholds.';
        }
      }
    } else {
      final failingRequired = <String>[];
      final missingRequired = <String>[];
      final incompleteRequired = <String>[];

      for (final req in requiredPlatforms) {
        final card = platformMap[req];
        if (card == null) {
          missingRequired.add(req);
        } else if (card.verdict == PlatformVerdict.fail) {
          failingRequired.add(req);
        } else if (card.verdict == PlatformVerdict.incomplete) {
          incompleteRequired.add(req);
        }
      }

      if (failingRequired.isNotEmpty) {
        recommendation = GateRecommendation.noGoSwitchToOnDevice;
        final details = [
          for (final p in failingRequired)
            '$p (${platformMap[p]!.failureReasons.join(' ')})',
        ].join('; ');
        summaryReason =
            'Required platform(s) failed Gate #3 thresholds: $details';
      } else if (missingRequired.isNotEmpty || incompleteRequired.isNotEmpty) {
        recommendation = GateRecommendation.incomplete;
        final parts = <String>[];
        if (missingRequired.isNotEmpty) {
          parts.add(
            'missing required platform(s): ${missingRequired.join(', ')}',
          );
        }
        if (incompleteRequired.isNotEmpty) {
          parts.add(
            'incomplete required platform(s): ${incompleteRequired.join(', ')}',
          );
        }
        summaryReason = 'Additional device runs needed — ${parts.join('; ')}.';
      } else {
        recommendation = GateRecommendation.goPlatformSpeech;
        summaryReason =
            'All required platforms (${requiredPlatforms.join(', ')}) met '
            'Gate #3 thresholds (≤ ${_pct(thresholds.maxFalseAcceptRate)} false accepts, '
            '≥ ${_pct(thresholds.minTrueAcceptRate)} true accepts).';
      }
    }

    final requiredSet = requiredPlatforms.toSet();
    final advisoryWarnings = <String>[];
    for (final card in platformScorecards) {
      if (card.metrics.infrastructureErrorTrials > 0) {
        final count = card.metrics.infrastructureErrorTrials;
        final noun = count == 1 ? 'trial' : 'trials';
        advisoryWarnings.add(
          'Excluded $count infrastructure-error $noun from scoring on ${card.platform}.',
        );
      }
      if (requiredSet.contains(card.platform)) continue;
      if (card.verdict == PlatformVerdict.fail) {
        advisoryWarnings.add(
          'Advisory (${card.platform}): failed thresholds — ${card.failureReasons.join(' ')}',
        );
      } else if (card.verdict == PlatformVerdict.incomplete) {
        advisoryWarnings.add(
          'Advisory (${card.platform}): incomplete coverage — ${card.failureReasons.join(' ')}',
        );
      }
    }

    return EvalScorecard(
      suiteId: suite.id,
      thresholds: thresholds,
      sessionCount: sessions.length,
      overall: overall,
      byCategory: overallByCategory,
      byPlatform: platformScorecards,
      evaluations: evaluations,
      recommendation: recommendation,
      summaryReason: summaryReason,
      advisoryWarnings: advisoryWarnings,
    );
  }

  static Map<EvalCategory, MetricsBucket> _groupByCategory(
    List<TrialEvaluation> evaluations,
  ) {
    final grouped = <EvalCategory, List<TrialEvaluation>>{};
    for (final e in evaluations) {
      grouped.putIfAbsent(e.category, () => []).add(e);
    }
    return {
      for (final category in EvalCategory.values)
        if (grouped.containsKey(category))
          category: MetricsBucket.fromEvaluations(grouped[category]!),
    };
  }

  static String _pct(double rate) => '${(rate * 100).toStringAsFixed(1)}%';
}
