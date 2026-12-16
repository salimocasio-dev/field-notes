import { categories, categoryLabels } from './models.ts';
import type { Suite } from './models.ts';
import { percent } from './scorer.ts';
import type { Metrics, Scorecard } from './scorer.ts';

const recommendationLabels = {
  go_platform_speech: 'PASS / GO — Keep platform speech',
  no_go_switch_to_on_device: 'FAIL / NO-GO — Switch to on-device recognizer (~40–50 MB + new third-party package)',
  incomplete: 'INCOMPLETE — Additional device runs needed',
} as const;

function ratio(rate: number | null, count: number, total: number): string {
  return rate === null || total === 0 ? '— (0/0)' : `${percent(rate)} (${String(count)}/${String(total)})`;
}

function escapeCell(value: string): string {
  return value.replaceAll('|', '\\|').replaceAll('\n', ' ');
}

function metricColumns(m: Metrics): string[] {
  return [
    String(m.totalTrials),
    ratio(m.trueAcceptRate, m.trueAccepts, m.targetTrials),
    ratio(m.falseAcceptRate, m.falseAccepts, m.negativeTrials),
    ratio(m.falseRejectRate, m.falseRejects, m.targetTrials),
    ratio(m.unrecognizedRate, m.unrecognizedTotal, m.totalTrials),
  ];
}

function row(columns: readonly string[]): string {
  return `| ${columns.join(' | ')} |`;
}

function categoryTable(buckets: Scorecard['byCategory']): string[] {
  if (Object.keys(buckets).length === 0) return ['_No category data._'];
  return [
    '| Category | Trials | True Accept | False Accept | False Reject | Unrecognized |',
    '| --- | ---: | ---: | ---: | ---: | ---: |',
    ...categories.flatMap((category) => {
      const bucket = buckets[category];
      return bucket === undefined ? [] : [row([categoryLabels[category], ...metricColumns(bucket)])];
    }),
  ];
}

function compare(left: string, right: string): number {
  return left < right ? -1 : left > right ? 1 : 0;
}

export function renderMarkdown(card: Scorecard, suite: Suite): string {
  const { thresholds } = card;
  const count = card.overall.infrastructureErrorTrials;
  const infra = count > 0 ? `, ${String(count)} infrastructure-error ${count === 1 ? 'trial' : 'trials'} excluded` : '';
  const lines = [
    '# Speech Accuracy Scorecard (Go/No-Go Gate #3)', '',
    `- **Suite:** \`${suite.id}\` (\`${suite.locale}\`, script \`${suite.script}\`)`,
    `- **Sessions:** ${String(card.sessionCount)} (${String(card.overall.totalTrials)} total trials${infra})`,
    `- **Verdict:** ${recommendationLabels[card.recommendation]}`,
    `- **Summary:** ${card.summaryReason}`,
    `- **Thresholds:** ≤ ${percent(thresholds.maxFalseAcceptRate)} false accepts, ` +
      `≥ ${percent(thresholds.minTrueAcceptRate)} true accepts, ` +
      `minConfidence=${thresholds.minConfidence.toFixed(2)}, ` +
      `requiredPlatforms=${thresholds.requiredPlatforms.join(', ') || 'none'}, ` +
      `requireFullSuiteCoverage=${String(thresholds.requireFullSuiteCoverage)}`,
    '', '## Per-Platform Breakdown', '',
  ];
  if (card.byPlatform.length === 0) {
    lines.push('_No platform sessions recorded._');
  } else {
    lines.push(
      '| Platform | Sessions | Capture Modes | Coverage | Trials | True Accept | False Accept | False Reject | Unrecognized | Unintel. Handled | Verdict |',
      '| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |',
    );
    for (const p of card.byPlatform) {
      const m = p.metrics;
      lines.push(row([
        p.platform, String(p.sessionCount), escapeCell(p.captureModes.join(', ')) || '—',
        `${String(p.coveredPromptCount)}/${String(p.expectedPromptCount)}`, ...metricColumns(m),
        ratio(m.unintelligibleHandledRate, m.unintelligibleHandledCount, m.unintelligibleTrials),
        p.verdict.toUpperCase(),
      ]));
    }
  }

  lines.push('', '## Per-Category Breakdown (Overall)', '', ...categoryTable(card.byCategory));
  if (card.byPlatform.length > 1) {
    for (const p of card.byPlatform) {
      lines.push('', `### Category Breakdown — \`${p.platform}\``, '', ...categoryTable(p.byCategory));
    }
  }
  if (card.advisoryWarnings.length > 0) {
    lines.push('', '## Advisory Warnings', '', ...card.advisoryWarnings.map((warning) => `- ${warning}`));
  }

  const failures = card.evaluations.filter((f) => f.isFalseAccept || f.isFalseReject || f.isUnintelligibleFalseMiss)
    .sort((a, b) => compare(a.platform, b.platform) || compare(a.sessionId, b.sessionId) || compare(a.promptId, b.promptId));
  lines.push('', '## Misrecognitions & Failures', '');
  if (failures.length === 0) {
    lines.push('_None — zero false accepts, false rejects, or unintelligible false misses._');
  } else {
    lines.push(
      '| Platform | Prompt | Intent | Top-1 Guess | Conf. | Outcome | Matched |',
      '| --- | --- | --- | --- | ---: | --- | --- |',
    );
    for (const f of failures) {
      const guess = f.topGuess === null ? '_empty_' : `\`${escapeCell(f.topGuess)}\``;
      const outcome = f.unrecognizedReason === null ? f.outcome : `${f.outcome} (${f.unrecognizedReason})`;
      const matched = f.matchedItemId === null ? '—' : `\`${f.matchedItemId}\``;
      lines.push(row([
        f.platform, `\`${f.promptId}\``, f.intent, guess, f.confidence?.toFixed(2) ?? '—', outcome, matched,
      ]));
    }
  }
  return `${lines.join('\n')}\n`;
}

export function renderChecklist(suite: Suite): string {
  const lines = [
    '# Gate #3 Live Device Speech Capture Checklist', '',
    `- **Suite:** \`${suite.id}\` (${String(suite.prompts.length)} prompts, locale \`${suite.locale}\`)`,
    `- **Unrecognized fallback reply:** \`${suite.unrecognizedReply}\``,
    '- **Zero paid APIs:** Uses only on-device / built-in browser `SpeechRecognition` (`maxAlternatives = 1`) and `PhoneSpeech` (`speech_to_text`). Never calls ElevenLabs, Azure, or paid transcription APIs.',
    '', '## Capture Workflows', '',
    '1. **Android & iOS Web Browsers (`capture_bench.html`)**',
    '   - Serve `coqui/tool/speech_eval/capture_bench.html` over local loopback or local static file server (Android Chrome and iOS Safari support Web Speech / `webkitSpeechRecognition` locally).',
    `   - Select \`platform\` (\`android\`, \`ios\`, \`chrome\`, or \`safari\`), \`locale\` (\`${suite.locale}\` or \`es-PR\`), and enter device/speaker metadata.`,
    '   - Speak each prompt cleanly once; for `unintelligible` prompts, follow the stage cue (silence, low mumble, ambient chatter, cough/mic tap).',
    '   - Export the Schema v1 JSON session (`Download JSON` or `Copy JSON`).',
    '', '2. **Native Android APK & iOS App (`PhoneSpeech` / `dev_speech`)**',
    '   - Run `coqui/packages/core/coqui_platform/tool/dev_main.dart` or a debug APK on physical Android and iOS devices.',
    '   - `PhoneSpeech` passes `maxAlternatives: 1` (or evaluates only `alternatives.first`) and normalizes confidence via `SpeechResult.normalizeConfidence` (`hasConfidenceRating`).',
    '   - Record each trial result (`alternatives`, `confidence`, `hasConfidenceRating`, `error`, `msToSound`) into a Schema v1 session JSON.',
    '', '3. **Score & Verify Gate #3**',
    '   - Run: `pnpm --dir coqui-next --filter @coqui/content-verification score <android.json> <ios.json>`',
    '   - Gate #3 passes iff both required platforms (`android`, `ios`) achieve `≤ 5.0%` false accepts and `≥ 85.0%` true accepts.',
    '', `## Prompt List (${String(suite.prompts.length)} Prompts)`,
  ];
  for (const category of categories) {
    const prompts = suite.prompts.filter((p) => p.category === category);
    if (prompts.length === 0) continue;
    lines.push('', `### ${categoryLabels[category]} (${String(prompts.length)})`, '');
    for (const p of prompts) {
      const spoken = p.expectedSpoken === null ? p.promptDisplay : `say "${p.expectedSpoken}"`;
      const notes = p.notes === null ? '' : ` — _${p.notes}_`;
      lines.push(`- [ ] \`${p.id}\` (\`${p.intent}\`, target \`${p.targetId}\`): **${p.promptDisplay}** (${spoken})${notes}`);
    }
  }
  return `${lines.join('\n')}\n`;
}
