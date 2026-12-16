// Port of added_words_test.dart. Its RepasoServing group needs repaso.dart, which is not
// ported; its store tests exercise the Dart fake itself, so only the seam is checked here.
import { describe, expect, test } from 'vitest';
import {
  addAddedWord,
  type AddedWord,
  ADDED_WORD_SOURCES,
  type AddedWordInput,
  addedWordKey,
  addedWordsOf,
  addedWordToJson,
  type AddedWordsProgressStore,
  copyAddedWord,
  deduplicateAddedWords,
  editAddedWord,
  findAddedWord,
  isAddedWord,
  makeAddedWord,
  parseAddedWord,
  type ProgressStore,
  removeAddedWord,
  supportsAddedWords,
  UnsupportedCapabilityError,
} from '../src/index';
import { plainStore } from './fakes';

describe('addedWordKey and deduplicateAddedWords', () => {
  test('trims, collapses whitespace, folds case and keeps accents', () => {
    expect(addedWordKey('Zapato')).toBe('zapato');
    expect(addedWordKey('  ZAPATO  ')).toBe('zapato');
    expect(addedWordKey('  hace   \t\n  calor  ')).toBe('hace calor');
    expect(addedWordKey('PAPÁ')).toBe('papá');
    expect(addedWordKey('papa')).not.toBe(addedWordKey('papá'));
  });

  test('keeps the first entry per key in a frozen list', () => {
    const first = makeAddedWord({ word: 'Zapato', meaning: 'shoe', addedAt: 100 });
    const duplicate = makeAddedWord({ word: '  zapato  ', meaning: 'boot', addedAt: 200 });
    const accented = makeAddedWord({ word: 'papá', meaning: 'dad', addedAt: 300 });
    const plain = makeAddedWord({ word: 'papa', meaning: 'potato', addedAt: 400 });
    const result = deduplicateAddedWords([first, duplicate, accented, plain]);
    expect(result).toEqual([first, accented, plain]);
    expect(Object.isFrozen(result)).toBe(true);
  });
});

describe('the AddedWord model', () => {
  test('normalises fields', () => {
    expect(
      makeAddedWord({
        word: '  Buenos   días  ',
        meaning: '  good morning  ',
        sentence: '   ',
        source: 'video',
        sourceTitle: '  Episode 1  ',
        addedAt: 0,
      }),
    ).toEqual({
      word: 'Buenos días',
      meaning: 'good morning',
      sentence: null,
      source: 'video',
      sourceTitle: 'Episode 1',
      addedAt: 0,
    });
    const empty = makeAddedWord({ word: 'sol', meaning: '', sourceTitle: '\t', addedAt: 10 });
    expect(empty).toMatchObject({ meaning: null, sourceTitle: null, source: 'typed' });
  });

  test('rejects an empty word and a negative time', () => {
    expect(() => makeAddedWord({ word: '   ', addedAt: 1 })).toThrow(TypeError);
    expect(() => makeAddedWord({ word: 'hola', addedAt: -1 })).toThrow(RangeError);
  });

  test('copy keeps values unless changed or cleared', () => {
    const base = makeAddedWord({
      word: 'mesa',
      meaning: 'table',
      sentence: 'La mesa.',
      source: 'text',
      sourceTitle: 'Book 1',
      addedAt: 500,
    });
    expect(copyAddedWord(base, {})).toEqual(base);
    expect(
      copyAddedWord(base, {
        meaning: 'desk',
        clearMeaning: true,
        sentence: 'Otra frase.',
        clearSentence: true,
        sourceTitle: 'Book 2',
        clearSourceTitle: true,
      }),
    ).toMatchObject({ meaning: null, sentence: null, sourceTitle: null });
    expect(copyAddedWord(base, { meaning: 'desk', addedAt: 600 })).toMatchObject({
      meaning: 'desk',
      sentence: 'La mesa.',
      addedAt: 600,
    });
    expect(copyAddedWord(base, { meaning: '' }).meaning).toBeNull();
  });

  test.each(ADDED_WORD_SOURCES)('JSON round-trips a %s word', (source) => {
    const input: AddedWordInput = {
      word: 'mesa',
      meaning: 'table',
      sentence: 'La mesa.',
      source,
      sourceTitle: 'Title',
      addedAt: 1234,
    };
    const word = makeAddedWord(input);
    expect(parseAddedWord(JSON.parse(JSON.stringify(addedWordToJson(word))))).toEqual(word);
  });

  test('leaves empty fields out of the JSON', () => {
    const json = { word: 'agua', source: 'typed', addedAt: 42 };
    expect(addedWordToJson(makeAddedWord({ word: 'agua', addedAt: 42 }))).toEqual(json);
    expect(parseAddedWord(json)).toEqual(makeAddedWord({ word: 'agua', addedAt: 42 }));
    expect(parseAddedWord({ word: 'agua', addedAt: 42.0 }).addedAt).toBe(42);
  });

  test.each<[string, unknown]>([
    ['not an object', 'agua'],
    ['no word', { addedAt: 1 }],
    ['blank word', { word: '  ', addedAt: 1 }],
    ['numeric word', { word: 3, addedAt: 1 }],
    ['numeric meaning', { word: 'a', meaning: 3, addedAt: 1 }],
    ['numeric sentence', { word: 'a', sentence: 3, addedAt: 1 }],
    ['numeric title', { word: 'a', sourceTitle: 3, addedAt: 1 }],
    ['numeric source', { word: 'a', source: 3, addedAt: 1 }],
    ['unknown source', { word: 'a', source: 'book', addedAt: 1 }],
    ['no time', { word: 'a' }],
    ['text time', { word: 'a', addedAt: '1' }],
    ['negative time', { word: 'a', addedAt: -1 }],
    ['fractional time', { word: 'a', addedAt: 1.5 }],
    ['infinite time', { word: 'a', addedAt: Number.POSITIVE_INFINITY }],
  ])('rejects %s', (_, json) => {
    expect(() => parseAddedWord(json)).toThrow(TypeError);
  });
});

describe('the added-words seam', () => {
  const entry = makeAddedWord({ word: 'Zapato', addedAt: 1 });

  test('a store without it reads empty and refuses writes', () => {
    const store: ProgressStore = plainStore();
    expect(supportsAddedWords(store)).toBe(false);
    expect(addedWordsOf(store)).toEqual([]);
    expect(findAddedWord(store, 'zapato')).toBeNull();
    expect(isAddedWord(store, 'zapato')).toBe(false);
    expect(() => addAddedWord(store, entry)).toThrow(UnsupportedCapabilityError);
    expect(() => editAddedWord(store, 'zapato', {})).toThrow(UnsupportedCapabilityError);
    expect(() => removeAddedWord(store, 'zapato')).toThrow(UnsupportedCapabilityError);
  });

  test('a store with it gets every call', () => {
    const words: AddedWord[] = [];
    const seam: AddedWordsProgressStore = {
      addedWords: words,
      addedWord: (word) =>
        words.find((candidate) => addedWordKey(candidate.word) === addedWordKey(word)) ?? null,
      addAddedWord: (added) => {
        words.push(added);
        return added;
      },
      editAddedWord: () => null,
      removeAddedWord: () => words.pop() !== undefined,
    };
    const store: ProgressStore = Object.assign(plainStore(), seam);
    expect(supportsAddedWords(store)).toBe(true);
    expect(addAddedWord(store, entry)).toBe(entry);
    expect(addedWordsOf(store)).toEqual([entry]);
    expect(findAddedWord(store, ' ZAPATO ')).toBe(entry);
    expect(isAddedWord(store, 'zapato')).toBe(true);
    expect(editAddedWord(store, 'zapato', {})).toBeNull();
    expect(removeAddedWord(store, 'zapato')).toBe(true);
    expect(addedWordsOf(store)).toEqual([]);
  });
});
