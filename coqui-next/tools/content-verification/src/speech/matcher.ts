import { normalizeForLanguage, SPANISH } from '@coqui/contracts';
import { trim } from '../json.ts';
import { SpeechInputError } from './models.ts';
import type { Outcome, Session, Suite, Trial, TrialEvaluation, UnrecognizedReason } from './models.ts';

const infrastructureErrors = new Set([
  'not-allowed', 'service-not-allowed', 'network', 'audio-capture', 'language-not-supported', 'aborted',
]);

interface Match {
  readonly outcome: Outcome;
  readonly matchedItemId: string | null;
  readonly unrecognizedReason: UnrecognizedReason | null;
}

function unrecognized(reason: UnrecognizedReason): Match {
  return { outcome: 'unrecognized', matchedItemId: null, unrecognizedReason: reason };
}

function normalizer(suite: Suite): (text: string | null) => string[] {
  const language = { ...SPANISH, script: suite.script };
  const normalize = (text: string | null): string => normalizeForLanguage(language, text).trim();
  const digits = new Map<string, string[]>();
  for (const [digit, words] of suite.digitWords) {
    const key = normalize(digit);
    const value = normalize(words);
    if (key !== '' && value !== '') digits.set(key, value.split(' '));
  }
  return (text) => {
    const normalized = normalize(text);
    return normalized === '' ? [] : normalized.split(' ').flatMap((token) => digits.get(token) ?? token);
  };
}

function contains(tokens: readonly string[], form: readonly string[]): boolean {
  return tokens.some((_, start) => form.every((word, i) => tokens[start + i] === word));
}

type Prompt = Suite['prompts'][number];

function compilePrompt(
  suite: Suite,
  prompt: Prompt,
  tokenize: ReturnType<typeof normalizer>,
): (tokens: readonly string[]) => Match {
  const accepted = prompt.acceptedForms.map(tokenize).filter((form) => form.length > 0);
  const acceptedKeys = new Set(accepted.map((form) => form.join('\0')));
  const distractors = new Map([...suite.sharedDistractors, ...prompt.distractors]);
  distractors.delete(prompt.targetId);
  const forms = [...distractors.keys()].sort().flatMap((id) =>
    (distractors.get(id) ?? []).map(tokenize)
      .filter((form) => form.length > 0 && !acceptedKeys.has(form.join('\0')))
      .map((form) => ({ id, form })),
  );
  return (tokens) => {
    const targetMatched = accepted.some((form) => contains(tokens, form));
    let bestDistractor: typeof forms[number] | undefined;
    for (const entry of forms) {
      if (entry.form.length > (bestDistractor?.form.length ?? 0) && contains(tokens, entry.form)) {
        bestDistractor = entry;
      }
    }
    if (targetMatched && bestDistractor !== undefined) return unrecognized('ambiguous_match');
    if (targetMatched) {
      return { outcome: 'accepted', matchedItemId: prompt.targetId, unrecognizedReason: null };
    }
    if (bestDistractor !== undefined) {
      return { outcome: 'wrong_valid_item', matchedItemId: bestDistractor.id, unrecognizedReason: null };
    }
    return unrecognized('no_match');
  };
}

export function top1Matcher(suite: Suite, minConfidence: number): (session: Session, trial: Trial) => TrialEvaluation {
  if (!Number.isFinite(minConfidence) || minConfidence < 0 || minConfidence > 1) {
    throw new RangeError('minConfidenceOverride must be between 0 and 1.');
  }
  const prompts = new Map(suite.prompts.map((prompt) => [prompt.id, prompt]));
  const compiled = new Map<string, ReturnType<typeof compilePrompt>>();
  let tokenize: ReturnType<typeof normalizer> | undefined;
  return (session, trial) => {
    const prompt = prompts.get(trial.promptId);
    if (prompt === undefined) {
      throw new SpeechInputError(`Unknown promptId "${trial.promptId}" for suite "${suite.id}".`);
    }
    tokenize ??= normalizer(suite);
    let matchTokens = compiled.get(prompt.id);
    if (matchTokens === undefined) {
      matchTokens = compilePrompt(suite, prompt, tokenize);
      compiled.set(prompt.id, matchTokens);
    }

    const topGuess = trial.alternatives[0] ?? null;
    const errorKey = trim(trial.error ?? '').toLowerCase();
    const isInfrastructureError = infrastructureErrors.has(errorKey);
    let normalizedTokens: string[] = [];
    let match: Match;
    if (errorKey !== '') {
      match = unrecognized('asr_error');
    } else if (trial.confidence !== null && trial.confidence < minConfidence) {
      match = unrecognized('low_confidence');
    } else {
      normalizedTokens = tokenize(topGuess);
      match = normalizedTokens.length === 0 ? unrecognized('empty_transcript') : matchTokens(normalizedTokens);
    }

    const accepted = match.outcome === 'accepted';
    const score = !isInfrastructureError;
    return {
      sessionId: session.sessionId,
      platform: session.platform,
      promptId: prompt.id,
      category: prompt.category,
      intent: prompt.intent,
      targetId: prompt.targetId,
      topGuess,
      normalizedTokens,
      confidence: trial.confidence,
      error: trial.error,
      isInfrastructureError,
      ...match,
      isTrueAccept: score && prompt.intent === 'target' && accepted,
      isFalseAccept: score && prompt.intent !== 'target' && accepted,
      isFalseReject: score && prompt.intent === 'target' && !accepted,
      isUnintelligibleHandled: score && prompt.intent === 'unintelligible' && match.outcome === 'unrecognized',
      isUnintelligibleFalseMiss: score && prompt.intent === 'unintelligible' && match.outcome === 'wrong_valid_item',
    };
  };
}
