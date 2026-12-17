import type { WordRecord } from '@coqui/contracts';

/** The CEFR levels the registry uses, easiest first. */
export const CEFR_LEVELS = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'] as const;

export type CefrLevel = (typeof CEFR_LEVELS)[number];

/**
 * The words the learner knows: a progress record with a right answer in
 * either skill (`bien > 0`). The transcript panel's word card uses the same
 * rule (`'known'`); a word only heard is learning, not known.
 */
export function knownWordsFrom(
  words: Iterable<WordRecord>,
  normalize: (value: string | null) => string,
): Set<string> {
  const result = new Set<string>();
  for (const record of words) {
    if (record.ear.bien > 0 || record.mouth.bien > 0) {
      const normalized = normalize(record.w).trim();
      if (normalized !== '') result.add(normalized);
    }
  }
  return result;
}

/**
 * Every word with a progress record, known or learning. A word outside this
 * set is new (`'unknown'`), which is what the i+1 mark counts.
 */
export function seenWordsFrom(
  words: Iterable<WordRecord>,
  normalize: (value: string | null) => string,
): Set<string> {
  const result = new Set<string>();
  for (const record of words) {
    const normalized = normalize(record.w).trim();
    if (normalized !== '') result.add(normalized);
  }
  return result;
}

/**
 * The learner's CEFR level, or null when progress records none.
 * Never assumes A1.
 */
export function learnerCefrLevel(
  levelResult: Readonly<Record<string, unknown>> | null,
): string | null {
  if (levelResult === null) return null;
  for (const key of ['cefr', 'level'] as const) {
    const value = levelResult[key];
    if (typeof value === 'string') {
      const upper = value.toUpperCase();
      if ((CEFR_LEVELS as readonly string[]).includes(upper)) {
        return upper;
      }
    }
  }
  return null;
}

/**
 * 0 for the same level, 1 for the next one up or down, and so on. A level
 * this file does not know is far away (`CEFR_LEVELS.length`).
 */
export function levelDistance(a: string, b: string): number {
  const i = (CEFR_LEVELS as readonly string[]).indexOf(a.toUpperCase());
  const j = (CEFR_LEVELS as readonly string[]).indexOf(b.toUpperCase());
  if (i < 0 || j < 0) return CEFR_LEVELS.length;
  return Math.abs(i - j);
}
