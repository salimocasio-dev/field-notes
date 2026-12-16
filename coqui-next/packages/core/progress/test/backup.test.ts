import { expect, test, vi } from 'vitest';
import {
  BACKUP_FORMAT,
  BackupFileError,
  LEGACY_PALABRAS_KEY,
  LIBRARY_TEXTS_KEY,
  SHARED_PROGRESS_KEY,
  VIDEO_SAVED_KEY,
  VOICE_TEST_RUN_KEY,
  languageProgressKey,
} from '@coqui/contracts';
import type { AppProgressBackupOptions } from '../src/index';
import { Books, Keys, backup, snapshot } from './fakes';

const valid = {
  format: BACKUP_FORMAT,
  version: 1,
  made: '2026-11-20T07:00:00-05:00',
  build: 'test',
  keys: {},
  books: {},
};
const file = (overrides: Readonly<Record<string, unknown>> = {}) =>
  JSON.stringify({ ...valid, ...overrides });

function deferredWrite() {
  let resolve!: () => void;
  const promise = new Promise<void>((accept) => {
    resolve = accept;
  });
  return { promise, resolve };
}

function watchDirectStores() {
  const keys = new Keys({ 'coqui.old': 'old' });
  const books = new Books({ old: 'old book' });
  const calls = [
    vi.spyOn(keys, 'keys'),
    vi.spyOn(keys, 'read'),
    vi.spyOn(keys, 'write'),
    vi.spyOn(keys, 'delete'),
    vi.spyOn(books, 'bookIds'),
    vi.spyOn(books, 'readBook'),
    vi.spyOn(books, 'writeBook'),
    vi.spyOn(books, 'deleteBook'),
  ];
  return { keys, books, calls };
}

const storageOperations = [
  ['restore', 'replaceAll'],
  ['eraseAll', 'eraseAll'],
] as const;

test('make flushes before reading, keeps sorted raw values and skips diagnostics and the legacy copy', async () => {
  const keys = new Keys({
    'coqui.zz': ' "raw" ',
    [VOICE_TEST_RUN_KEY]: 'private',
    [LEGACY_PALABRAS_KEY]: '{}',
    unrelated: 'keep',
  });
  const books = new Books({ '2': 'two', '10': 'ten', ['__proto__']: 'raw\nbook' });
  const flush = vi.fn(async () => {
    await keys.write('coqui.aa', 'one');
  });
  const data = await backup({ keys, books, flush }).makeFile();
  expect(data).toBe(
    '{"format":"coqui-progress","version":1,"made":"2026-11-20T07:00:00-05:00","build":"test",' +
      '"keys":{"coqui.aa":"one","coqui.zz":" \\"raw\\" "},"books":{"10":"ten","2":"two","__proto__":"raw\\nbook"}}',
  );
  expect(flush).toHaveBeenCalledTimes(1);
});

test.each([
  ['2020-01-42', '2020-02-11T05:00:00.000Z'],
  ['2020-03-08 04:30:01,123456', '2020-03-08T08:30:01.123Z'],
  ['2020-01-01 00:00+01:30', '2019-12-31T22:30:00.000Z'],
  ['20201231T259999z', '2021-01-01T02:40:39.000Z'],
  ['0099-01-02Z', null],
  ['0099-01-02T00Z', '0099-01-02T00:00:00.000Z'],
  ['+275760-09-13T01+01', '+275760-09-13T00:00:00.000Z'],
  ['-271821-04-19T23-01', '-271821-04-20T00:00:00.000Z'],
  ['+275760-09-13T00:00:00.001Z', null],
  ['+275760-09-13T00:00:00.000001Z', null],
  ['1969-12-31T23:59:59.999999Z', '1969-12-31T23:59:59.999Z'],
  ['-271821-04-19T23:59:59.999Z', null],
  ['+999999-01-01T00:00:00Z', null],
  ['2020-01-01T00:00:00Z\n', null],
] as const)('normalizes the Dart timestamp %s with range validation', (made, expected) => {
  const codec = backup();
  if (expected === null)
    expect(() => codec.inspect(file({ made }))).toThrow(new BackupFileError('damaged', 'made'));
  else expect(new Date(codec.inspect(file({ made })).made).toISOString()).toBe(expected);
});

test('inspect counts saved shelf IDs, shared study time and own language keys', () => {
  const keys = {
    [languageProgressKey('__proto__')]: '{"palabras":{"a":{"w":"a"}}}',
    [SHARED_PROGRESS_KEY]: '{"dias":{"2026-11-20":1},"minutos":21.9}',
    [LIBRARY_TEXTS_KEY]: '[{"id":"one"},{"id":""},{},{"id":"two"}]',
    [VIDEO_SAVED_KEY]: '[{"id":"one"},{"id":"two","kind":"playlist"},{"id":2}]',
  };
  const summary = backup().inspect(file({ keys, books: { body: 'ignored in shelf count' } }));
  expect(summary).toMatchObject({
    streakDays: 1,
    totalMinutes: 21,
    bookCount: 2,
    savedVideoCount: 1,
  });
  expect(Object.hasOwn(summary.wordsByLanguage, '__proto__')).toBe(true);
  expect(summary.wordsByLanguage['__proto__']).toBe(1);
});

test.each([
  ['!', 'notBackup'],
  [file({ format: 'other' }), 'notBackup'],
  [file({ version: 2 }), 'newerVersion'],
  [file({ version: 0 }), 'damaged'],
  [file({ build: 6 }), 'damaged'],
  [file({ keys: { [VOICE_TEST_RUN_KEY]: 'private' } }), 'damaged'],
  [file({ keys: { [LEGACY_PALABRAS_KEY]: '{}' } }), 'damaged'],
  [file({ keys: { 'coqui.key': 7 } }), 'damaged'],
  [file({ keys: { [SHARED_PROGRESS_KEY]: '{"minutosDia":{"2026-11-20":"bad"}}' } }), 'damaged'],
  [file({ keys: { [SHARED_PROGRESS_KEY]: '{"idiomas":["es",null]}' } }), 'damaged'],
  [file({ keys: { [SHARED_PROGRESS_KEY]: '{"idioma":"fr x"}' } }), 'damaged'],
  [file({ keys: { 'coqui.es.palabras.v1': '{"palabras":{"bad":{}}}' } }), 'damaged'],
  [file({ keys: { 'coqui.town_es.town_save': '[]' } }), 'damaged'],
  [file({ keys: { 'coqui.town_es.town_save': '{"schemaVersion":9}' } }), 'damaged'],
  [file({ books: { '': 'invalid' } }), 'damaged'],
] as const)('rejects a %s payload before flushing or changing storage', async (raw, reason) => {
  const keys = new Keys({ 'coqui.keep': 'only' });
  const flush = vi.fn(() => Promise.resolve());
  const codec = backup({ keys, flush });
  await expect(codec.restore(raw)).rejects.toMatchObject({ reason });
  expect(flush).not.toHaveBeenCalled();
  expect(keys.keys()).toEqual(['coqui.keep']);
});

test.each(storageOperations)('%s awaits flush and the storage write before notifying', async (operation, method) => {
  type Storage = NonNullable<AppProgressBackupOptions['storage']>;
  const pendingFlush = deferredWrite();
  const pendingWrite = deferredWrite();
  const flush = vi.fn(() => pendingFlush.promise);
  const storage = {
    replaceAll: vi.fn<Storage['replaceAll']>(() => pendingWrite.promise),
    eraseAll: vi.fn(() => pendingWrite.promise),
  };
  const onRestored = vi.fn();
  const onErased = vi.fn();
  const { keys, books, calls } = watchDirectStores();
  const codec = backup({ keys, books, flush, storage, onRestored, onErased });
  const payload = { keys: { 'coqui.key': ' raw ' }, books: { ['__proto__']: 'raw\nbook' } };

  const result = codec[operation](file(payload));
  expect(flush).toHaveBeenCalledTimes(1);
  expect(storage[method]).not.toHaveBeenCalled();
  pendingFlush.resolve();
  await pendingFlush.promise;

  if (method === 'replaceAll') {
    expect(storage.replaceAll).toHaveBeenCalledExactlyOnceWith(payload);
    expect(Object.hasOwn(storage.replaceAll.mock.calls[0]?.[0].books ?? {}, '__proto__')).toBe(true);
    expect(storage.eraseAll).not.toHaveBeenCalled();
  } else {
    expect(storage.eraseAll).toHaveBeenCalledExactlyOnceWith();
    expect(storage.replaceAll).not.toHaveBeenCalled();
  }
  expect(storage[method].mock.contexts[0]).toBe(storage);
  expect(onRestored).not.toHaveBeenCalled();
  expect(onErased).not.toHaveBeenCalled();
  pendingWrite.resolve();
  await result;

  expect(onRestored).toHaveBeenCalledTimes(operation === 'restore' ? 1 : 0);
  expect(onErased).toHaveBeenCalledTimes(operation === 'eraseAll' ? 1 : 0);
  for (const call of calls) expect(call).not.toHaveBeenCalled();
});

test('invalid restore stops before flush, storage, and callbacks', async () => {
  const flush = vi.fn(() => Promise.resolve());
  const storage = { replaceAll: vi.fn(), eraseAll: vi.fn() };
  const onRestored = vi.fn();
  const onErased = vi.fn();
  const { keys, books, calls } = watchDirectStores();
  const codec = backup({ keys, books, flush, storage, onRestored, onErased });

  await expect(codec.restore(file({ books: { '': 'invalid' } }))).rejects.toMatchObject({
    reason: 'damaged',
  });
  for (const call of [flush, storage.replaceAll, storage.eraseAll, onRestored, onErased, ...calls]) {
    expect(call).not.toHaveBeenCalled();
  }
});

test.each(storageOperations)('%s maps thrown and rejected storage writes without callbacks or direct writes', async (operation, method) => {
  const error = new Error('storage failed');
  const storage = {
    replaceAll: vi.fn(() => Promise.resolve()),
    eraseAll: vi.fn(() => Promise.resolve()),
  };
  const onRestored = vi.fn();
  const onErased = vi.fn();
  const { keys, books, calls } = watchDirectStores();
  const codec = backup({ keys, books, storage, onRestored, onErased });
  storage[method].mockImplementationOnce(() => {
    throw error;
  });
  storage[method].mockRejectedValueOnce(error);

  const expected = { reason: 'writeFailed', detail: String(error) };
  const thrown = codec[operation](file());
  await expect(thrown).rejects.toBeInstanceOf(BackupFileError);
  await expect(thrown).rejects.toMatchObject(expected);
  const rejected = codec[operation](file());
  await expect(rejected).rejects.toBeInstanceOf(BackupFileError);
  await expect(rejected).rejects.toMatchObject(expected);
  expect(storage[method]).toHaveBeenCalledTimes(2);
  for (const call of [onRestored, onErased, ...calls]) expect(call).not.toHaveBeenCalled();
});

test.each(storageOperations)('%s propagates a flush rejection before storage runs', async (operation) => {
  const error = new Error('flush failed');
  const storage = { replaceAll: vi.fn(), eraseAll: vi.fn() };
  const onRestored = vi.fn();
  const onErased = vi.fn();
  const { keys, books, calls } = watchDirectStores();
  const codec = backup({
    keys,
    books,
    storage,
    onRestored,
    onErased,
    flush: () => Promise.reject(error),
  });

  await expect(codec[operation](file())).rejects.toBe(error);
  for (const call of [storage.replaceAll, storage.eraseAll, onRestored, onErased, ...calls]) {
    expect(call).not.toHaveBeenCalled();
  }
});

test('restore and erase use the direct stores when storage is omitted', async () => {
  const keys = new Keys({ 'coqui.old': 'old', [VOICE_TEST_RUN_KEY]: 'private', other: 'retain' });
  const books = new Books({ old: 'old book' });
  const onRestored = vi.fn();
  const onErased = vi.fn();
  const codec = backup({ keys, books, onRestored, onErased });

  await codec.restore(file({ keys: { 'coqui.new': 'new' }, books: { new: 'new book' } }));
  expect(snapshot(keys, books)).toEqual({
    keys: { 'coqui.new': 'new', [VOICE_TEST_RUN_KEY]: 'private', other: 'retain' },
    books: { new: 'new book' },
  });
  expect(onRestored).toHaveBeenCalledTimes(1);

  await codec.eraseAll();
  expect(snapshot(keys, books)).toEqual({ keys: { other: 'retain' }, books: {} });
  expect(onErased).toHaveBeenCalledTimes(1);
});

test('restore detects missing key readback and rolls back old books, values and legacy Spanish before retry', async () => {
  const keys = new Keys({
    [LEGACY_PALABRAS_KEY]: 'legacy',
    [VOICE_TEST_RUN_KEY]: 'private',
    'coqui.old': 'old',
    other: 'retain',
  });
  const books = new Books({ old: 'old book' });
  const original = snapshot(keys, books);
  const onRestored = vi.fn();
  const codec = backup({ keys, books, onRestored });
  const raw = file({ keys: { 'coqui.a': 'a', 'coqui.b': 'b' }, books: { new: 'new book' } });
  keys.skipWriteOnceOn = 'coqui.b';
  await expect(codec.restore(raw)).rejects.toMatchObject({ reason: 'writeFailed' });
  expect(snapshot(keys, books)).toEqual(original);
  expect(onRestored).not.toHaveBeenCalled();
  await codec.restore(raw);
  expect(snapshot(keys, books)).toEqual({
    keys: { [VOICE_TEST_RUN_KEY]: 'private', other: 'retain', 'coqui.a': 'a', 'coqui.b': 'b' },
    books: { new: 'new book' },
  });
  expect(onRestored).toHaveBeenCalledTimes(1);
});

test('refuses an incomplete book snapshot and erases all coqui keys only after flushing', async () => {
  const keys = new Keys({
    [LEGACY_PALABRAS_KEY]: 'legacy',
    [VOICE_TEST_RUN_KEY]: 'private',
    other: 'retain',
  });
  const books = new Books({ old: 'old book' });
  const onErased = vi.fn();
  const flush = vi.fn(() => Promise.resolve());
  const codec = backup({ keys, books, flush, onErased });
  const read = vi.spyOn(books, 'readBook').mockResolvedValue(null);
  await expect(codec.makeFile()).rejects.toThrow('Book old is listed but has no body.');
  await expect(codec.restore(file())).rejects.toMatchObject({ reason: 'writeFailed' });
  expect(keys.read(LEGACY_PALABRAS_KEY)).toBe('legacy');
  read.mockRestore();
  await codec.eraseAll();
  expect(snapshot(keys, books)).toEqual({ keys: { other: 'retain' }, books: {} });
  expect(onErased).toHaveBeenCalledTimes(1);
  expect(flush).toHaveBeenCalledTimes(3);
});
