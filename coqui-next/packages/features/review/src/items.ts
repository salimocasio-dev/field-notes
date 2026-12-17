import type { Rng } from '@coqui/contracts';
import type { SayLine } from './data';

export const REVIEW_CAP = 10;
export const REVIEW_SILENCE_MS = 6_000;
export const REVIEW_RETURN_LIMIT = 5;
export const REVIEW_RETURN_AFTER = 3;
export const REVIEW_PLAY_EVERY = 3;

export interface Clip {
  readonly id: string;
  readonly voice?: string;
}

interface Prompt {
  readonly word: string;
  readonly text: string;
  readonly clip: Clip;
  readonly picture?: string | null;
}

export interface ReviewChoice {
  readonly label: string;
  readonly picture?: string;
  readonly speaker?: Clip;
}

export interface ChoiceItem extends Prompt {
  readonly kind: 'cual' | 'hear' | 'meaning' | 'where';
  readonly choices: readonly ReviewChoice[];
  readonly answer: number;
  readonly writtenOnly?: boolean;
}

export interface BuildItem extends Prompt {
  readonly kind: 'build';
  readonly order: readonly string[];
  readonly pool: readonly string[];
}

export interface MatchItem {
  readonly kind: 'match';
  readonly words: readonly string[];
  readonly clips: readonly Clip[];
  readonly order: readonly number[];
}

export interface SayItem extends Prompt {
  readonly kind: 'say';
  readonly line: SayLine;
  readonly wordAlone: boolean;
}

export type ReviewItem = ChoiceItem | BuildItem | MatchItem | SayItem;
export type ScoredKind = 'cual' | 'hear' | 'meaning';

export interface ReviewTarget {
  readonly word: string;
  readonly recordKey: string;
  readonly added: boolean;
  readonly own: boolean;
  readonly meaning: string | null;
}

export function isChoice(item: ReviewItem): item is ChoiceItem {
  return item.kind === 'cual' || item.kind === 'hear' || item.kind === 'meaning' || item.kind === 'where';
}

export function shuffled<T>(values: readonly T[], rng: Rng): T[] {
  const result = values.map((value) => ({ value }));
  for (let i = result.length - 1; i > 0; i--) {
    const j = Math.floor(rng.next() * (i + 1));
    const last = result[i];
    const other = result[j];
    if (last && other) {
      result[i] = other;
      result[j] = last;
    }
  }
  return result.map(({ value }) => value);
}

export function firstPair<T>(values: readonly T[], fair: (a: T, b: T) => boolean): readonly [T, T] | null {
  for (const [i, a] of values.entries()) {
    for (const b of values.slice(i + 1)) {
      if (fair(a, b)) return [a, b];
    }
  }
  return null;
}

export function choose<T>(values: readonly T[], rng: Rng): T | undefined {
  return values[Math.floor(rng.next() * values.length)];
}

export function withAnswer<T>(wrong: readonly T[], right: T, answer: number): T[] {
  const options = [...wrong];
  options.splice(answer, 0, right);
  return options;
}
