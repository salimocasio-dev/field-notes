import {
  courseLanguage,
  normalizeForLanguage,
  type CourseCatalog,
  type Language,
  type ProgressStore,
  type WordRecord,
} from '@coqui/contracts';
import { readRepasoWords } from './repaso-catalog.ts';

export const WORD_STATUSES = ['known', 'learning', 'unknown'] as const;
export type WordStatus = (typeof WORD_STATUSES)[number];

/** One word as the card shows it. */
export interface WordInfo {
  /** The word as written in the transcript, punctuation trimmed. */
  readonly word: string;
  readonly status: WordStatus;
  /** From the course's Repaso data; null when the course has none. */
  readonly meaning: string | null;
}

const EDGES = /^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu;
const SPACES = /\s+/;

export interface WordLookupOptions {
  readonly normalize: (value: string | null) => string;
  readonly records: Iterable<WordRecord>;
  readonly meanings?: ReadonlyMap<string, string> | Readonly<Record<string, string>>;
}

/** Looks words up in progress and in the course. */
export class WordLookup {
  private readonly normalize: (value: string | null) => string;
  private readonly meanings = new Map<string, string>();
  private readonly statuses = new Map<string, WordStatus>();

  constructor(options: WordLookupOptions) {
    this.normalize = options.normalize;
    if (options.meanings !== undefined) {
      const entries: ReadonlyArray<readonly [string, string]> =
        options.meanings instanceof Map
          ? Array.from(options.meanings.entries())
          : Object.entries(options.meanings);
      for (const [rawKey, rawValue] of entries) {
        const key = this.normalize(rawKey).trim();
        const meaning = rawValue.trim();
        if (key !== '' && meaning !== '') {
          this.meanings.set(key, meaning);
        }
      }
    }
    for (const record of options.records) {
      const key = this.normalize(record.w).trim();
      if (key === '') continue;
      const right = record.ear.bien > 0 || record.mouth.bien > 0;
      if (right || !this.statuses.has(key)) {
        this.statuses.set(key, right ? 'known' : 'learning');
      }
    }
  }

  /** Reads progress and, when the course keeps Repaso data, its meanings. */
  static fromServices(
    progress: ProgressStore,
    course: CourseCatalog,
    language?: Language,
  ): WordLookup {
    const lang = language ?? courseLanguage(course);
    const meanings = new Map<string, string>();
    for (const entry of readRepasoWords(course)) {
      if (entry.meaning !== null) {
        meanings.set(entry.word, entry.meaning);
      }
    }
    return new WordLookup({
      normalize: (value) => normalizeForLanguage(lang, value),
      records: progress.words,
      meanings,
    });
  }

  /**
   * `written` without the punctuation at its edges (`"¿Qué"` -> `"Qué"`,
   * `"amigos."` -> `"amigos"`). The card shows this form.
   */
  static trimEdges(written: string): string {
    return written.replace(EDGES, '');
  }

  /**
   * The key a written word is looked up by; empty for pure punctuation.
   */
  keyOf(written: string): string {
    return this.normalize(WordLookup.trimEdges(written)).trim();
  }

  statusOf(written: string): WordStatus {
    return this.statuses.get(this.keyOf(written)) ?? 'unknown';
  }

  infoFor(written: string): WordInfo {
    const key = this.keyOf(written);
    return {
      word: WordLookup.trimEdges(written),
      status: this.statuses.get(key) ?? 'unknown',
      meaning: this.meanings.get(key) ?? null,
    };
  }

  /**
   * The written words of `line` that can be tapped: whitespace chunks with
   * at least one letter, in order. Same split as `TranscriptScorer`.
   */
  wordsOf(line: string): readonly string[] {
    return line
      .split(SPACES)
      .filter((chunk) => chunk !== '' && this.keyOf(chunk) !== '');
  }

  /** A cue is i+1 when exactly one of its words is unknown. */
  isIPlusOne(line: string): boolean {
    let unknownCount = 0;
    for (const word of this.wordsOf(line)) {
      if (this.statusOf(word) === 'unknown') unknownCount += 1;
    }
    return unknownCount === 1;
  }
}
