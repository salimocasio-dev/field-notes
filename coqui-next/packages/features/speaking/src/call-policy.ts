import { SPANISH_CALL_AGENT_ID } from '@coqui/contracts';

/** Danny's agent ID (`Coquí – Danny v2`), preserved unchanged from `@coqui/contracts`. */
export const DANNY_AGENT_ID = SPANISH_CALL_AGENT_ID;

/** Default allowlisted origin for Danny's ElevenLabs security origin lock. */
export const DANNY_DEFAULT_ALLOWED_ORIGINS = ['https://salimocasio-dev.github.io'] as const;

/** Rate limits, duration caps, and dynamic variable ceilings from `docs/proyecto/25-call-token-server.md`. */
export const DANNY_RATE_LIMITS = Object.freeze({
  maxCallsPerUserPerUtcDay: 3,
  maxConcurrentPerUser: 1,
  globalDailyBreaker: 12,
  elevenLabsDailyCap: 15,
  elevenLabsConcurrentCap: 2,
  hardCallCapSeconds: 420,
  softCallCapSeconds: 360,
  relayGraceSeconds: 15,
  maxWordsPerList: 80,
  maxWordsUtf8Bytes: 1200,
} as const);

/** Fields callers must never inject or override (`docs/proyecto/25-call-token-server.md`). */
export const FORBIDDEN_CALL_OVERRIDE_KEYS = [
  'agentId',
  'place',
  'job',
  'opening',
  'minutes',
  'prompt',
  'overrides',
  'dynamicVariables',
  'conversation_config_override',
  'custom_llm_extra_body',
] as const;

const RAW_ORIGIN_PATTERN = /^https?:\/\/[^/?#@\s]+$/i;

function canonicalOrigin(raw: string): string | null {
  if (raw === '' || raw.includes('*') || !RAW_ORIGIN_PATTERN.test(raw)) {
    return null;
  }
  try {
    const parsed = new URL(raw);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null;
    if (parsed.username !== '' || parsed.password !== '') return null;
    if (parsed.pathname !== '/' || parsed.search !== '' || parsed.hash !== '') return null;
    if (parsed.origin === 'null' || parsed.host === '') return null;
    return `${parsed.protocol}//${parsed.host}`;
  } catch {
    return null;
  }
}

/**
 * Checks whether `origin` matches one of `allowedOrigins` exactly after URL scheme/host/default-port
 * normalization. Rejects wildcards, credentials, paths, query strings, fragments, and opaque origins.
 */
export function isOriginAllowedForCall(
  origin: string,
  allowedOrigins: readonly string[] = DANNY_DEFAULT_ALLOWED_ORIGINS,
): boolean {
  const candidate = canonicalOrigin(origin);
  if (candidate === null) return false;
  return allowedOrigins.some((entry) => canonicalOrigin(entry) === candidate);
}

/** Hard call duration ceiling in seconds: `min(420, (max(1, trunc(minutes)) + 2) * 60)`. */
export function maxCallDurationSeconds(minutes: number): number {
  const duration = Math.max(1, Math.trunc(minutes));
  return Math.min(DANNY_RATE_LIMITS.hardCallCapSeconds, (duration + 2) * 60);
}

/** Soft call goodbye ceiling in seconds: `min(360, (max(1, trunc(minutes)) + 1) * 60)`. */
export function softCallDurationSeconds(minutes: number): number {
  const duration = Math.max(1, Math.trunc(minutes));
  return Math.min(DANNY_RATE_LIMITS.softCallCapSeconds, (duration + 1) * 60);
}

const utf8Encoder = new TextEncoder();

/**
 * Deduplicates `words` in order and keeps only the prefix that fits within `maxWords` entries
 * and `maxUtf8Bytes` UTF-8 bytes when joined with `", "`.
 */
export function clampWordList(
  words: Iterable<string>,
  maxWords: number = DANNY_RATE_LIMITS.maxWordsPerList,
  maxUtf8Bytes: number = DANNY_RATE_LIMITS.maxWordsUtf8Bytes,
): readonly string[] {
  if (maxWords <= 0 || maxUtf8Bytes <= 0) return [];
  const out: string[] = [];
  const seen = new Set<string>();
  let totalBytes = 0;

  for (const raw of words) {
    const word = raw.trim();
    if (word === '' || seen.has(word)) continue;
    if (out.length >= maxWords) break;
    const addition = out.length === 0 ? word : `, ${word}`;
    const bytes = utf8Encoder.encode(addition).length;
    if (totalBytes + bytes > maxUtf8Bytes) break;
    seen.add(word);
    out.push(word);
    totalBytes += bytes;
  }

  return out;
}
