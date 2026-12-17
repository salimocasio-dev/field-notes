import { describe, expect, it } from 'vitest';
import { comesBack, occurrences, WORDS_WORDING, wordTokens } from '../src/index.ts';

describe('text-rules: comesBack', () => {
  const now = new Date(2026, 10, 19, 23, 59, 59, 999).getTime();
  const dayMs = 86_400_000;

  it('returns empty string when no return date or non-finite', () => {
    expect(comesBack(0, now)).toBe('');
    expect(comesBack(Number.NaN, now)).toBe('');
  });

  it('returns "Comes back today" when due now or in the past', () => {
    expect(comesBack(now, now)).toBe(WORDS_WORDING.comesBackToday);
    expect(comesBack(now - 5 * dayMs, now)).toBe(WORDS_WORDING.comesBackToday);
  });

  it('returns "Comes back today" when later on the same local date', () => {
    const noon = new Date(2026, 10, 19, 12, 0, 0, 0).getTime();
    expect(comesBack(noon + 1, noon)).toBe(WORDS_WORDING.comesBackToday);
    expect(comesBack(noon + 10 * 60 * 1000, noon)).toBe(WORDS_WORDING.comesBackToday);
  });

  it('returns "Comes back tomorrow" on next local date within ~1.49 days', () => {
    expect(comesBack(now + 1, now)).toBe(WORDS_WORDING.comesBackTomorrow);
    expect(comesBack(now + Math.floor(dayMs / 2) - 1, now)).toBe(WORDS_WORDING.comesBackTomorrow);
    expect(comesBack(now + dayMs, now)).toBe(WORDS_WORDING.comesBackTomorrow);
    expect(comesBack(now + 1.49 * dayMs, now)).toBe(WORDS_WORDING.comesBackTomorrow);
  });

  it('returns days for 2..13 days and weeks for 14+ days', () => {
    expect(comesBack(now + 1.5 * dayMs, now)).toBe(WORDS_WORDING.comesBackInDays(2));
    expect(comesBack(now + 2.4 * dayMs, now)).toBe(WORDS_WORDING.comesBackInDays(2));
    expect(comesBack(now + 10 * dayMs, now)).toBe(WORDS_WORDING.comesBackInDays(10));
    expect(comesBack(now + 13 * dayMs, now)).toBe(WORDS_WORDING.comesBackInDays(13));
    expect(comesBack(now + 14 * dayMs, now)).toBe(WORDS_WORDING.comesBackInWeeks(2));
    expect(comesBack(now + 20 * dayMs, now)).toBe(WORDS_WORDING.comesBackInWeeks(3));
    expect(comesBack(now + 21 * dayMs, now)).toBe(WORDS_WORDING.comesBackInWeeks(3));
  });
});

describe('text-rules: occurrences and wordTokens', () => {
  const found = (text: string, phrases: readonly (readonly string[])[]) =>
    occurrences(text, phrases).map((o) => text.slice(o.a, o.z));

  it('matches across case, accents, and punctuation', () => {
    expect(found('Mira: abuela y ABUELO.', [wordTokens('abuelo')])).toEqual(['ABUELO']);
    expect(found('¿Qué está?', [wordTokens('esta')])).toEqual(['está']);
  });

  it('matches contiguous multi-word phrases only', () => {
    expect(found('Hola, ¿cómo estás? Bien.', [wordTokens('¿cómo estás?')])).toEqual([
      'cómo estás',
    ]);
    expect(found('cómo y estás', [wordTokens('cómo estás')])).toEqual([]);
  });

  it('never matches inside another word', () => {
    expect(found('casa, casas, la casa', [wordTokens('casa')])).toEqual(['casa', 'casa']);
  });

  it('prefers earlier phrase in list at each position', () => {
    const out = occurrences('la casa grande', [wordTokens('casa grande'), wordTokens('casa')]);
    expect(out).toEqual([{ a: 3, z: 14, k: 0 }]);
  });

  it('reports UTF-16 offsets and tokenizes normalized words', () => {
    expect(occurrences('¡Sí! casa', [wordTokens('casa')])).toEqual([{ a: 5, z: 9, k: 0 }]);
    expect(wordTokens('¿cómo estás?')).toEqual(['como', 'estas']);
    expect(wordTokens('Árbol')).toEqual(['arbol']);
  });
});
