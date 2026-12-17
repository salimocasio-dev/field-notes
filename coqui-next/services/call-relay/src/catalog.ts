import type { Limits } from './wire.ts';

export interface CallSpec {
  readonly language: string;
  readonly placeId: string;
  readonly callId: string;
  readonly minutes: number;
  readonly job: string;
  readonly opening: string;
  readonly words: readonly string[];
}

export interface CallCatalog {
  find(language: string, placeId: string, callId: string): CallSpec | null;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function nonEmptyString(value: unknown, field: string): string {
  if (typeof value !== 'string' || value.trim() === '') {
    throw new TypeError(`catalog field ${field} must be a non-empty string`);
  }
  return value;
}

function parseSpec(raw: unknown): CallSpec {
  if (!isRecord(raw)) throw new TypeError('catalog call must be an object');
  const minutes = raw['minutes'];
  if (typeof minutes !== 'number' || !Number.isInteger(minutes) || minutes < 1 || minutes > 30) {
    throw new TypeError('catalog minutes must be an integer from 1 to 30');
  }
  const words = raw['words'];
  if (!Array.isArray(words) || words.length < 1 || words.length > 80) {
    throw new TypeError('catalog words must hold 1 to 80 entries');
  }
  return {
    language: nonEmptyString(raw['language'], 'language'),
    placeId: nonEmptyString(raw['placeId'], 'placeId'),
    callId: nonEmptyString(raw['callId'], 'callId'),
    minutes,
    job: nonEmptyString(raw['job'], 'job'),
    opening: nonEmptyString(raw['opening'], 'opening'),
    words: Object.freeze(words.map((w: unknown) => nonEmptyString(w, 'words'))),
  };
}

function keyOf(language: string, placeId: string, callId: string): string {
  return JSON.stringify([language, placeId, callId]);
}

export function parseCallCatalog(json: unknown): CallCatalog {
  if (!isRecord(json) || !Array.isArray(json['calls'])) {
    throw new TypeError('catalog must be an object with a calls array');
  }
  const byKey = new Map<string, CallSpec>();
  for (const raw of json['calls'] as unknown[]) {
    const spec = parseSpec(raw);
    const key = keyOf(spec.language, spec.placeId, spec.callId);
    if (byKey.has(key)) throw new TypeError('catalog has a duplicate call');
    byKey.set(key, Object.freeze(spec));
  }
  return {
    find: (language, placeId, callId) => byKey.get(keyOf(language, placeId, callId)) ?? null,
  };
}

export function maxDurationSeconds(spec: CallSpec, limits: Limits): number {
  return Math.min(limits.maxCallSeconds, (spec.minutes + 2) * 60);
}
