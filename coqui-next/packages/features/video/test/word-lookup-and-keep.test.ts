import { makeSkillRecord, normalize } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { WordKeeper, WordLookup } from '../src/index.ts';
import { TestProgressStore, createTestCourseCatalog } from './helpers/fakes.ts';

describe('WordLookup and WordKeeper', () => {
  it('trims edge punctuation including Spanish ¿ and ¡ and reports course Repaso meanings', () => {
    const progress = new TestProgressStore();
    progress.seedWord({
      w: 'hola',
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ bien: 1, etapa: 1 }),
      mouth: makeSkillRecord(),
      read: null,
    });
    progress.seedWord({
      w: 'casa',
      primera: 1,
      oida: 2,
      ear: makeSkillRecord(),
      mouth: makeSkillRecord(),
      read: null,
    });

    const course = createTestCourseCatalog({
      repasoPalabras: [{ w: 'hola', en: 'hello' }, { w: 'amigo', en: 'friend' }],
    });
    const lookup = WordLookup.fromServices(progress, course);

    expect(WordLookup.trimEdges('¿Hola!')).toBe('Hola');
    expect(lookup.statusOf('¡Hola!')).toBe('known');
    expect(lookup.statusOf('casa.')).toBe('learning');
    expect(lookup.statusOf('amigo,')).toBe('unknown');
    expect(lookup.infoFor('amigo,')).toEqual({
      word: 'amigo',
      status: 'unknown',
      meaning: 'friend',
    });
    expect(lookup.wordsOf('¿Qué pasa, amigo? —')).toEqual(['¿Qué', 'pasa,', 'amigo?']);
    expect(lookup.isIPlusOne('Hola casa amigo')).toBe(true);
    expect(lookup.isIPlusOne('Hola casa')).toBe(false);
  });

  it('keeps tapped words with single sentence, strips sentence-opening capital, and earns no minutes or streak', () => {
    const progress = new TestProgressStore();
    const course = createTestCourseCatalog({
      repasoPalabras: [{ w: 'caminar', en: 'to walk' }],
    });
    const now = 1_700_000_000_000;
    const keeper = new WordKeeper({ progress, course, nowMs: () => now });
    const lookup = WordLookup.fromServices(progress, course);

    expect(keeper.canKeep).toBe(true);

    // Course word with meaning keeps directly
    const infoCourse = lookup.infoFor('Caminar');
    expect(keeper.needsMeaning(infoCourse)).toBe(false);
    expect(
      keeper.keep(infoCourse, {
        line: 'Caminar es bueno.',
        opensSentence: true,
      }),
    ).toBe(true);
    expect(progress.addedWord('caminar')).toMatchObject({
      word: 'caminar',
      meaning: 'to walk',
      sentence: 'Caminar es bueno.',
      source: 'video',
    });
    expect(keeper.stateOf('caminar')).toBe('inRepasoToday');

    // Non-course word without meaning requires typed meaning
    const infoUnknown = lookup.infoFor('Ventana');
    expect(keeper.needsMeaning(infoUnknown)).toBe(true);
    expect(
      keeper.keep(infoUnknown, {
        line: 'Ventana abierta.',
        opensSentence: true,
        typedMeaning: '   ',
      }),
    ).toBe(false);
    expect(
      keeper.keep(infoUnknown, {
        line: 'Ventana abierta.',
        opensSentence: true,
        typedMeaning: 'window',
      }),
    ).toBe(true);
    expect(progress.addedWord('ventana')).toMatchObject({
      word: 'ventana',
      meaning: 'window',
      sentence: 'Ventana abierta.',
      source: 'video',
    });

    // Zero minutes or streak days earned
    expect(progress.minutes).toBe(0);
    expect(progress.streak).toBe(0);
    expect(progress.streakMarked).toBe(0);
    expect(normalize('VENTANA')).toBe(' ventana ');
  });

  it('detects sentence-opening tokens accurately', () => {
    const words = ['Hola.', 'Buenos', 'días.', '¿Qué', 'tal?'];
    expect(WordKeeper.opensSentence(words, 0)).toBe(true);
    expect(WordKeeper.opensSentence(words, 1)).toBe(true);
    expect(WordKeeper.opensSentence(words, 2)).toBe(false);
    expect(WordKeeper.opensSentence(words, 3)).toBe(true);
    expect(WordKeeper.opensSentence(words, 4)).toBe(false);
  });
});
