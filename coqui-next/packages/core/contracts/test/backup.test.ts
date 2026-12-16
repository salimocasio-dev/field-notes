// Port of progress_backup_test.dart, plus the version 1 envelope against the file
// `makeFile` wrote in tools/parity/fixtures/v1/progress_backup.json.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';
import {
  BACKUP_EXCLUDED_KEYS,
  BACKUP_FILE_REASONS,
  BACKUP_FORMAT,
  BACKUP_KEY_PREFIX,
  BACKUP_VERSION,
  BackupFileError,
  backupFileName,
  BOOK_DB_NAME,
  BOOK_DB_STORE,
  BOOK_DB_VERSION,
  BOOK_FOLDER_NAME,
  type BookFileStore,
  BookStorageFullError,
  isBackupKey,
  type KeyValueStore,
  languageProgressKey,
  listBookIds,
  listKeys,
  parseProgressBackupEnvelope,
  parseTownSave,
  parseWordRecord,
  type ProgressBackupFileV1,
  SHARED_PROGRESS_KEY,
  supportsBookIdListing,
  supportsKeyListing,
  townSaveKey,
  townSaveToJson,
  UnsupportedCapabilityError,
  wordRecordToJson,
} from '../src/index';

// progress_backup.json in tools/parity/fixtures/v1/digests.json
const FIXTURE_DIGEST = 'a086b04b837c13e8cc90f53e9ed5d9265c8740fce5286769026a8373aa0a76e1';

interface Fixture {
  readonly scenarios: readonly {
    readonly steps: readonly {
      readonly operation: string;
      readonly expected: { readonly file?: ProgressBackupFileV1 };
    }[];
  }[];
}

const bytes = readFileSync(new URL('./fixtures/parity-v1/progress_backup.json', import.meta.url));

function madeFile(): ProgressBackupFileV1 {
  const fixture = JSON.parse(bytes.toString('utf8')) as Fixture;
  const file = fixture.scenarios
    .flatMap((scenario) => scenario.steps)
    .find((step) => step.operation === 'makeFile')?.expected.file;
  if (file === undefined) throw new Error('the fixture has no makeFile output');
  return file;
}

describe('the version 1 envelope', () => {
  const file = madeFile();

  test('the fixture copy is byte for byte', () => {
    expect(createHash('sha256').update(bytes).digest('hex')).toBe(FIXTURE_DIGEST);
  });

  test('accepts the file makeFile wrote, unchanged', () => {
    const parsed = parseProgressBackupEnvelope(file);
    expect(parsed).toEqual(file);
    expect(Object.keys(file)).toEqual(['format', 'version', 'made', 'build', 'keys', 'books']);
    for (const key of Object.keys(file.keys)) expect(isBackupKey(key)).toBe(true);
    expect(file.keys).toHaveProperty([SHARED_PROGRESS_KEY]);
    expect(file.keys).toHaveProperty([languageProgressKey('es')]);
    expect(file.keys).toHaveProperty([townSaveKey('es')]);
  });

  test('the saved words and Town save in it parse and write back the same', () => {
    for (const code of ['es', 'fr']) {
      const stored = JSON.parse(file.keys[languageProgressKey(code)] ?? '') as {
        palabras: Record<string, unknown>;
      };
      for (const value of Object.values(stored.palabras)) {
        expect(wordRecordToJson(parseWordRecord(value))).toEqual(value);
      }
    }
    const save = JSON.parse(file.keys[townSaveKey('es')] ?? '') as unknown;
    expect(townSaveToJson(parseTownSave(save))).toEqual(save);
  });

  test.each<[string, unknown, string]>([
    ['text', 'backup', 'notBackup'],
    ['a list', [], 'notBackup'],
    ['another format', { ...file, format: 'other' }, 'notBackup'],
    ['no version', { ...file, version: undefined }, 'damaged'],
    ['version 0', { ...file, version: 0 }, 'damaged'],
    ['a text version', { ...file, version: '1' }, 'damaged'],
    ['version 2', { ...file, version: 2, made: 'x' }, 'newerVersion'],
    ['a bad date', { ...file, made: 'yesterday' }, 'damaged'],
    ['no build', { ...file, build: null }, 'damaged'],
    ['keys as a list', { ...file, keys: [] }, 'damaged'],
    ['a foreign key', { ...file, keys: { other: '1' } }, 'damaged'],
    ['an excluded key', { ...file, keys: { 'coqui.palabras.v1': '{}' } }, 'damaged'],
    ['a value that is not text', { ...file, keys: { [SHARED_PROGRESS_KEY]: {} } }, 'damaged'],
    ['no books', { ...file, books: undefined }, 'damaged'],
    ['an empty book id', { ...file, books: { '': 'x' } }, 'damaged'],
    ['a book that is not text', { ...file, books: { a: 1 } }, 'damaged'],
  ])('refuses %s', (_, json, reason) => {
    expect(parseProgressBackupEnvelope(json)).toBe(reason);
  });
});

test('constants', () => {
  expect(BACKUP_FORMAT).toBe('coqui-progress');
  expect(BACKUP_VERSION).toBe(1);
  expect(BACKUP_KEY_PREFIX).toBe('coqui.');
  expect(BACKUP_EXCLUDED_KEYS).toEqual(['coqui.palabras.v1', 'coqui.hablaprueba.run']);
  expect([BOOK_DB_NAME, BOOK_DB_VERSION, BOOK_DB_STORE, BOOK_FOLDER_NAME]).toEqual([
    'coqui_books',
    1,
    'books',
    'coqui_books',
  ]);
  expect(BACKUP_FILE_REASONS).toEqual(['notBackup', 'newerVersion', 'damaged', 'writeFailed']);
});

test('isBackupKey', () => {
  for (const key of [
    'coqui.shared.v1',
    'coqui.es.palabras.v1',
    'coqui.town_es.town_save',
    'coqui.biblioteca.body:abc',
  ]) {
    expect(isBackupKey(key), key).toBe(true);
  }
  for (const key of [
    'coqui.palabras.v1',
    'coqui.hablaprueba.run',
    'other.key',
    'coquiX',
    '',
    'Coqui.shared.v1',
  ]) {
    expect(isBackupKey(key), key).toBe(false);
  }
});

test('languageProgressKey refuses a code with a dot or a space', () => {
  for (const code of ['', 'e.s', 'e s']) {
    expect(() => languageProgressKey(code)).toThrow(TypeError);
  }
});

test('backupFileName', () => {
  expect(backupFileName({ year: 2026, month: 12, day: 8 })).toBe('coqui-progress-2026-12-08.json');
  expect(backupFileName({ year: 2027, month: 1, day: 5 })).toBe('coqui-progress-2027-01-05.json');
});

test('listing keys needs the capability', () => {
  const plain: KeyValueStore = { read: () => null, write: () => Promise.resolve() };
  expect(supportsKeyListing(plain)).toBe(false);
  expect(() => listKeys(plain)).toThrow(UnsupportedCapabilityError);
  const listable = { ...plain, keys: () => ['a', 'b'] };
  expect(supportsKeyListing(listable)).toBe(true);
  expect([...listKeys(listable)]).toEqual(['a', 'b']);
});

test('listing book ids needs the capability', async () => {
  const plain: BookFileStore = {
    writeBook: () => Promise.resolve(),
    readBook: () => Promise.resolve(null),
    deleteBook: () => Promise.resolve(),
  };
  expect(supportsBookIdListing(plain)).toBe(false);
  await expect(listBookIds(plain)).rejects.toThrow(UnsupportedCapabilityError);
  const listable = { ...plain, bookIds: () => Promise.resolve(['x', 'y']) };
  expect(await listBookIds(listable)).toEqual(['x', 'y']);
});

test('errors carry their reason and detail', () => {
  const error = new BackupFileError('writeFailed', 'k');
  expect(error).toBeInstanceOf(Error);
  expect([error.reason, error.detail, error.message]).toEqual(['writeFailed', 'k', 'writeFailed (k)']);
  expect(new BackupFileError('damaged').detail).toBeNull();
  const full = new BookStorageFullError('b1', 'quota');
  expect([full.id, full.detail, full.name]).toEqual(['b1', 'quota', 'BookStorageFullError']);
});
