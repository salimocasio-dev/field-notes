import {
  type CourseCatalog,
  type Language,
  courseLanguage,
  normalizeForLanguage,
} from "@coqui/contracts";
import { type RepasoWord, supportsRepasoCatalog } from "./contracts.ts";
import { readingExactKey } from "./reading.ts";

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
