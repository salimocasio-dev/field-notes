import { hasMembers, hasMethods, UnsupportedCapabilityError } from './capability';
import { requireRecord } from './json';
import type { ProgressStore } from './progress-store';
import { collapseWhitespace, dartTrim } from './text';
import { wordProgressKey } from './word-progress-key';

// added_words.dart: AddedWordSource
export const ADDED_WORD_SOURCES = ['typed', 'video', 'text', 'migrated'] as const;
export type AddedWordSource = (typeof ADDED_WORD_SOURCES)[number];

// added_words.dart: AddedWord
/** A learner-added word. Build one with `makeAddedWord`, which normalises the text. */
export interface AddedWord {
  readonly word: string;
  readonly meaning: string | null;
  readonly sentence: string | null;
  readonly source: AddedWordSource;
  readonly sourceTitle: string | null;
  /** Epoch milliseconds, `>= 0`. */
  readonly addedAt: number;
}

export interface AddedWordInput {
  readonly word: string;
  readonly meaning?: string | null;
  readonly sentence?: string | null;
  readonly source?: AddedWordSource;
  readonly sourceTitle?: string | null;
  readonly addedAt: number;
}

// added_words.dart: _normalizeOptionalText
function optionalText(value: string | null | undefined): string | null {
  if (value === null || value === undefined) return null;
  const trimmed = dartTrim(value);
  return trimmed === '' ? null : trimmed;
}

// added_words.dart: AddedWord constructor
export function makeAddedWord(input: AddedWordInput): AddedWord {
  const word = collapseWhitespace(input.word);
  // Dart: ArgumentError
  if (word === '') throw new TypeError('word: Must not be empty.');
  if (input.addedAt < 0) throw new RangeError('addedAt: Must be non-negative.');
  return Object.freeze({
    word,
    meaning: optionalText(input.meaning),
    sentence: optionalText(input.sentence),
    source: input.source ?? 'typed',
    sourceTitle: optionalText(input.sourceTitle),
    addedAt: input.addedAt,
  });
}

function textField(record: Readonly<Record<string, unknown>>, key: string): string | null {
  const value = record[key];
  if (value === null || value === undefined) return null;
  // Dart: FormatException
  if (typeof value !== 'string') throw new TypeError(`AddedWord.${key} must be a String or null.`);
  return value;
}

function parseSource(value: unknown): AddedWordSource {
  if (value === null || value === undefined) return 'typed';
  // Dart: FormatException
  if (typeof value !== 'string') throw new TypeError('AddedWord.source must be a String or null.');
  const source = ADDED_WORD_SOURCES.find((candidate) => candidate === value);
  if (source === undefined) throw new TypeError(`Unknown AddedWord.source: ${value}`);
  return source;
}

// added_words.dart: AddedWord.fromJson
export function parseAddedWord(json: unknown): AddedWord {
  const record = requireRecord(json, 'AddedWord');
  const word = record['word'];
  // Dart: FormatException
  if (typeof word !== 'string' || collapseWhitespace(word) === '') {
    throw new TypeError('AddedWord.word must be a non-empty String.');
  }
  const meaning = textField(record, 'meaning');
  const sentence = textField(record, 'sentence');
  const sourceTitle = textField(record, 'sourceTitle');
  const source = parseSource(record['source']);
  const addedAt = record['addedAt'];
  if (typeof addedAt !== 'number' || !Number.isInteger(addedAt) || addedAt < 0) {
    throw new TypeError('AddedWord.addedAt must be a finite non-negative whole number.');
  }
  return makeAddedWord({ word, meaning, sentence, source, sourceTitle, addedAt: addedAt + 0 });
}

// added_words.dart: AddedWord.toJson
export function addedWordToJson(entry: AddedWord): Record<string, unknown> {
  return {
    word: entry.word,
    ...(entry.meaning === null ? {} : { meaning: entry.meaning }),
    ...(entry.sentence === null ? {} : { sentence: entry.sentence }),
    source: entry.source,
    ...(entry.sourceTitle === null ? {} : { sourceTitle: entry.sourceTitle }),
    addedAt: entry.addedAt,
  };
}

export interface AddedWordChanges {
  readonly meaning?: string | null;
  readonly clearMeaning?: boolean;
  readonly sentence?: string | null;
  readonly clearSentence?: boolean;
  readonly source?: AddedWordSource;
  readonly sourceTitle?: string | null;
  readonly clearSourceTitle?: boolean;
  readonly addedAt?: number;
}

// added_words.dart: AddedWord.copyWith
export function copyAddedWord(entry: AddedWord, changes: AddedWordChanges): AddedWord {
  return makeAddedWord({
    word: entry.word,
    meaning: changes.clearMeaning === true ? null : (changes.meaning ?? entry.meaning),
    sentence: changes.clearSentence === true ? null : (changes.sentence ?? entry.sentence),
    source: changes.source ?? entry.source,
    sourceTitle:
      changes.clearSourceTitle === true ? null : (changes.sourceTitle ?? entry.sourceTitle),
    addedAt: changes.addedAt ?? entry.addedAt,
  });
}

// added_words.dart: addedWordKey
export function addedWordKey(word: string): string {
  return wordProgressKey(word);
}

// added_words.dart: deduplicateAddedWords
/** Keeps only the first entry for each `addedWordKey`. */
export function deduplicateAddedWords(words: Iterable<AddedWord>): readonly AddedWord[] {
  const seen = new Set<string>();
  const result: AddedWord[] = [];
  for (const entry of words) {
    const key = addedWordKey(entry.word);
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(entry);
  }
  return Object.freeze(result);
}

export interface AddedWordEdit {
  readonly meaning?: string | null;
  readonly clearMeaning?: boolean;
  readonly sentence?: string | null;
  readonly clearSentence?: boolean;
}

// added_words.dart: AddedWordsProgressStore
/**
 * Stores learner-added words. Implementations deduplicate by `addedWordKey`, schedule a
 * new word due today on the ear skill without replacing existing progress, and take a
 * removed word out of review.
 */
export interface AddedWordsProgressStore {
  readonly addedWords: readonly AddedWord[];
  addedWord(word: string): AddedWord | null;
  /** Returns the existing entry unchanged when one has the same key. */
  addAddedWord(entry: AddedWord): AddedWord;
  editAddedWord(word: string, edit: AddedWordEdit): AddedWord | null;
  removeAddedWord(word: string): boolean;
}

export function supportsAddedWords(
  store: ProgressStore,
): store is ProgressStore & AddedWordsProgressStore {
  return (
    hasMethods(store, 'addedWord', 'addAddedWord', 'editAddedWord', 'removeAddedWord') &&
    hasMembers(store, 'addedWords')
  );
}

function missingStore(): UnsupportedCapabilityError {
  return new UnsupportedCapabilityError('This store does not implement AddedWordsProgressStore.');
}

// added_words.dart: AddedWordsProgress.addedWords
export function addedWordsOf(store: ProgressStore): readonly AddedWord[] {
  return supportsAddedWords(store) ? store.addedWords : [];
}

// added_words.dart: AddedWordsProgress.addedWord
export function findAddedWord(store: ProgressStore, word: string): AddedWord | null {
  return supportsAddedWords(store) ? store.addedWord(word) : null;
}

// added_words.dart: AddedWordsProgress.isAddedWord
export function isAddedWord(store: ProgressStore, word: string): boolean {
  return findAddedWord(store, word) !== null;
}

// added_words.dart: AddedWordsProgress.addAddedWord
export function addAddedWord(store: ProgressStore, entry: AddedWord): AddedWord {
  if (supportsAddedWords(store)) return store.addAddedWord(entry);
  throw missingStore();
}

// added_words.dart: AddedWordsProgress.editAddedWord
export function editAddedWord(
  store: ProgressStore,
  word: string,
  edit: AddedWordEdit,
): AddedWord | null {
  if (supportsAddedWords(store)) return store.editAddedWord(word, edit);
  throw missingStore();
}

// added_words.dart: AddedWordsProgress.removeAddedWord
export function removeAddedWord(store: ProgressStore, word: string): boolean {
  if (supportsAddedWords(store)) return store.removeAddedWord(word);
  throw missingStore();
}
