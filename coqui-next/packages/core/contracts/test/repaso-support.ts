// Builders for the Repaso serving tests: sentences, words, pairs and a small learner.
import {
  RepasoData,
  RepasoServing,
  makeSkillRecord,
  repasoTokens,
  wordProgressKey,
  type AddedWord,
  type Language,
  type ProgressStore,
  type RepasoPairLine,
  type RepasoSentence,
  type RepasoWord,
  type ReviewPair,
  type SkillRecord,
  type StoryRecord,
  type WordRecord,
} from '../src/index';
import { plainStore } from './fakes';

export function sentence(
  clip: string,
  story: string,
  text: string,
  options: {
    readonly hear?: boolean;
    readonly build?: boolean;
    readonly forbidden?: readonly string[];
  } = {},
): RepasoSentence {
  return {
    clip,
    story,
    text,
    tokens: repasoTokens(text),
    forbidden: options.forbidden ?? [],
    picture: null,
    forHearing: options.hear ?? true,
    forBuilding: options.build ?? false,
  };
}

export function word(
  w: string,
  options: Partial<Omit<RepasoWord, 'word' | 'place'>> = {},
): RepasoWord {
  return {
    word: w,
    place: 'casa',
    scoring: 'cual',
    solo: null,
    meaning: null,
    apart: [],
    meaningApart: [],
    pairLines: [],
    sentences: [],
    where: [],
    say: [],
    ...options,
  };
}

export function pairLine(clip: string, text: string, story: string | null = null): RepasoPairLine {
  return { clip, text, story };
}

export function pair(w: string): ReviewPair {
  const spec = { scene: null, set: {}, cam: [0, 0] };
  return { word: w, say: 'x', scene: 'casa', yes: spec, no: spec };
}

export function played(): StoryRecord {
  return { n: 1, primera: 1, ultima: null, perdido: null, presunto: null };
}

export interface Seed {
  readonly ear?: Partial<SkillRecord>;
}

export interface LearnerOptions {
  /** Words met, or `[word, seed]` for a met word with a scheduled ear skill. */
  readonly met?: readonly (string | readonly [string, Partial<SkillRecord>])[];
  readonly stories?: Readonly<Record<string, StoryRecord>>;
  readonly raw?: Readonly<Record<string, unknown>>;
  readonly added?: readonly AddedWord[];
  /** What `due` answers for the ear skill; default: every word with a due time at or before `at`. */
  readonly now?: number;
}

/** A progress store that answers only what Repaso asks. */
export function learner(options: LearnerOptions = {}): ProgressStore {
  const records: WordRecord[] = (options.met ?? []).map((entry) => {
    const [w, ear] = typeof entry === 'string' ? [entry, {}] : entry;
    return { w, primera: 1, oida: 0, ear: makeSkillRecord(ear), mouth: makeSkillRecord(), read: null };
  });
  const stories = options.stories ?? {};
  const added = options.added ?? [];
  const base = plainStore({
    raw: options.raw ?? {},
    words: records,
    word: (w) => records.find((record) => record.w === w) ?? null,
    story: (id) => stories[id] ?? null,
    due: (_skill, at) => {
      const now = at ?? options.now ?? 0;
      return records
        .filter(
          (record) =>
            record.ear.etapa > 0 &&
            record.ear.due !== 0 &&
            record.ear.due <= now &&
            !(record.ear.aparcada > now),
        )
        .map((record) => record.w);
    },
  });
  return Object.assign(base, {
    addedWords: added,
    addedWord: (w: string) =>
      added.find((entry) => wordProgressKey(entry.word) === wordProgressKey(w)) ?? null,
    addAddedWord: (entry: AddedWord) => entry,
    editAddedWord: () => null,
    removeAddedWord: () => false,
  });
}

export const UTC_DAY = (epochMs: number): string => new Date(epochMs).toISOString().slice(0, 10);

export function serving(
  data: RepasoData,
  progress: ProgressStore,
  options: {
    readonly pairs?: readonly string[];
    readonly language?: Language;
    readonly localDayOf?: (epochMs: number) => string;
  } = {},
): RepasoServing {
  return new RepasoServing({
    data,
    progress,
    pairs: (options.pairs ?? []).map(pair),
    ...(options.language === undefined ? {} : { language: options.language }),
    localDayOf: options.localDayOf ?? UTC_DAY,
  });
}

export function data(
  sentences: readonly RepasoSentence[],
  words: readonly RepasoWord[],
): RepasoData {
  return new RepasoData(sentences, words);
}
