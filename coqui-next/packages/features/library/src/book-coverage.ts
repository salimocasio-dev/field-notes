import {
  type Language,
  type WordRecord,
  languageTokens,
  normalizeForLanguage,
} from "@coqui/contracts";
import { ReaderDocument } from "./reader-model.ts";
import type { ReadingText } from "./reading.ts";
import { LibraryWording } from "./wording.ts";

export const coveragePhraseStretch = LibraryWording.coveragePhraseStretch;
export const coveragePhraseClose = LibraryWording.coveragePhraseClose;
export const coveragePhraseEasy = LibraryWording.coveragePhraseEasy;

export function coveragePhrase(percent: number): string {
  if (percent >= 98) return coveragePhraseEasy;
  if (percent >= 90) return coveragePhraseClose;
  return coveragePhraseStretch;
}

export class BookCoverage {
  constructor(
    readonly heardWords: number,
    readonly totalWords: number,
  ) {}

  get ratio(): number {
    return this.totalWords <= 0 ? 0.0 : this.heardWords / this.totalWords;
  }

  get percent(): number {
    return this.totalWords <= 0 ? 0 : Math.floor((this.heardWords * 100) / this.totalWords);
  }

  get phrase(): string {
    return coveragePhrase(this.percent);
  }

  get headline(): string {
    return LibraryWording.coverageHeadline(this.percent);
  }
}

const UNICODE_LETTER_RE = /\p{L}/gu;
const LATIN_LETTER_RE = /^\p{Script=Latin}$/u;
const ARABIC_LETTER_RE = /^\p{Script=Arabic}$/u;

function isTargetScriptWord(token: string, script: string): boolean {
  const letters = token.match(UNICODE_LETTER_RE);
  if (letters === null || letters.length === 0) return false;
  let scriptRe: RegExp;
  if (script === "Latn") {
    scriptRe = LATIN_LETTER_RE;
  } else if (script === "Arab") {
    scriptRe = ARABIC_LETTER_RE;
  } else {
    return false;
  }
  for (const ch of letters) {
    if (!scriptRe.test(ch)) return false;
  }
  return true;
}

export function coverage(
  book: ReaderDocument,
  records: Iterable<WordRecord>,
  language: Language,
): BookCoverage {
  // Ensure unsupported scripts throw UnsupportedCapabilityError even on empty inputs.
  normalizeForLanguage(language, "");

  const heardKeys = new Set<string>();
  for (const record of records) {
    if (record.ear.etapa < 1) continue;
    const key = normalizeForLanguage(language, record.w).trim();
    if (key.length > 0) {
      heardKeys.add(key);
    }
  }

  let heardWords = 0;
  let totalWords = 0;

  for (const chapter of book.chapters) {
    for (const paragraph of chapter.paragraphs) {
      for (const sentence of paragraph.sentences) {
        for (const token of languageTokens(language, sentence.text)) {
          if (!isTargetScriptWord(token.text, language.script)) continue;
          const key = normalizeForLanguage(language, token.text).trim();
          if (key.length === 0) continue;
          totalWords += 1;
          if (heardKeys.has(key)) {
            heardWords += 1;
          }
        }
      }
    }
  }

  return new BookCoverage(heardWords, totalWords);
}

export function coverageOfText(
  book: ReadingText,
  records: Iterable<WordRecord>,
  language: Language,
): BookCoverage {
  return coverage(ReaderDocument.fromPersonal(book), records, language);
}
