import { normalizeConfidence } from '@coqui/contracts';
import { displayValue, isObject, trim, wasDouble } from '../json.ts';
import type { JsonObject } from '../json.ts';

export const categoryLabels = {
  minimal_pair: 'Minimal Pairs',
  spoken_number: 'Spoken Numbers',
  pr_vocab: 'PR Vocabulary',
  unintelligible: 'Unintelligible / Noise',
} as const;
export type Category = keyof typeof categoryLabels;
export const categories: readonly Category[] = [
  'minimal_pair', 'spoken_number', 'pr_vocab', 'unintelligible',
];

const intents = ['target', 'wrong_item', 'unintelligible'] as const;
type Intent = typeof intents[number];

export class SpeechInputError extends Error {}

function object(value: unknown, context: string): JsonObject {
  if (!isObject(value)) throw new SpeechInputError(`${context} must be a JSON object.`);
  return value;
}

function nonEmpty(value: unknown, context: string): string {
  if (typeof value !== 'string' || trim(value) === '') {
    throw new SpeechInputError(`${context} must be a non-empty string.`);
  }
  return value;
}

function optionalString(value: unknown, context: string): string | null {
  if (value == null) return null;
  if (typeof value !== 'string') throw new SpeechInputError(`${context} must be a string.`);
  return value;
}

function optionalNumber(value: unknown, context: string): number | null {
  if (value == null) return null;
  if (typeof value !== 'number') throw new SpeechInputError(`${context} must be a number.`);
  return value;
}

function integer(raw: JsonObject, key: string, context: string): number {
  const value = raw[key];
  if (typeof value !== 'number' || !Number.isInteger(value) || wasDouble(raw, key)) {
    throw new SpeechInputError(`${context} must be an integer.`);
  }
  return value;
}

function version(raw: JsonObject, context: string): number {
  const parsed = integer(raw, 'schemaVersion', `${context}.schemaVersion`);
  if (parsed !== 1) {
    throw new SpeechInputError(`${context}.schemaVersion must be 1 (got ${String(parsed)}).`);
  }
  return parsed;
}

function stringList(value: unknown, context: string): string[] {
  if (!Array.isArray(value)) {
    throw new SpeechInputError(`${context} must be a JSON array of strings.`);
  }
  return value.map((entry: unknown) => {
    if (typeof entry !== 'string') throw new SpeechInputError(`${context} must contain only strings.`);
    return entry;
  });
}

function distractors(value: unknown, context: string): ReadonlyMap<string, string[]> {
  const entries = value == null ? [] : Object.entries(object(value, context));
  return new Map(entries.map(([key, entry]) => [key, stringList(entry, `${context}.${key}`)]));
}

interface Prompt {
  readonly id: string;
  readonly category: Category;
  readonly intent: Intent;
  readonly targetId: string;
  readonly promptDisplay: string;
  readonly expectedSpoken: string | null;
  readonly acceptedForms: readonly string[];
  readonly distractors: ReadonlyMap<string, string[]>;
  readonly notes: string | null;
}

function parsePrompt(value: unknown): Prompt {
  const raw = object(value, 'EvalPrompt');
  const id = nonEmpty(raw['id'], 'EvalPrompt.id');
  const label = `EvalPrompt(${id})`;
  const category = categories.find((entry) => entry === raw['category']);
  if (category === undefined) {
    throw new SpeechInputError(`Unknown EvalCategory: ${displayValue(raw['category'])}`);
  }
  const intent = intents.find((entry) => entry === raw['intent']);
  if (intent === undefined) {
    throw new SpeechInputError(`Unknown EvalTrialIntent: ${displayValue(raw['intent'])}`);
  }
  const targetId = nonEmpty(raw['targetId'], `${label}.targetId`);
  const promptDisplay = nonEmpty(raw['promptDisplay'], `${label}.promptDisplay`);
  const expectedSpoken = optionalString(raw['expectedSpoken'], `${label}.expectedSpoken`);
  const acceptedForms = stringList(raw['acceptedForms'], `${label}.acceptedForms`);
  if (intent !== 'unintelligible' && acceptedForms.length === 0) {
    const enumName = intent === 'wrong_item' ? 'wrongItem' : intent;
    throw new SpeechInputError(`${label}.acceptedForms must be non-empty for EvalTrialIntent.${enumName}.`);
  }
  return {
    id, category, intent, targetId, promptDisplay, expectedSpoken, acceptedForms,
    distractors: distractors(raw['distractors'], `${label}.distractors`),
    notes: optionalString(raw['notes'], `${label}.notes`),
  };
}

export interface Suite {
  readonly schemaVersion: number;
  readonly id: string;
  readonly languageCode: string;
  readonly script: string;
  readonly locale: string;
  readonly unrecognizedReply: string;
  readonly defaultMinConfidence: number;
  readonly digitWords: ReadonlyMap<string, string>;
  readonly sharedDistractors: ReadonlyMap<string, string[]>;
  readonly prompts: readonly Prompt[];
}

export function parseSuite(value: unknown): Suite {
  const raw = object(value, 'EvalSuite');
  const schemaVersion = version(raw, 'EvalSuite');
  const id = nonEmpty(raw['id'], 'EvalSuite.id');
  const languageCode = nonEmpty(raw['languageCode'], 'EvalSuite.languageCode');
  const script = optionalString(raw['script'], 'EvalSuite.script') ?? 'Latn';
  if (trim(script) === '') throw new SpeechInputError('EvalSuite.script must be non-empty.');
  const locale = nonEmpty(raw['locale'], 'EvalSuite.locale');
  const digitWords = new Map<string, string>();
  if (raw['digitWords'] != null) {
    for (const [key, entry] of Object.entries(object(raw['digitWords'], 'EvalSuite.digitWords'))) {
      if (typeof entry !== 'string') {
        throw new SpeechInputError('EvalSuite.digitWords entries must be String -> String.');
      }
      digitWords.set(key, entry);
    }
  }
  const defaultMinConfidence = optionalNumber(raw['defaultMinConfidence'], 'EvalSuite.defaultMinConfidence') ?? 0.35;
  if (!Number.isFinite(defaultMinConfidence) || defaultMinConfidence < 0 || defaultMinConfidence > 1) {
    throw new SpeechInputError(
      `EvalSuite.defaultMinConfidence must be in [0.0, 1.0] (got ${String(defaultMinConfidence)}).`,
    );
  }
  if (!Array.isArray(raw['prompts'])) throw new SpeechInputError('EvalSuite.prompts must be a JSON array.');
  const prompts = raw['prompts'].map(parsePrompt);
  if (prompts.length === 0) throw new SpeechInputError('EvalSuite.prompts must not be empty.');
  const seen = new Set<string>();
  for (const { id: promptId } of prompts) {
    if (seen.has(promptId)) throw new SpeechInputError(`Duplicate EvalPrompt id "${promptId}".`);
    seen.add(promptId);
  }
  return {
    schemaVersion, id, languageCode, script, locale, defaultMinConfidence, digitWords, prompts,
    unrecognizedReply: optionalString(raw['unrecognizedReply'], 'EvalSuite.unrecognizedReply') ?? 'unrecognized',
    sharedDistractors: distractors(raw['sharedDistractors'], 'EvalSuite.sharedDistractors'),
  };
}

export interface Trial {
  readonly promptId: string;
  readonly alternatives: readonly string[];
  readonly confidence: number | null;
  readonly rawConfidence: number | null;
  readonly hasConfidenceRating: boolean;
  readonly error: string | null;
  readonly msToSound: number | null;
  readonly audioClip: string | null;
  readonly notes: string | null;
}

function parseTrial(value: unknown): Trial {
  const raw = object(value, 'RecordedTrial');
  const promptId = nonEmpty(raw['promptId'], 'RecordedTrial.promptId');
  const label = `RecordedTrial(${promptId})`;
  let alternatives: string[];
  if (raw['alternatives'] != null) {
    alternatives = stringList(raw['alternatives'], `${label}.alternatives`);
  } else {
    const topGuess = optionalString(raw['topGuess'], `${label}.topGuess`);
    alternatives = topGuess === null || topGuess === '' ? [] : [topGuess];
  }
  const hasConfidenceRating = raw['hasConfidenceRating'] ?? true;
  if (typeof hasConfidenceRating !== 'boolean') {
    throw new SpeechInputError(`${label}.hasConfidenceRating must be a bool.`);
  }
  const rawConfidence = optionalNumber(raw['rawConfidence'], `${label}.rawConfidence`);
  const confidence = optionalNumber(raw['confidence'], `${label}.confidence`);
  return {
    promptId, alternatives, hasConfidenceRating,
    confidence: normalizeConfidence(confidence ?? rawConfidence, hasConfidenceRating),
    rawConfidence: rawConfidence ?? confidence,
    error: optionalString(raw['error'], `${label}.error`),
    msToSound: raw['msToSound'] == null ? null : integer(raw, 'msToSound', `${label}.msToSound`),
    audioClip: optionalString(raw['audioClip'], `${label}.audioClip`),
    notes: optionalString(raw['notes'], `${label}.notes`),
  };
}

export interface Session {
  readonly schemaVersion: number;
  readonly sessionId: string;
  readonly platform: string;
  readonly captureMode: string | null;
  readonly device: string | null;
  readonly locale: string | null;
  readonly speakerId: string | null;
  readonly recordedAt: string | null;
  readonly trials: readonly Trial[];
}

function parseSession(value: unknown): Session {
  const raw = object(value, 'RecordedSession');
  const schemaVersion = version(raw, 'RecordedSession');
  const sessionId = nonEmpty(raw['sessionId'], 'RecordedSession.sessionId');
  const label = `RecordedSession(${sessionId})`;
  if (!Array.isArray(raw['trials'])) throw new SpeechInputError(`${label}.trials must be a JSON array.`);
  return {
    schemaVersion, sessionId,
    platform: trim(nonEmpty(raw['platform'], `${label}.platform`)).toLowerCase(),
    captureMode: optionalString(raw['captureMode'], `${label}.captureMode`),
    device: optionalString(raw['device'], `${label}.device`),
    locale: optionalString(raw['locale'], `${label}.locale`),
    speakerId: optionalString(raw['speakerId'], `${label}.speakerId`),
    recordedAt: optionalString(raw['recordedAt'], `${label}.recordedAt`),
    trials: raw['trials'].map(parseTrial),
  };
}

export function parseSessions(value: unknown): Session[] {
  if (Array.isArray(value)) return value.map(parseSession);
  if (isObject(value)) return [parseSession(value)];
  throw new SpeechInputError('Session file must contain a JSON object or JSON array of sessions.');
}

export interface Thresholds {
  readonly maxFalseAcceptRate: number;
  readonly minTrueAcceptRate: number;
  readonly minConfidence: number;
  readonly requiredPlatforms: readonly string[];
  readonly requireFullSuiteCoverage: boolean;
}

export type Outcome = 'accepted' | 'wrong_valid_item' | 'unrecognized';
export type UnrecognizedReason = 'asr_error' | 'empty_transcript' | 'low_confidence' | 'no_match' | 'ambiguous_match';

export interface TrialEvaluation {
  readonly sessionId: string;
  readonly platform: string;
  readonly promptId: string;
  readonly category: Category;
  readonly intent: Intent;
  readonly targetId: string;
  readonly topGuess: string | null;
  readonly normalizedTokens: readonly string[];
  readonly confidence: number | null;
  readonly error: string | null;
  readonly isInfrastructureError: boolean;
  readonly outcome: Outcome;
  readonly matchedItemId: string | null;
  readonly unrecognizedReason: UnrecognizedReason | null;
  readonly isTrueAccept: boolean;
  readonly isFalseAccept: boolean;
  readonly isFalseReject: boolean;
  readonly isUnintelligibleHandled: boolean;
  readonly isUnintelligibleFalseMiss: boolean;
}
