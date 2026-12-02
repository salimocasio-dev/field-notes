import 'dart:convert';

import 'models.dart';

/// Renders [scorecard] as a Markdown Go/No-Go Gate #3 report.
String renderMarkdownScorecard(
  EvalScorecard scorecard, {
  required EvalSuite suite,
}) {
  final infraCount = scorecard.overall.infrastructureErrorTrials;
  final infraSummary = infraCount > 0
      ? ', $infraCount infrastructure-error ${infraCount == 1 ? 'trial' : 'trials'} excluded'
      : '';

  final out = StringBuffer()
    ..writeln('# Speech Accuracy Scorecard (Go/No-Go Gate #3)')
    ..writeln()
    ..writeln(
      '- **Suite:** `${suite.id}` (`${suite.locale}`, script `${suite.script}`)',
    )
    ..writeln(
      '- **Sessions:** ${scorecard.sessionCount} (${scorecard.overall.totalTrials} total trials$infraSummary)',
    )
    ..writeln(
      '- **Verdict:** ${_recommendationLabel(scorecard.recommendation)}',
    )
    ..writeln('- **Summary:** ${scorecard.summaryReason}')
    ..writeln(
      '- **Thresholds:** '
      '≤ ${_pct(scorecard.thresholds.maxFalseAcceptRate)} false accepts, '
      '≥ ${_pct(scorecard.thresholds.minTrueAcceptRate)} true accepts, '
      'minConfidence=${scorecard.thresholds.minConfidence.toStringAsFixed(2)}, '
      'requiredPlatforms=${scorecard.thresholds.requiredPlatforms.isEmpty ? 'none' : scorecard.thresholds.requiredPlatforms.join(', ')}, '
      'requireFullSuiteCoverage=${scorecard.thresholds.requireFullSuiteCoverage}',
    )
    ..writeln()
    ..writeln('## Per-Platform Breakdown')
    ..writeln();

  if (scorecard.byPlatform.isEmpty) {
    out.writeln('_No platform sessions recorded._');
  } else {
    out
      ..writeln(
        '| Platform | Sessions | Capture Modes | Coverage | Trials | True Accept | False Accept | False Reject | Unrecognized | Unintel. Handled | Verdict |',
      )
      ..writeln(
        '| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |',
      );
    for (final p in scorecard.byPlatform) {
      final m = p.metrics;
      final captureModes = p.captureModes.isEmpty
          ? '—'
          : _escapeCell(p.captureModes.join(', '));
      out.writeln(
        '| ${p.platform} '
        '| ${p.sessionCount} '
        '| $captureModes '
        '| ${p.coveredPromptCount}/${p.expectedPromptCount} '
        '| ${m.totalTrials} '
        '| ${_ratio(m.trueAcceptRate, m.trueAccepts, m.targetTrials)} '
        '| ${_ratio(m.falseAcceptRate, m.falseAccepts, m.negativeTrials)} '
        '| ${_ratio(m.falseRejectRate, m.falseRejects, m.targetTrials)} '
        '| ${_ratio(m.unrecognizedRate, m.unrecognizedTotal, m.totalTrials)} '
        '| ${_ratio(m.unintelligibleHandledRate, m.unintelligibleHandledCount, m.unintelligibleTrials)} '
        '| ${p.verdict.jsonValue.toUpperCase()} |',
      );
    }
  }

  out
    ..writeln()
    ..writeln('## Per-Category Breakdown (Overall)')
    ..writeln();
  _writeCategoryTable(out, scorecard.byCategory);

  if (scorecard.byPlatform.length > 1) {
    for (final p in scorecard.byPlatform) {
      out
        ..writeln()
        ..writeln('### Category Breakdown — `${p.platform}`')
        ..writeln();
      _writeCategoryTable(out, p.byCategory);
    }
  }

  if (scorecard.advisoryWarnings.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Advisory Warnings')
      ..writeln();
    for (final warning in scorecard.advisoryWarnings) {
      out.writeln('- $warning');
    }
  }

  final failures =
      [
        for (final e in scorecard.evaluations)
          if (e.isFalseAccept || e.isFalseReject || e.isUnintelligibleFalseMiss)
            e,
      ]..sort((a, b) {
        final p = a.platform.compareTo(b.platform);
        if (p != 0) return p;
        final s = a.sessionId.compareTo(b.sessionId);
        if (s != 0) return s;
        return a.promptId.compareTo(b.promptId);
      });

  out
    ..writeln()
    ..writeln('## Misrecognitions & Failures')
    ..writeln();

  if (failures.isEmpty) {
    out.writeln(
      '_None — zero false accepts, false rejects, or unintelligible false misses._',
    );
  } else {
    out
      ..writeln(
        '| Platform | Prompt | Intent | Top-1 Guess | Conf. | Outcome | Matched |',
      )
      ..writeln('| --- | --- | --- | --- | ---: | --- | --- |');
    for (final f in failures) {
      final guess = f.topGuess == null
          ? '_empty_'
          : '`${_escapeCell(f.topGuess!)}`';
      final conf = f.confidence == null
          ? '—'
          : f.confidence!.toStringAsFixed(2);
      final outcomeText = f.unrecognizedReason == null
          ? f.outcome.jsonValue
          : '${f.outcome.jsonValue} (${f.unrecognizedReason!.jsonValue})';
      final matched = f.matchedItemId == null ? '—' : '`${f.matchedItemId}`';
      out.writeln(
        '| ${f.platform} '
        '| `${f.promptId}` '
        '| ${f.intent.jsonValue} '
        '| $guess '
        '| $conf '
        '| $outcomeText '
        '| $matched |',
      );
    }
  }

  return out.toString();
}

/// Renders [scorecard] as pretty-printed 2-space deterministic JSON.
String renderJsonScorecard(EvalScorecard scorecard) {
  return const JsonEncoder.withIndent('  ').convert(scorecard.toJson());
}

/// Renders a live device capture checklist for [suite].
String renderDeviceChecklist(EvalSuite suite) {
  final out = StringBuffer()
    ..writeln('# Gate #3 Live Device Speech Capture Checklist')
    ..writeln()
    ..writeln(
      '- **Suite:** `${suite.id}` (${suite.prompts.length} prompts, locale `${suite.locale}`)',
    )
    ..writeln('- **Unrecognized fallback reply:** `${suite.unrecognizedReply}`')
    ..writeln(
      '- **Zero paid APIs:** Uses only on-device / built-in browser `SpeechRecognition` (`maxAlternatives = 1`) and `PhoneSpeech` (`speech_to_text`). Never calls ElevenLabs, Azure, or paid transcription APIs.',
    )
    ..writeln()
    ..writeln('## Capture Workflows')
    ..writeln()
    ..writeln('1. **Android & iOS Web Browsers (`capture_bench.html`)**')
    ..writeln(
      '   - Serve `coqui/tool/speech_eval/capture_bench.html` over local loopback or local static file server (Android Chrome and iOS Safari support Web Speech / `webkitSpeechRecognition` locally).',
    )
    ..writeln(
      '   - Select `platform` (`android`, `ios`, `chrome`, or `safari`), `locale` (`${suite.locale}` or `es-PR`), and enter device/speaker metadata.',
    )
    ..writeln(
      '   - Speak each prompt cleanly once; for `unintelligible` prompts, follow the stage cue (silence, low mumble, ambient chatter, cough/mic tap).',
    )
    ..writeln(
      '   - Export the Schema v1 JSON session (`Download JSON` or `Copy JSON`).',
    )
    ..writeln()
    ..writeln(
      '2. **Native Android APK & iOS App (`PhoneSpeech` / `dev_speech`)**',
    )
    ..writeln(
      '   - Run `coqui/packages/core/coqui_platform/tool/dev_main.dart` or a debug APK on physical Android and iOS devices.',
    )
    ..writeln(
      '   - `PhoneSpeech` passes `maxAlternatives: 1` (or evaluates only `alternatives.first`) and normalizes confidence via `SpeechResult.normalizeConfidence` (`hasConfidenceRating`).',
    )
    ..writeln(
      '   - Record each trial result (`alternatives`, `confidence`, `hasConfidenceRating`, `error`, `msToSound`) into a Schema v1 session JSON.',
    )
    ..writeln()
    ..writeln('3. **Score & Verify Gate #3**')
    ..writeln(
      '   - Run: `dart run tool/speech_eval/score.dart <android.json> <ios.json>`',
    )
    ..writeln(
      '   - Gate #3 passes iff both required platforms (`android`, `ios`) achieve `≤ 5.0%` false accepts and `≥ 85.0%` true accepts.',
    )
    ..writeln()
    ..writeln('## Prompt List (${suite.prompts.length} Prompts)');

  final byCategory = <EvalCategory, List<EvalPrompt>>{};
  for (final prompt in suite.prompts) {
    byCategory.putIfAbsent(prompt.category, () => []).add(prompt);
  }

  for (final category in EvalCategory.values) {
    final prompts = byCategory[category];
    if (prompts == null || prompts.isEmpty) continue;
    out
      ..writeln()
      ..writeln('### ${category.label} (${prompts.length})')
      ..writeln();
    for (final p in prompts) {
      final spoken = p.expectedSpoken == null
          ? p.promptDisplay
          : 'say "${p.expectedSpoken}"';
      final noteSuffix = p.notes == null ? '' : ' — _${p.notes}_';
      out.writeln(
        '- [ ] `${p.id}` (`${p.intent.jsonValue}`, target `${p.targetId}`): '
        '**${p.promptDisplay}** ($spoken)$noteSuffix',
      );
    }
  }

  return out.toString();
}

void _writeCategoryTable(
  StringBuffer out,
  Map<EvalCategory, MetricsBucket> byCategory,
) {
  if (byCategory.isEmpty) {
    out.writeln('_No category data._');
    return;
  }
  out
    ..writeln(
      '| Category | Trials | True Accept | False Accept | False Reject | Unrecognized |',
    )
    ..writeln('| --- | ---: | ---: | ---: | ---: | ---: |');
  for (final category in EvalCategory.values) {
    final m = byCategory[category];
    if (m == null) continue;
    out.writeln(
      '| ${category.label} '
      '| ${m.totalTrials} '
      '| ${_ratio(m.trueAcceptRate, m.trueAccepts, m.targetTrials)} '
      '| ${_ratio(m.falseAcceptRate, m.falseAccepts, m.negativeTrials)} '
      '| ${_ratio(m.falseRejectRate, m.falseRejects, m.targetTrials)} '
      '| ${_ratio(m.unrecognizedRate, m.unrecognizedTotal, m.totalTrials)} |',
    );
  }
}

String _recommendationLabel(GateRecommendation rec) => switch (rec) {
  GateRecommendation.goPlatformSpeech => 'PASS / GO — Keep platform speech',
  GateRecommendation.noGoSwitchToOnDevice => 'FAIL / NO-GO — Switch to on-device recognizer (~40–50 MB + new third-party package)',
  GateRecommendation.incomplete => 'INCOMPLETE — Additional device runs needed',
};

String _pct(double rate) => '${(rate * 100).toStringAsFixed(1)}%';

String _ratio(double? rate, int num, int den) {
  if (rate == null || den == 0) return '— (0/0)';
  return '${_pct(rate)} ($num/$den)';
}

String _escapeCell(String value) =>
    value.replaceAll('|', r'\|').replaceAll('\n', ' ');
