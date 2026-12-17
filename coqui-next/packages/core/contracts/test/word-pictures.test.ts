// Port of word_pictures_test.dart, plus the raw-JSON read of a catalog that has not parsed its file.
import { describe, expect, test } from 'vitest';
import {
  WORD_PICTURE_INDEX_PATH,
  WORD_PICTURE_WAITING_POSE,
  WordPictureIndex,
  isValidWordAssetPath,
  parseWordPictureEntry,
  parseWordPictureIndex,
  supportsWordPictureCatalog,
  wordPictureEntryPath,
  wordPictureEntryToJson,
  wordPictureHasPicture,
  wordPictureIndexOf,
  wordPictureIndexToJson,
  wordPictureIsWaitingForPose,
  wordPictureOf,
  wordPicturePath,
} from '../src/index';
import { must, plainCourse } from './fakes';

const sample = {
  v: 1,
  palabras: [
    { w: 'casa', lugar: 'casa', picturable: true, img: 'word_assets/casa.png' },
    { w: 'saludar', lugar: 'casa', picturable: true, img: null, espera: 'pose' },
    { w: 'qué', lugar: 'casa', picturable: false, img: null },
    { w: 'bebé', lugar: 'casa', picturable: true, img: 'word_assets/bebe-accented.png' },
    { w: 'bebe', lugar: 'cafe', picturable: true, img: null, espera: 'pose' },
  ],
};

function entry(extra: Record<string, unknown>): unknown {
  return { w: 'casa', lugar: 'casa', picturable: true, img: 'word_assets/casa.png', ...extra };
}

describe('the index', () => {
  test('the path', () => {
    expect(WORD_PICTURE_INDEX_PATH).toBe('libros/word_assets/index.json');
  });

  test('parses drawn, pose-waiting, unpicturable and accented entries', () => {
    const index = parseWordPictureIndex(sample);
    expect(index.isEmpty).toBe(false);
    expect(index.length).toBe(5);
    expect(index.entries.map((e) => e.word)).toEqual(['casa', 'saludar', 'qué', 'bebé', 'bebe']);

    const casa = must(index.entryFor('casa'));
    expect(casa).toEqual({
      word: 'casa',
      place: 'casa',
      picturable: true,
      image: 'word_assets/casa.png',
      espera: null,
    });
    expect(wordPictureHasPicture(casa)).toBe(true);
    expect(wordPictureEntryPath(casa)).toBe('word_assets/casa.png');
    expect(wordPictureIsWaitingForPose(casa)).toBe(false);

    const saludar = must(index.entryFor('saludar'));
    expect(saludar.espera).toBe(WORD_PICTURE_WAITING_POSE);
    expect(wordPictureIsWaitingForPose(saludar)).toBe(true);
    expect(wordPictureHasPicture(saludar)).toBe(false);
    expect(wordPictureEntryPath(saludar)).toBeNull();

    const que = must(index.entryFor('qué'));
    expect(que.picturable).toBe(false);
    expect(wordPictureEntryPath(que)).toBeNull();

    expect(wordPictureEntryPath(must(index.entryFor('bebé')))).toBe('word_assets/bebe-accented.png');
    expect(wordPictureEntryPath(must(index.entryFor('bebe')))).toBeNull();
    expect(index.entryFor('no-existe')).toBeNull();
  });

  test('entries are frozen and the empty index is empty', () => {
    const index = parseWordPictureIndex(sample);
    expect(Object.isFrozen(index.entries)).toBe(true);
    expect(() => (index.entries as unknown[]).push(1)).toThrow(TypeError);
    expect(WordPictureIndex.empty.isEmpty).toBe(true);
    expect(WordPictureIndex.empty.length).toBe(0);
  });

  test('another version, a missing list, a bad entry and a duplicate word are refused', () => {
    expect(() => parseWordPictureIndex({ ...sample, v: 2 })).toThrow(/version 2, not 1/);
    expect(() => parseWordPictureIndex({ v: 1 })).toThrow(TypeError);
    expect(() => parseWordPictureIndex({ v: 1, palabras: 'x' })).toThrow(TypeError);
    expect(() => parseWordPictureIndex({ v: 1, palabras: ['x'] })).toThrow(TypeError);
    expect(() => parseWordPictureIndex(null)).toThrow(TypeError);
    expect(() => parseWordPictureIndex({ v: 1, palabras: [entry({}), entry({})] })).toThrow(
      /duplicate word "casa"/,
    );
  });

  test('the constructor refuses duplicate words', () => {
    const casa = parseWordPictureEntry(entry({}));
    expect(() => new WordPictureIndex([casa, casa])).toThrow(/Duplicate word picture entry/);
  });

  test('writes back the JSON the file has', () => {
    expect(wordPictureIndexToJson(parseWordPictureIndex(sample))).toEqual(sample);
    expect(wordPictureEntryToJson(parseWordPictureEntry(entry({})))).toEqual(entry({}));
  });
});

describe('an entry', () => {
  test.each([
    ['w', ''],
    ['w', '  '],
    ['w', 3],
    ['lugar', ''],
    ['lugar', null],
    ['picturable', 'yes'],
    ['picturable', null],
    ['img', 3],
    ['espera', ''],
    ['espera', 3],
  ])('refuses %s = %j', (key, value) => {
    expect(() => parseWordPictureEntry(entry({ [key]: value }))).toThrow(TypeError);
  });

  test('keeps an invalid image path but never shows it', () => {
    const bad = parseWordPictureEntry(entry({ img: 'img/s1-2.png' }));
    expect(bad.image).toBe('img/s1-2.png');
    expect(wordPictureHasPicture(bad)).toBe(false);
    expect(wordPictureEntryPath(bad)).toBeNull();
  });

  test('an unpicturable entry with a valid image has no picture', () => {
    const entryValue = parseWordPictureEntry(entry({ picturable: false }));
    expect(wordPictureHasPicture(entryValue)).toBe(false);
  });

  test('the path is trimmed', () => {
    expect(
      wordPictureEntryPath(parseWordPictureEntry(entry({ img: ' word_assets/casa.png ' }))),
    ).toBe('word_assets/casa.png');
  });
});

describe('isValidWordAssetPath', () => {
  test('accepts a lowercase slug and trims', () => {
    expect(isValidWordAssetPath('word_assets/casa.png')).toBe(true);
    expect(isValidWordAssetPath(' word_assets/casa.png ')).toBe(true);
    expect(isValidWordAssetPath('word_assets/a-b_c9.png')).toBe(true);
  });

  test.each([
    '',
    'word_assets/.png',
    'word_assets/Casa.png',
    'word_assets/casa.PNG',
    'word_assets/casa.jpg',
    'word_assets/casa.png?x=1',
    'word_assets/casa.png#x',
    'word_assets/a/b.png',
    'word_assets/../casa.png',
    'word_assets/%2e%2e.png',
    'word_assets\\casa.png',
    'img/s1-2.png',
    'libros/word_assets/casa.png',
    '/word_assets/casa.png',
    'word_assets/casa.png\nx',
    'word_assets/bebé.png',
  ])('rejects %j', (path) => {
    expect(isValidWordAssetPath(path)).toBe(false);
  });
});

describe('what a course gives', () => {
  const index = parseWordPictureIndex(sample);

  test('a catalog without the index gives the empty one and no picture', () => {
    const course = plainCourse();
    expect(supportsWordPictureCatalog(course)).toBe(false);
    expect(wordPictureIndexOf(course)).toBe(WordPictureIndex.empty);
    expect(wordPictureOf(course, 'casa')).toBeNull();
    expect(wordPicturePath(course, 'casa')).toBeNull();
  });

  test('a catalog with a parsed index (or null) supports the capability', () => {
    const course = plainCourse({ wordPictureIndex: index });
    expect(supportsWordPictureCatalog(course)).toBe(true);
    expect(supportsWordPictureCatalog(plainCourse({ wordPictureIndex: null }))).toBe(true);
    expect(wordPictureIndexOf(course)).toBe(index);
    expect(wordPictureOf(course, 'casa')?.word).toBe('casa');
    expect(wordPicturePath(course, 'casa')).toBe('word_assets/casa.png');
    expect(wordPicturePath(course, 'saludar')).toBeNull();
    expect(wordPicturePath(course, 'nada')).toBeNull();
    expect(wordPictureIndexOf(plainCourse({ wordPictureIndex: null }))).toBe(WordPictureIndex.empty);
  });

  test('the match is exact: no folding of accents or case', () => {
    const course = plainCourse({ wordPictureIndex: index });
    expect(wordPicturePath(course, 'bebé')).toBe('word_assets/bebe-accented.png');
    expect(wordPicturePath(course, 'bebe')).toBeNull();
    expect(wordPicturePath(course, 'Casa')).toBeNull();
  });

  test('raw JSON is not the capability but is read once per object', () => {
    const course = plainCourse({ wordPictureIndex: sample });
    expect(supportsWordPictureCatalog(course)).toBe(false);
    const first = wordPictureIndexOf(course);
    expect(first).toBeInstanceOf(WordPictureIndex);
    expect(first.length).toBe(5);
    expect(wordPictureIndexOf(plainCourse({ wordPictureIndex: sample }))).toBe(first);
    expect(wordPicturePath(course, 'casa')).toBe('word_assets/casa.png');
  });

  test('raw JSON that cannot be read gives the empty index, also when asked again', () => {
    const broken = { v: 9, palabras: [] };
    const course = plainCourse({ wordPictureIndex: broken });
    expect(wordPictureIndexOf(course)).toBe(WordPictureIndex.empty);
    expect(wordPictureIndexOf(course)).toBe(WordPictureIndex.empty);
    for (const junk of [3, 'x', true, undefined, [], [1]]) {
      expect(wordPictureIndexOf(plainCourse({ wordPictureIndex: junk }))).toBe(
        WordPictureIndex.empty,
      );
    }
  });
});
