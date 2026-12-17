import {
  addedWordKey,
  type CourseCatalog,
} from '@coqui/contracts';
import {
  optionalString,
  readProperty,
  requireArray,
  requireRecord,
  requireString,
} from './json-helpers.ts';

export const WORD_PICTURE_INDEX_PATH = 'libros/word_assets/index.json';
const ASSET_PATH_PATTERN = /^word_assets\/[a-z0-9_-]+\.png$/;

export function isValidWordAssetPath(path: string): boolean {
  return ASSET_PATH_PATTERN.test(path.trim());
}

export interface WordPictureEntry {
  readonly word: string;
  readonly place: string;
  readonly picturable: boolean;
  readonly image: string | null;
  readonly espera: string | null;
}

export function wordPictureHasPicture(entry: WordPictureEntry): boolean {
  return entry.picturable && entry.image !== null && isValidWordAssetPath(entry.image);
}

export function wordPicturePathFromEntry(entry: WordPictureEntry): string | null {
  return wordPictureHasPicture(entry) && entry.image !== null ? entry.image.trim() : null;
}

export function parseWordPictureEntry(json: unknown): WordPictureEntry {
  const record = requireRecord(json, 'WordPictureEntry');
  const word = requireString(record['w'], 'WordPictureEntry.w');
  if (word.trim() === '') throw new TypeError(`word picture entry: invalid "w": ${word}`);
  const place = requireString(record['lugar'], 'WordPictureEntry.lugar');
  if (place.trim() === '') {
    throw new TypeError(`word picture entry (${word}): invalid "lugar": ${place}`);
  }
  const picturable = record['picturable'];
  if (typeof picturable !== 'boolean') {
    throw new TypeError(`word picture entry (${word}): invalid "picturable": ${String(picturable)}`);
  }
  const image = optionalString(record['img'], 'WordPictureEntry.img');
  const rawEspera = record['espera'];
  let espera: string | null;
  if (rawEspera === null || rawEspera === undefined) {
    espera = null;
  } else if (typeof rawEspera === 'string' && rawEspera.trim() !== '') {
    espera = rawEspera;
  } else {
    throw new TypeError(`word picture entry (${word}): invalid "espera": ${typeof rawEspera}`);
  }
  return Object.freeze({ word, place, picturable, image, espera });
}

export class WordPictureIndex {
  static readonly version = 1;
  static readonly empty = new WordPictureIndex([]);

  readonly entries: readonly WordPictureEntry[];
  readonly byWord: ReadonlyMap<string, WordPictureEntry>;

  constructor(entries: readonly WordPictureEntry[]) {
    const map = new Map<string, WordPictureEntry>();
    for (const entry of entries) {
      if (map.has(entry.word)) {
        throw new TypeError(`Duplicate word picture entry for "${entry.word}"`);
      }
      map.set(entry.word, entry);
    }
    this.entries = Object.freeze([...entries]);
    this.byWord = map;
  }

  entryFor(word: string): WordPictureEntry | null {
    return this.byWord.get(word) ?? null;
  }
}

export function parseWordPictureIndex(json: unknown): WordPictureIndex {
  const record = requireRecord(json, 'WordPictureIndex');
  if (record['v'] !== WordPictureIndex.version) {
    throw new TypeError(
      `word_assets/index.json: version ${String(record['v'])}, not ${String(WordPictureIndex.version)}`,
    );
  }
  const rawEntries = requireArray(record['palabras'], 'WordPictureIndex.palabras');
  const seen = new Set<string>();
  const parsed: WordPictureEntry[] = [];
  for (const item of rawEntries) {
    const entry = parseWordPictureEntry(item);
    if (seen.has(entry.word)) {
      throw new TypeError(`word_assets/index.json: duplicate word "${entry.word}"`);
    }
    seen.add(entry.word);
    parsed.push(entry);
  }
  return new WordPictureIndex(parsed);
}

const parsedPictureIndexCache = new WeakMap<object, WordPictureIndex>();

export function wordPictureIndexOf(course: CourseCatalog): WordPictureIndex {
  const raw = readProperty(course, 'wordPictureIndex');
  if (raw == null) return WordPictureIndex.empty;
  if (raw instanceof WordPictureIndex) return raw;
  if (typeof raw !== 'object') return WordPictureIndex.empty;
  const cached = parsedPictureIndexCache.get(raw);
  if (cached !== undefined) return cached;
  let parsed: WordPictureIndex;
  try {
    parsed = parseWordPictureIndex(raw);
  } catch {
    parsed = WordPictureIndex.empty;
  }
  parsedPictureIndexCache.set(raw, parsed);
  return parsed;
}

export function wordPicturePathOf(course: CourseCatalog, word: string): string | null {
  const index = wordPictureIndexOf(course);
  const exact = index.entryFor(word);
  if (exact !== null) return wordPicturePathFromEntry(exact);
  const key = addedWordKey(word);
  for (const entry of index.entries) {
    if (addedWordKey(entry.word) === key) {
      return wordPicturePathFromEntry(entry);
    }
  }
  return null;
}

export function defaultWordImageUrl(path: string): string {
  return `libros/${path}?v=39`;
}
