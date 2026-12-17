// word_pictures.dart: the Repaso word picture index (`libros/word_assets/index.json`).
// Building the picture's address is not here; that stays with the feature that shows it.
// Dart's `FormatException` and `ArgumentError` are `TypeError` here. Value equality and
// `toString` are not ported.
import type { CourseCatalog } from './course';
import { optionalString, requireArray, requireRecord, requireString } from './json';
import { dartTrim } from './text';

// word_pictures.dart: wordPictureIndexPath
/** Path under `historia/` for the Repaso word picture index. */
export const WORD_PICTURE_INDEX_PATH = 'libros/word_assets/index.json';

// word_pictures.dart: WordPictureEntry.assetPrefix
/** Required relative path prefix under `libros/` for dedicated word pictures. */
export const WORD_PICTURE_ASSET_PREFIX = 'word_assets/';

// word_pictures.dart: WordPictureEntry.waitingPose
/** The value of `espera` when a picturable word is awaiting a pose. */
export const WORD_PICTURE_WAITING_POSE = 'pose';

const ASSET_PATH_PATTERN = /^word_assets\/[a-z0-9_-]+\.png$/;

// word_pictures.dart: WordPictureEntry.isValidAssetPath
/**
 * Whether `path` is a safe relative dedicated word-asset path (`word_assets/<slug>.png`,
 * lowercase ASCII slug with `.png` extension). Rejects nested paths, uppercase and
 * non-slug characters, query and fragment suffixes, path traversal (including
 * percent-encoded), backslashes, and story-book paths (`img/...`, `libros/...`).
 */
export function isValidWordAssetPath(path: string): boolean {
  return ASSET_PATH_PATTERN.test(dartTrim(path));
}

// word_pictures.dart: WordPictureEntry
/** One entry in the Repaso word picture index. */
export interface WordPictureEntry {
  /** Tracked word (`w`), exact spelling with accents and punctuation. */
  readonly word: string;
  /** Place id (`lugar`). */
  readonly place: string;
  /** Whether this word can be drawn as a concrete picture (`picturable`). */
  readonly picturable: boolean;
  /** Relative path under `libros/` (`img`), for example `word_assets/casa.png`. */
  readonly image: string | null;
  /** Optional wait reason (`espera`), for example `'pose'`. */
  readonly espera: string | null;
}

// word_pictures.dart: WordPictureEntry.hasPicture
/** Whether the entry has a valid dedicated word picture to display. */
export function wordPictureHasPicture(entry: WordPictureEntry): boolean {
  return entry.picturable && entry.image !== null && isValidWordAssetPath(entry.image);
}

// word_pictures.dart: WordPictureEntry.picturePath
/** The trimmed relative path when the entry has a picture, otherwise null. */
export function wordPictureEntryPath(entry: WordPictureEntry): string | null {
  return wordPictureHasPicture(entry) && entry.image !== null ? dartTrim(entry.image) : null;
}

// word_pictures.dart: WordPictureEntry.isWaitingForPose
export function wordPictureIsWaitingForPose(entry: WordPictureEntry): boolean {
  return entry.espera === WORD_PICTURE_WAITING_POSE;
}

// word_pictures.dart: WordPictureEntry.fromJson
/**
 * Parses one entry. A non-null `img` string with an invalid path is kept and fails closed
 * through `wordPictureHasPicture` and `wordPictureEntryPath`, so one bad path never
 * stops the whole index from loading.
 */
export function parseWordPictureEntry(json: unknown): WordPictureEntry {
  const j = requireRecord(json, 'WordPictureEntry');
  const word = requireString(j['w'], 'WordPictureEntry.w');
  if (dartTrim(word) === '') throw new TypeError(`word picture entry: invalid "w": ${word}`);
  const place = requireString(j['lugar'], 'WordPictureEntry.lugar');
  if (dartTrim(place) === '') {
    throw new TypeError(`word picture entry (${word}): invalid "lugar": ${place}`);
  }
  const picturable = j['picturable'];
  if (typeof picturable !== 'boolean') {
    throw new TypeError(`word picture entry (${word}): invalid "picturable": ${String(picturable)}`);
  }
  const image = optionalString(j['img'], 'WordPictureEntry.img');
  const rawEspera = j['espera'];
  let espera: string | null;
  if (rawEspera === null || rawEspera === undefined) {
    espera = null;
  } else if (typeof rawEspera === 'string' && dartTrim(rawEspera) !== '') {
    espera = rawEspera;
  } else {
    throw new TypeError(`word picture entry (${word}): invalid "espera": ${typeof rawEspera}`);
  }
  return Object.freeze({ word, place, picturable, image, espera });
}

// word_pictures.dart: WordPictureEntry.toJson
/** The entry as `content/word_assets/draw.js` writes it (`espera` only when there is one). */
export function wordPictureEntryToJson(entry: WordPictureEntry): Record<string, unknown> {
  return {
    w: entry.word,
    lugar: entry.place,
    picturable: entry.picturable,
    img: entry.image,
    ...(entry.espera === null ? {} : { espera: entry.espera }),
  };
}

// word_pictures.dart: WordPictureIndex
/**
 * Parsed index from `libros/word_assets/index.json`. Lookup is by exact string, with no
 * Unicode normalization: producers must write canonical NFC strings, which keeps
 * `bebé` and `bebe` apart.
 */
export class WordPictureIndex {
  /** Expected schema version (`v`). */
  static readonly version = 1;
  /** An index with no entries. */
  static readonly empty: WordPictureIndex = new WordPictureIndex([]);

  /** Entries in index / repaso order. */
  readonly entries: readonly WordPictureEntry[];
  /** Entries keyed by exact word. */
  readonly byWord: ReadonlyMap<string, WordPictureEntry>;

  /** Throws `TypeError` on a duplicate word. */
  constructor(entries: readonly WordPictureEntry[]) {
    const map = new Map<string, WordPictureEntry>();
    for (const entry of entries) {
      if (map.has(entry.word)) {
        throw new TypeError(`entries: Duplicate word picture entry for "${entry.word}"`);
      }
      map.set(entry.word, entry);
    }
    this.entries = Object.freeze([...entries]);
    this.byWord = map;
  }

  /** The entry for `word` by exact match, or null. */
  entryFor(word: string): WordPictureEntry | null {
    return this.byWord.get(word) ?? null;
  }

  get isEmpty(): boolean {
    return this.entries.length === 0;
  }

  get length(): number {
    return this.entries.length;
  }
}

// word_pictures.dart: WordPictureIndex.fromJson
/** Throws `TypeError` on a wrong version, a bad entry or a duplicate word. */
export function parseWordPictureIndex(json: unknown): WordPictureIndex {
  const j = requireRecord(json, 'WordPictureIndex');
  if (j['v'] !== WordPictureIndex.version) {
    throw new TypeError(
      `word_assets/index.json: version ${String(j['v'])}, not ${String(WordPictureIndex.version)}`,
    );
  }
  const raw = requireArray(j['palabras'], 'WordPictureIndex.palabras');
  const seen = new Set<string>();
  const parsed: WordPictureEntry[] = [];
  for (const item of raw) {
    const entry = parseWordPictureEntry(item);
    if (seen.has(entry.word)) {
      throw new TypeError(`word_assets/index.json: duplicate word "${entry.word}"`);
    }
    seen.add(entry.word);
    parsed.push(entry);
  }
  return new WordPictureIndex(parsed);
}

// word_pictures.dart: WordPictureIndex.toJson
export function wordPictureIndexToJson(index: WordPictureIndex): Record<string, unknown> {
  return { v: WordPictureIndex.version, palabras: index.entries.map(wordPictureEntryToJson) };
}

// word_pictures.dart: WordPictureCatalog
/**
 * A `CourseCatalog` that supplies the Repaso word picture index. Not a member of
 * `CourseCatalog`. A catalog without it falls back to `WordPictureIndex.empty` through
 * `wordPictureIndexOf`.
 */
export interface WordPictureCatalog {
  readonly wordPictureIndex: WordPictureIndex | null;
}

/** True only when `wordPictureIndex` is a `WordPictureIndex` or null; raw JSON is read by `wordPictureIndexOf`. */
export function supportsWordPictureCatalog(
  course: CourseCatalog,
): course is CourseCatalog & WordPictureCatalog {
  if (!('wordPictureIndex' in course)) return false;
  const value = (course as { readonly wordPictureIndex: unknown }).wordPictureIndex;
  return value === null || value instanceof WordPictureIndex;
}

const parsedIndexCache = new WeakMap<object, WordPictureIndex>();

// word_pictures.dart: CourseWordPictures.wordPictureIndex
/**
 * The catalog's index, or `WordPictureIndex.empty` when it has none. A `WordPictureIndex` is
 * returned as it is. A raw JSON object (what a catalog that has not parsed its file
 * gives) is parsed once per object and gives `WordPictureIndex.empty` when it cannot be read.
 */
export function wordPictureIndexOf(course: CourseCatalog): WordPictureIndex {
  if (!('wordPictureIndex' in course)) return WordPictureIndex.empty;
  const raw = (course as { readonly wordPictureIndex: unknown }).wordPictureIndex;
  if (raw instanceof WordPictureIndex) return raw;
  if (typeof raw !== 'object' || raw === null) return WordPictureIndex.empty;
  const cached = parsedIndexCache.get(raw);
  if (cached !== undefined) return cached;
  let parsed: WordPictureIndex;
  try {
    parsed = parseWordPictureIndex(raw);
  } catch {
    parsed = WordPictureIndex.empty;
  }
  parsedIndexCache.set(raw, parsed);
  return parsed;
}

// word_pictures.dart: CourseWordPictures.wordPicture
/** The entry for `word` by exact match, or null. */
export function wordPictureOf(course: CourseCatalog, word: string): WordPictureEntry | null {
  return wordPictureIndexOf(course).entryFor(word);
}

// word_pictures.dart: CourseWordPictures.wordPicturePath
/**
 * The validated relative picture path (`word_assets/<slug>.png`) for `word`, or null if
 * absent, unpicturable, awaiting a pose, or invalid. The match is exact: unlike the
 * earlier feature code, there is no fall-back to the folded word key.
 */
export function wordPicturePath(course: CourseCatalog, word: string): string | null {
  const entry = wordPictureOf(course, word);
  return entry === null ? null : wordPictureEntryPath(entry);
}
