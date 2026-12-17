import { addedWordKey, type CourseCatalog } from '@coqui/contracts';
import { isRecord } from '../json-record.ts';

export interface CourseRepasoWord {
  readonly word: string;
  readonly meaning: string | null;
}

/**
 * Extracts course Repaso word entries from `course.repaso.palabras` when
 * present (e.g. `@coqui/content`'s `ContentCatalog` or a test catalog).
 */
export function readRepasoWords(course: CourseCatalog): readonly CourseRepasoWord[] {
  const repaso: unknown = Reflect.get(course, 'repaso');
  if (!isRecord(repaso)) return [];
  const rawWords = repaso['palabras'];
  const list = Array.isArray(rawWords)
    ? rawWords
    : Array.isArray(repaso['words'])
      ? repaso['words']
      : null;
  if (list === null) return [];
  const out: CourseRepasoWord[] = [];
  for (const entry of list) {
    if (!isRecord(entry)) continue;
    const rawWord = entry['w'] ?? entry['word'];
    if (typeof rawWord !== 'string' || rawWord.trim() === '') continue;
    const rawMeaning = entry['en'] ?? entry['meaning'];
    const meaning =
      typeof rawMeaning === 'string' && rawMeaning.trim() !== ''
        ? rawMeaning.trim()
        : null;
    out.push({ word: rawWord, meaning });
  }
  return out;
}

export function findRepasoWord(
  words: readonly CourseRepasoWord[],
  text: string,
): CourseRepasoWord | null {
  const exact = words.find((entry) => entry.word === text);
  if (exact !== undefined) return exact;
  const targetKey = addedWordKey(text);
  return words.find((entry) => addedWordKey(entry.word) === targetKey) ?? null;
}
