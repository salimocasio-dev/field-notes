import {
  addAddedWord,
  addedWordKey,
  isAddedWord,
  makeAddedWord,
  supportsAddedWords,
  type CourseCatalog,
  type ProgressStore,
  type SkillRecord,
} from '@coqui/contracts';
import { findRepasoWord, readRepasoWords, type CourseRepasoWord } from './repaso-catalog.ts';
import { WordLookup, type WordInfo } from './word-lookup.ts';

export const KEEP_STATES = ['notKept', 'inRepaso', 'inRepasoToday'] as const;
export type KeepState = (typeof KEEP_STATES)[number];

const SENTENCE_END = /[.!?…][\p{Pe}\p{Pf}"']*$/u;

function sameLocalDate(aMs: number, bMs: number): boolean {
  if (!Number.isFinite(aMs) || !Number.isFinite(bMs)) return false;
  const a = new Date(Math.trunc(aMs));
  const b = new Date(Math.trunc(bMs));
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

function isEarDueLaterToday(ear: SkillRecord, nowMs: number): boolean {
  return (
    ear.etapa > 0 &&
    ear.due !== 0 &&
    Number.isFinite(ear.due) &&
    !(ear.aparcada > nowMs) &&
    ear.due > nowMs &&
    sameLocalDate(ear.due, nowMs)
  );
}

export interface WordKeeperOptions {
  readonly progress: ProgressStore;
  readonly course: CourseCatalog;
  readonly nowMs: () => number;
}

/**
 * Adds a tapped word to Repaso with the one line it was tapped in. It writes
 * the added word and nothing else: no minutes, no points, no streak.
 */
export class WordKeeper {
  private readonly progress: ProgressStore;
  private readonly course: CourseCatalog;
  private readonly nowMs: () => number;

  constructor(options: WordKeeperOptions) {
    this.progress = options.progress;
    this.course = options.course;
    this.nowMs = options.nowMs;
  }

  /** Whether this progress store can hold words the learner adds. */
  get canKeep(): boolean {
    return supportsAddedWords(this.progress);
  }

  /**
   * A word is in Repaso when the learner added it, or when it is a course word
   * already met that Repaso can serve.
   */
  stateOf(word: string): KeepState {
    const repasoWords = readRepasoWords(this.course);
    const courseWord = findRepasoWord(repasoWords, word);
    const added = isAddedWord(this.progress, word);
    const metCourse =
      courseWord !== null &&
      (() => {
        const record = this.progress.word(courseWord.word);
        return record !== null && record.ear.etapa > 0;
      })();

    if (!added && !metCourse) {
      return 'notKept';
    }

    const now = this.nowMs();
    const targetKey = addedWordKey(word);
    for (const dueWord of this.progress.due('ear', now)) {
      if (addedWordKey(dueWord) === targetKey) {
        return 'inRepasoToday';
      }
    }
    for (const record of this.progress.words) {
      if (addedWordKey(record.w) === targetKey && isEarDueLaterToday(record.ear, now)) {
        return 'inRepasoToday';
      }
    }
    return 'inRepaso';
  }

  /**
   * Whether the learner has to type a meaning before the word of `info` can be
   * kept: neither the course word nor the card has one.
   */
  needsMeaning(info: WordInfo): boolean {
    return this.knownMeaning(info, this.courseWord(info.word)) === null;
  }

  /**
   * Adds the word of `info` with `line` and says whether it did.
   * Writes only via `addAddedWord` (zero minutes, points, or streak).
   */
  keep(
    info: WordInfo,
    options: {
      readonly line: string;
      readonly opensSentence: boolean;
      readonly typedMeaning?: string | null | undefined;
    },
  ): boolean {
    if (
      info.word.trim() === '' ||
      !this.canKeep ||
      this.stateOf(info.word) !== 'notKept'
    ) {
      return false;
    }
    const cw = this.courseWord(info.word);
    const meaning = this.knownMeaning(info, cw) ?? WordKeeper.filled(options.typedMeaning);
    if (meaning === null) return false;
    const savedWord =
      cw?.word ??
      (options.opensSentence ? WordKeeper.withoutSentenceCapital(info.word) : info.word);
    addAddedWord(
      this.progress,
      makeAddedWord({
        word: savedWord,
        meaning,
        sentence: options.line,
        source: 'video',
        addedAt: this.nowMs(),
      }),
    );
    return true;
  }

  private courseWord(word: string): CourseRepasoWord | null {
    return findRepasoWord(readRepasoWords(this.course), word);
  }

  private knownMeaning(info: WordInfo, courseWord: CourseRepasoWord | null): string | null {
    return WordKeeper.filled(courseWord?.meaning) ?? WordKeeper.filled(info.meaning);
  }

  private static filled(text: string | null | undefined): string | null {
    const trimmed = text?.trim() ?? '';
    return trimmed === '' ? null : trimmed;
  }

  private static withoutSentenceCapital(word: string): string {
    if (word === '') return word;
    const rest = word.slice(1);
    if (rest !== rest.toLowerCase()) return word;
    return `${word.slice(0, 1).toLowerCase()}${rest}`;
  }

  /** Whether the chunk at `index` of a line's `written` chunks opens a sentence. */
  static opensSentence(written: readonly string[], index: number): boolean {
    if (index === 0) return true;
    const chunk = written[index] ?? '';
    if (chunk.startsWith('¿') || chunk.startsWith('¡')) return true;
    const before = written[index - 1] ?? '';
    return WordLookup.trimEdges(before) === '' || SENTENCE_END.test(before);
  }
}
