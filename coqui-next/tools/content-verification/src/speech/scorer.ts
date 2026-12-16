import { trim } from '../json.ts';
import { top1Matcher } from './matcher.ts';
import { categories } from './models.ts';
import type { Category, Session, Suite, Thresholds, TrialEvaluation } from './models.ts';

export function percent(rate: number): string {
  return `${(rate * 100).toFixed(1)}%`;
}

function metrics(evaluations: readonly TrialEvaluation[]) {
  const valid = evaluations.filter((trial) => !trial.isInfrastructureError);
  const target = valid.filter((trial) => trial.intent === 'target');
  const wrongItem = valid.filter((trial) => trial.intent === 'wrong_item');
  const unintelligible = valid.filter((trial) => trial.intent === 'unintelligible');
  const totalTrials = valid.length;
  const targetTrials = target.length;
  const wrongItemTrials = wrongItem.length;
  const unintelligibleTrials = unintelligible.length;
  const negativeTrials = wrongItemTrials + unintelligibleTrials;
  const trueAccepts = target.filter((trial) => trial.isTrueAccept).length;
  const falseRejects = target.filter((trial) => trial.isFalseReject).length;
  const wrongItemFalseAccepts = wrongItem.filter((trial) => trial.isFalseAccept).length;
  const unintelligibleFalseAccepts = unintelligible.filter((trial) => trial.isFalseAccept).length;
  const falseAccepts = wrongItemFalseAccepts + unintelligibleFalseAccepts;
  const targetWrongItemCount = target.filter((trial) => trial.outcome === 'wrong_valid_item').length;
  const targetUnrecognizedCount = target.filter((trial) => trial.outcome === 'unrecognized').length;
  const unrecognizedTotal = valid.filter((trial) => trial.outcome === 'unrecognized').length;
  const unintelligibleHandledCount = unintelligible.filter((trial) => trial.isUnintelligibleHandled).length;
  const unintelligibleFalseMissCount = unintelligible.filter((trial) => trial.isUnintelligibleFalseMiss).length;
  const rate = (count: number, total: number): number | null => total === 0 ? null : count / total;
  return {
    totalTrials, targetTrials, wrongItemTrials, unintelligibleTrials, negativeTrials, trueAccepts,
    falseAccepts, wrongItemFalseAccepts, unintelligibleFalseAccepts, falseRejects, targetWrongItemCount,
    targetUnrecognizedCount, unrecognizedTotal, unintelligibleHandledCount, unintelligibleFalseMissCount,
    infrastructureErrorTrials: evaluations.length - totalTrials,
    trueAcceptRate: rate(trueAccepts, targetTrials),
    falseAcceptRate: rate(falseAccepts, negativeTrials),
    wrongItemFalseAcceptRate: rate(wrongItemFalseAccepts, wrongItemTrials),
    unintelligibleFalseAcceptRate: rate(unintelligibleFalseAccepts, unintelligibleTrials),
    falseRejectRate: rate(falseRejects, targetTrials),
    unrecognizedRate: rate(unrecognizedTotal, totalTrials),
    targetUnrecognizedRate: rate(targetUnrecognizedCount, targetTrials),
    unintelligibleHandledRate: rate(unintelligibleHandledCount, unintelligibleTrials),
  };
}
export type Metrics = ReturnType<typeof metrics>;

function byCategory(evaluations: readonly TrialEvaluation[]): Partial<Record<Category, Metrics>> {
  const buckets: Partial<Record<Category, Metrics>> = {};
  for (const category of categories) {
    const bucket = evaluations.filter((entry) => entry.category === category);
    if (bucket.length > 0) buckets[category] = metrics(bucket);
  }
  return buckets;
}

function platformCard(
  platform: string,
  sessions: readonly Session[],
  evaluations: readonly TrialEvaluation[],
  suite: Suite,
  thresholds: Thresholds,
) {
  const m = metrics(evaluations);
  const covered = new Set(evaluations.filter((e) => !e.isInfrastructureError).map((e) => e.promptId));
  const missingPromptIds = suite.prompts.filter((p) => !covered.has(p.id)).map((p) => p.id);
  const captureModes = [...new Set(sessions.map((s) => trim(s.captureMode ?? '')).filter((mode) => mode !== ''))].sort();
  const failures: string[] = [];
  const incomplete: string[] = [];
  if (m.falseAcceptRate !== null && m.falseAcceptRate > thresholds.maxFalseAcceptRate) {
    failures.push(
      `False accept rate ${percent(m.falseAcceptRate)} (${String(m.falseAccepts)}/${String(m.negativeTrials)}) ` +
      `exceeds ${percent(thresholds.maxFalseAcceptRate)} limit.`,
    );
  }
  if (m.trueAcceptRate !== null && m.trueAcceptRate < thresholds.minTrueAcceptRate) {
    failures.push(
      `True accept rate ${percent(m.trueAcceptRate)} (${String(m.trueAccepts)}/${String(m.targetTrials)}) ` +
      `is below ${percent(thresholds.minTrueAcceptRate)} minimum.`,
    );
  }
  if (m.targetTrials === 0) incomplete.push('Missing target trials (0 recorded).');
  if (m.negativeTrials === 0) incomplete.push('Missing negative trials (0 wrong_item/unintelligible recorded).');
  if (thresholds.requireFullSuiteCoverage && missingPromptIds.length > 0) {
    const preview = missingPromptIds.slice(0, 5).join(', ');
    const suffix = missingPromptIds.length > 5 ? ', ...' : '';
    incomplete.push(
      `Incomplete suite coverage: recorded ${String(covered.size)}/${String(suite.prompts.length)} prompts (missing: ${preview}${suffix}).`,
    );
  }
  const verdict = failures.length > 0 ? 'fail' : incomplete.length > 0 ? 'incomplete' : 'pass';
  return {
    platform, sessionCount: sessions.length, captureModes, coveredPromptCount: covered.size,
    expectedPromptCount: suite.prompts.length, missingPromptIds, metrics: m,
    byCategory: byCategory(evaluations), verdict, failureReasons: [...failures, ...incomplete],
  };
}
type PlatformCard = ReturnType<typeof platformCard>;

type Recommendation = 'go_platform_speech' | 'no_go_switch_to_on_device' | 'incomplete';
interface GateDecision {
  readonly recommendation: Recommendation;
  readonly summaryReason: string;
}

function decide(cards: readonly PlatformCard[], required: readonly string[], thresholds: Thresholds): GateDecision {
  const go = 'go_platform_speech';
  const fail = 'no_go_switch_to_on_device';
  const incomplete = 'incomplete';
  if (required.length === 0) {
    if (cards.length === 0) return { recommendation: incomplete, summaryReason: 'No recorded sessions were provided.' };
    const failed = cards.filter((p) => p.verdict === 'fail').map((p) => p.platform);
    if (failed.length > 0) {
      return { recommendation: fail, summaryReason: `Platform(s) failed Gate #3 thresholds: ${failed.join(', ')}.` };
    }
    const unscored = cards.filter((p) => p.verdict === 'incomplete').map((p) => p.platform);
    if (unscored.length > 0) {
      return { recommendation: incomplete, summaryReason: `Platform(s) have incomplete Gate #3 coverage: ${unscored.join(', ')}.` };
    }
    return {
      recommendation: go,
      summaryReason: `All present platforms (${cards.map((p) => p.platform).join(', ')}) passed Gate #3 thresholds.`,
    };
  }

  const byPlatform = new Map(cards.map((p) => [p.platform, p]));
  const failed: string[] = [];
  const missing: string[] = [];
  const unscored: string[] = [];
  for (const name of required) {
    const card = byPlatform.get(name);
    if (card === undefined) missing.push(name);
    else if (card.verdict === 'fail') failed.push(`${name} (${card.failureReasons.join(' ')})`);
    else if (card.verdict === 'incomplete') unscored.push(name);
  }
  if (failed.length > 0) {
    return { recommendation: fail, summaryReason: `Required platform(s) failed Gate #3 thresholds: ${failed.join('; ')}` };
  }
  const parts = [];
  if (missing.length > 0) parts.push(`missing required platform(s): ${missing.join(', ')}`);
  if (unscored.length > 0) parts.push(`incomplete required platform(s): ${unscored.join(', ')}`);
  if (parts.length > 0) {
    return { recommendation: incomplete, summaryReason: `Additional device runs needed — ${parts.join('; ')}.` };
  }
  return {
    recommendation: go,
    summaryReason: `All required platforms (${required.join(', ')}) met Gate #3 thresholds ` +
      `(≤ ${percent(thresholds.maxFalseAcceptRate)} false accepts, ≥ ${percent(thresholds.minTrueAcceptRate)} true accepts).`,
  };
}

export function score(suite: Suite, sessions: readonly Session[], thresholds: Thresholds) {
  const match = top1Matcher(suite, thresholds.minConfidence);
  const evaluations = sessions.flatMap((session) => session.trials.map((trial) => match(session, trial)));
  const platforms = [...new Set(sessions.map((session) => session.platform))].sort();
  const cards = platforms.map((platform) => platformCard(
    platform,
    sessions.filter((s) => s.platform === platform),
    evaluations.filter((trial) => trial.platform === platform),
    suite, thresholds,
  ));
  const required = [...new Set(thresholds.requiredPlatforms.map((name) => trim(name).toLowerCase()).filter(Boolean))];
  const advisoryWarnings: string[] = [];
  for (const card of cards) {
    const count = card.metrics.infrastructureErrorTrials;
    if (count > 0) {
      const noun = count === 1 ? 'trial' : 'trials';
      advisoryWarnings.push(`Excluded ${String(count)} infrastructure-error ${noun} from scoring on ${card.platform}.`);
    }
    if (required.includes(card.platform) || card.verdict === 'pass') continue;
    const subject = card.verdict === 'fail' ? 'failed thresholds' : 'incomplete coverage';
    advisoryWarnings.push(`Advisory (${card.platform}): ${subject} — ${card.failureReasons.join(' ')}`);
  }
  return {
    suiteId: suite.id, thresholds, sessionCount: sessions.length, overall: metrics(evaluations),
    byCategory: byCategory(evaluations), byPlatform: cards, evaluations, ...decide(cards, required, thresholds),
    advisoryWarnings,
  };
}

export type Scorecard = ReturnType<typeof score>;
