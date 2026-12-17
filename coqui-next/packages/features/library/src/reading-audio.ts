import {
  type CourseCatalog,
  type Language,
  type ProgressStore,
  courseLanguage,
  languageTokens,
  normalizeForLanguage,
} from "@coqui/contracts";
import { type RepasoWord, supportsRepasoCatalog } from "./contracts.ts";
import type { ReaderDocument } from "./reader-model.ts";
import type { ReaderPage } from "./reader-pagination.ts";
import { type ReaderSentence, readingExactKey } from "./reading.ts";

export interface ReadingAudioWordMatch {
  readonly clip: string;
  readonly word: string;
}

export class ReadingAudio {
  private readonly language: Language;
  private readonly words = new Map<string, ReadingAudioWordMatch>();
  private readonly exactWords = new Map<string, ReadingAudioWordMatch>();
  private readonly lines = new Map<string, string>();
  private readonly exactLines = new Map<string, string>();

  constructor(course: CourseCatalog) {
    this.language = courseLanguage(course);
    const review = supportsRepasoCatalog(course) ? course.repaso : null;
    const useNormalized = this.language.script !== "Latn";

    const indexWord = (word: string, clipId: string): void => {
      const rawKey = readingExactKey(word, this.language);
      if (rawKey.length > 0 && !this.exactWords.has(rawKey)) {
        this.exactWords.set(rawKey, { clip: clipId, word });
      }
      if (useNormalized) {
        const normKey = this.norm(word);
        if (normKey.length > 0 && !this.words.has(normKey)) {
          this.words.set(normKey, { clip: clipId, word });
        }
      }
    };

    const matchesWord = (word: string, clipText: string): boolean => {
      const rawWord = readingExactKey(word, this.language);
      const rawClip = readingExactKey(clipText, this.language);
      if (rawWord.length > 0 && rawClip === rawWord) return true;
      if (!useNormalized) return false;
      const normWord = this.norm(word);
      const normClip = this.norm(clipText);
      return normWord.length > 0 && normClip === normWord;
    };

    const fallbackWordClip = (word: RepasoWord): string | null => {
      for (const line of word.pairLines ?? []) {
        if (course.clip(line.clip) !== null && matchesWord(word.word, line.text)) {
          return line.clip;
        }
      }
      for (const say of word.say ?? []) {
        if (course.clip(say.clip) !== null && matchesWord(word.word, say.text)) {
          return say.clip;
        }
      }
      return null;
    };

    for (const word of review?.words ?? []) {
      const recording = word.solo ?? null;
      if (recording !== null && course.clip(recording) !== null) {
        indexWord(word.word, recording);
      } else {
        const fallback = fallbackWordClip(word);
        if (fallback !== null) {
          indexWord(word.word, fallback);
        }
      }
    }

    for (const pair of course.pairs) {
      const clip = course.clip(pair.say);
      if (clip === null) continue;
      if (matchesWord(pair.word, clip.text)) {
        indexWord(pair.word, pair.say);
      }
    }

    for (const sentence of review?.sentences ?? []) {
      if (course.clip(sentence.clip) !== null) {
        const normKey = this.norm(sentence.text);
        if (normKey.length > 0 && !this.lines.has(normKey)) {
          this.lines.set(normKey, sentence.clip);
        }
        const rawKey = readingExactKey(sentence.text, this.language);
        if (rawKey.length > 0 && !this.exactLines.has(rawKey)) {
          this.exactLines.set(rawKey, sentence.clip);
        }
      }
    }
  }

  private norm(text: string): string {
    return normalizeForLanguage(this.language, text).trim();
  }

  word(token: string): ReadingAudioWordMatch | null {
    const rawKey = readingExactKey(token, this.language);
    if (rawKey.length > 0) {
      const exact = this.exactWords.get(rawKey);
      if (exact !== undefined) return exact;
    }
    if (this.language.script === "Latn") return null;
    const normKey = this.norm(token);
    if (normKey.length === 0) return null;
    return this.words.get(normKey) ?? null;
  }

  line(text: string): string | null {
    const rawKey = readingExactKey(text, this.language);
    if (rawKey.length > 0) {
      const exact = this.exactLines.get(rawKey) ?? this.exactWords.get(rawKey)?.clip;
      if (exact !== undefined) return exact;
    }
    const normKey = this.norm(text);
    if (normKey.length === 0) return null;
    return this.lines.get(normKey) ?? this.words.get(normKey)?.clip ?? null;
  }
}

export interface RecordedReaderSentence {
  readonly firstPage: number;
  readonly lastPage: number;
  readonly sentence: ReaderSentence;
}

export function recordedReaderSentences(
  doc: ReaderDocument,
  pages: readonly ReaderPage[],
): RecordedReaderSentence[] {
  if (pages.length === 0) return [];
  const out: RecordedReaderSentence[] = [];
  const byId = new Map<string, number>();
  for (const page of pages) {
    const chapter = doc.chapters[page.chapterIndex];
    if (chapter === undefined) continue;
    for (const slice of page.slices) {
      const paragraph = chapter.paragraphs[slice.paragraphIndex];
      if (paragraph === undefined) continue;
      for (const range of paragraph.sentenceRanges) {
        const clipId = range.sentence.clipId;
        if (clipId === undefined || clipId === null || clipId.length === 0) continue;
        if (range.end <= slice.charStart || range.start >= slice.charEnd) continue;
        const existingIndex = byId.get(range.sentence.id);
        if (existingIndex === undefined) {
          byId.set(range.sentence.id, out.length);
          out.push({
            firstPage: page.pageIndex,
            lastPage: page.pageIndex,
            sentence: range.sentence,
          });
        } else {
          const prev = out[existingIndex];
          if (prev !== undefined) {
            out[existingIndex] = {
              firstPage: prev.firstPage,
              lastPage: Math.max(prev.lastPage, page.pageIndex),
              sentence: prev.sentence,
            };
          }
        }
      }
    }
  }
  return out;
}

interface WordLookupIndex {
  readonly exact: Map<string, string>;
  readonly normalized: Map<string, string>;
}

function addToWordIndex(
  word: string,
  language: Language,
  exact: Map<string, string>,
  normalized: Map<string, string>,
): void {
  const trimmed = word.trim();
  if (trimmed.length === 0) return;
  const lower = trimmed.toLowerCase();
  if (!exact.has(lower)) exact.set(lower, word);
  const exactKey = readingExactKey(trimmed, language);
  if (exactKey.length > 0 && !exact.has(exactKey)) {
    exact.set(exactKey, word);
  }
  const norm = normalizeForLanguage(language, trimmed).trim();
  if (norm.length > 0 && !normalized.has(norm)) {
    normalized.set(norm, word);
  }
}

export class ReaderWordResolver {
  private readonly course: CourseCatalog;
  private readonly progress: ProgressStore;
  private readonly audio: ReadingAudio;
  private readonly language: Language;
  private readonly courseWordIndex: WordLookupIndex;

  constructor(
    course: CourseCatalog,
    progress: ProgressStore,
    audio: ReadingAudio,
  ) {
    this.course = course;
    this.progress = progress;
    this.audio = audio;
    this.language = courseLanguage(course);
    this.courseWordIndex = this.buildCourseWordIndex();
  }

  private buildCourseWordIndex(): WordLookupIndex {
    const exact = new Map<string, string>();
    const normalized = new Map<string, string>();
    const review = supportsRepasoCatalog(this.course) ? this.course.repaso : null;
    for (const word of review?.words ?? []) {
      addToWordIndex(word.word, this.language, exact, normalized);
    }
    for (const pair of this.course.pairs) {
      addToWordIndex(pair.word, this.language, exact, normalized);
    }
    for (const item of this.course.levelItems) {
      addToWordIndex(item.word, this.language, exact, normalized);
    }
    return { exact, normalized };
  }

  private progressWordIndex(): WordLookupIndex {
    const exact = new Map<string, string>();
    const normalized = new Map<string, string>();
    for (const existing of this.progress.words) {
      addToWordIndex(existing.w, this.language, exact, normalized);
    }
    return { exact, normalized };
  }

  private resolveFromIndex(rawToken: string, index: WordLookupIndex): string | null {
    const lower = rawToken.toLowerCase();
    const exactHit = index.exact.get(lower);
    if (exactHit !== undefined) return exactHit;
    const exactKey = readingExactKey(rawToken, this.language);
    if (exactKey.length > 0) {
      const keyHit = index.exact.get(exactKey);
      if (keyHit !== undefined) return keyHit;
    }
    const norm = normalizeForLanguage(this.language, rawToken).trim();
    if (norm.length > 0) {
      const normHit = index.normalized.get(norm);
      if (normHit !== undefined) return normHit;
    }
    return null;
  }

  private resolveKnownWordWith(
    rawToken: string,
    progressIndex: WordLookupIndex,
  ): string | null {
    const audioWord = this.audio.word(rawToken)?.word;
    if (audioWord !== undefined && audioWord.length > 0) return audioWord;
    const progressWord = this.resolveFromIndex(rawToken, progressIndex);
    if (progressWord !== null && progressWord.length > 0) return progressWord;
    return this.resolveFromIndex(rawToken, this.courseWordIndex);
  }

  creditSentenceWords(sentence: ReaderSentence): void {
    const progressIndex = this.progressWordIndex();
    const keys = new Set<string>();
    for (const token of languageTokens(this.language, sentence.text)) {
      const resolved = this.resolveKnownWordWith(token.text, progressIndex);
      if (resolved !== null && resolved.length > 0) keys.add(resolved);
    }
    for (const key of keys) {
      this.progress.heard(key);
    }
  }
}
