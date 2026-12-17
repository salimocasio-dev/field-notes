import { languageTokens, normalizeForLanguage, SPANISH, type Language } from '@coqui/contracts';
import { WORDS_WORDING } from './wording.ts';

export interface Occurrence {
  readonly a: number;
  readonly z: number;
  readonly k: number;
}

export function occurrences(
  text: string,
  phrases: readonly (readonly string[])[],
  language: Language = SPANISH,
): Occurrence[] {
  const tokens = languageTokens(language, text).map((tok) => ({
    s: tok.start,
    e: tok.end,
    n: normalizeForLanguage(language, tok.text).trim(),
  }));
  const out: Occurrence[] = [];
  for (let i = 0; i < tokens.length; i += 1) {
    for (let k = 0; k < phrases.length; k += 1) {
      const phrase = phrases[k];
      if (phrase === undefined || phrase.length === 0 || i + phrase.length > tokens.length) {
        continue;
      }
      let fits = true;
      for (let j = 0; j < phrase.length; j += 1) {
        if (tokens[i + j]?.n !== phrase[j]) {
          fits = false;
          break;
        }
      }
      if (!fits) continue;
      const startTok = tokens[i];
      const endTok = tokens[i + phrase.length - 1];
      if (startTok !== undefined && endTok !== undefined) {
        out.push({ a: startTok.s, z: endTok.e, k });
      }
      i += phrase.length - 1;
      break;
    }
  }
  return out;
}

export function wordTokens(word: string, language: Language = SPANISH): string[] {
  const norm = normalizeForLanguage(language, word).trim();
  return norm === '' ? [] : norm.split(' ');
}

export function sameLocalDate(aMs: number, bMs: number): boolean {
  if (!Number.isFinite(aMs) || !Number.isFinite(bMs)) return false;
  const a = new Date(Math.trunc(aMs));
  const b = new Date(Math.trunc(bMs));
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

export function comesBack(due: number, now: number): string {
  if (due === 0 || !Number.isFinite(due)) return '';
  if (due <= now || sameLocalDate(due, now)) return WORDS_WORDING.comesBackToday;
  const n = Math.max(1, Math.floor((due - now) / 864e5 + 0.5));
  if (n === 1) return WORDS_WORDING.comesBackTomorrow;
  if (n < 14) return WORDS_WORDING.comesBackInDays(n);
  return WORDS_WORDING.comesBackInWeeks(Math.floor(n / 7 + 0.5));
}
