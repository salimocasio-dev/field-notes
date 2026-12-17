import { expect, test, vi } from 'vitest';
import {
  BACKUP_FORMAT,
  BackupFileError,
  LEGACY_PALABRAS_KEY,
  LIBRARY_TEXTS_KEY,
  SHARED_PROGRESS_KEY,
  VIDEO_SAVED_KEY,
  VOICE_TEST_RUN_KEY,
  makeCharacterAppearance,
  languageProgressKey,
} from '@coqui/contracts';
import { PalabrasStore, type AppProgressBackupOptions } from '../src/index';
import { Books, FakeClock, Keys, backup, snapshot } from './fakes';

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
const townKey = 'coqui.town_es.town_save';
const town = (lastRealDayUtc: string) => JSON.stringify({
  timeBlock: 'morning',
  currentBuildingId: 'home',
  appearance: makeCharacterAppearance({
    bodyId: 'default',
    skinToneId: 'default',
    hairId: 'default',
    hairColorId: 'default',
    accentColorId: 'default',
  }),
  lastRealDayUtc,
});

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
    [languageProgressKey('__proto__')]: '{"palabras":{"a":{"w":"a","ear":{},"mouth":{}}}}',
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

test.each(['2026-02-29', '2026-04-31', '2026-01-01\n', '2026-1-01'])(
  'rejects Town calendar day %j before flush or replacement',
  async (day) => {
    const flush = vi.fn(() => Promise.resolve());
    const { keys, books, calls } = watchDirectStores();
    const codec = backup({ keys, books, flush });
    const text = file({ keys: { [townKey]: town(day) } });
    expect(() => codec.inspect(text)).toThrow(townKey);
    await expect(codec.restore(text)).rejects.toMatchObject({ reason: 'damaged' });
    for (const call of [flush, ...calls]) expect(call).not.toHaveBeenCalled();
  },
);

test.each(['2024-02-29', '0000-01-01', '0099-12-31'])('accepts valid UTC day %s', (day) => {
  expect(() => backup().inspect(file({ keys: { [townKey]: town(day) } }))).not.toThrow();
});

test.each([
  { w: 'casa', mouth: {} },
  { w: 'casa', ear: {} },
  { w: 'casa', ear: [], mouth: {} },
  { w: 'casa', ear: {}, mouth: {}, read: { aciertos: 'bad' } },
  { w: 'casa', ear: {}, mouth: {}, read: 3 },
])('rejects an unreadable word in an unopened language while standalone import stays loose', async (word) => {
  const language = languageProgressKey('fr');
  const value = JSON.stringify({ palabras: { casa: word } });
  const flush = vi.fn(() => Promise.resolve());
  const codec = backup({ flush });
  const text = file({ keys: { [language]: value } });
  expect(() => codec.inspect(text)).toThrow(language);
  await expect(codec.restore(text)).rejects.toMatchObject({ reason: 'damaged' });
  expect(flush).not.toHaveBeenCalled();
  const standalone = new PalabrasStore(new Keys(), new FakeClock());
  expect(() => { standalone.import(value); }).not.toThrow();
});

test('exports unreadable Town bytes in the first free slot and keeps identical copies only once', async () => {
  const unreadable = town('2026-04-31');
  const otherTown = 'coqui.town_fr.town_save';
  const emptyTown = 'coqui.town_it.town_save';
  const keys = new Keys({
    [townKey]: unreadable,
    [`${townKey}_unreadable`]: 'older town bytes',
    [`${townKey}_unreadable_2`]: '',
    [otherTown]: ' `bad raw text`\n',
    [`${otherTown}_unreadable_3`]: ' `bad raw text`\n',
    [emptyTown]: '',
    [languageProgressKey('es')]: '',
    [SHARED_PROGRESS_KEY]: '',
    'coqui.feature.marker': '',
    'coqui.town_pt.town_save': town('2024-02-29'),
  });
  const codec = backup({ keys });
  const text = await codec.makeFile();
  expect(JSON.parse(text)).toMatchObject({
    keys: {
      [`${townKey}_unreadable`]: 'older town bytes',
      [`${townKey}_unreadable_2`]: '',
      [`${townKey}_unreadable_3`]: unreadable,
      [`${otherTown}_unreadable_3`]: ' `bad raw text`\n',
      'coqui.feature.marker': '',
      'coqui.town_pt.town_save': town('2024-02-29'),
    },
  });
  expect(Object.keys((JSON.parse(text) as typeof valid).keys)).toHaveLength(6);
  expect(() => codec.inspect(text)).not.toThrow();
  expect(keys.read(townKey)).toBe(unreadable);
  expect(keys.read(`${townKey}_unreadable_3`)).toBeNull();
});

test.each([languageProgressKey('fr'), SHARED_PROGRESS_KEY])(
  'names damaged stored record %s when self-inspection refuses an export',
  async (key) => {
    const keys = new Keys({ [key]: '{broken record' });
    const exporting = backup({ keys }).makeFile();
    await expect(exporting).rejects.toThrow('the backup could not be opened again');
    await expect(exporting).rejects.toThrow(key);
  },
);

test('export uses the supplied snapshot after flush, with its receiver and without direct reads', async () => {
  const { keys, books, calls } = watchDirectStores();
  const flush = vi.fn(() => Promise.resolve());
  const topLevelSnapshot = vi.fn();
  const storage = {
    marker: 'snapshot',
    snapshot: vi.fn(function (this: { marker: string }) {
      expect(flush).toHaveBeenCalledOnce();
      expect(this.marker).toBe('snapshot');
      return Promise.resolve({
        keys: { 'coqui.z': 'last', outside: 'skip', 'coqui.a': 'first', [LEGACY_PALABRAS_KEY]: '{}' },
        books: { 2: 'two', 10: 'ten' },
      });
    }),
    replaceAll: vi.fn(),
    eraseAll: vi.fn(),
  };
  const options = { keys, books, flush, storage, snapshot: topLevelSnapshot };
  const text = await backup(options).makeFile();
  expect(text).toContain('"keys":{"coqui.a":"first","coqui.z":"last"},"books":{"10":"ten","2":"two"}');
  expect(storage.snapshot).toHaveBeenCalledOnce();
  expect(topLevelSnapshot).not.toHaveBeenCalled();
  for (const call of calls) expect(call).not.toHaveBeenCalled();
});

test.each(['present', 'unreadable'])('export propagates a %s journal refusal from the supplied lock', async (state) => {
  const { keys, books, calls } = watchDirectStores();
  const refusal = new Error(`restore journal is ${state}`);
  const enter = vi.fn();
  let locked = false;
  const lock = async <T>(action: () => Promise<T>): Promise<T> => {
    enter();
    locked = true;
    try {
      return await action();
    } finally {
      locked = false;
    }
  };
  const journal = vi.fn(() => {
    expect(locked).toBe(true);
    return state === 'unreadable' ? Promise.reject(refusal) : Promise.resolve('journal bytes');
  });
  const capture = vi.fn(() => ({ keys: {}, books: {} }));
  const storage = {
    snapshot: () => lock(async () => {
      if (await journal()) throw refusal;
      return capture();
    }),
    replaceAll: vi.fn(),
    eraseAll: vi.fn(),
  };
  await expect(backup({ keys, books, storage }).makeFile()).rejects.toBe(refusal);
  expect(enter).toHaveBeenCalledOnce();
  expect(journal).toHaveBeenCalledOnce();
  expect(capture).not.toHaveBeenCalled();
  for (const call of calls) expect(call).not.toHaveBeenCalled();
});

test('export keeps the pre-captured read-only view when there is only a top-level snapshot', async () => {
  const keys = new Keys({ 'coqui.live': 'earlier' });
  const options = {
    keys,
    storage: { replaceAll: vi.fn(), eraseAll: vi.fn() },
    snapshot: vi.fn(),
    flush: () => keys.write('coqui.live', 'overlay'),
  };
  const text = await backup(options).makeFile();
  expect(JSON.parse(text)).toMatchObject({ keys: { 'coqui.live': 'overlay' } });
  expect(options.snapshot).not.toHaveBeenCalled();
});

test.each(storageOperations)('a provider without snapshot waits for book capture before %s', async (operation, method) => {
  const keys = new Keys({ 'coqui.progress': 'before' });
  const books = new Books({ body: 'before' });
  const reading = deferredWrite();
  const release = deferredWrite();
  const original = books.readBook.bind(books);
  vi.spyOn(books, 'readBook').mockImplementationOnce(async (id) => {
    reading.resolve();
    await release.promise;
    return original(id);
  });
  const storage = {
    replaceAll: vi.fn(async () => {
      await keys.write('coqui.progress', 'after');
      await books.writeBook('body', 'after');
    }),
    eraseAll: vi.fn(async () => {
      await keys.delete('coqui.progress');
      await books.deleteBook('body');
    }),
  };
  const exporting = backup({ keys, books, storage }).makeFile();
  await reading.promise;
  const replacing = backup({ keys, books, storage })[operation](file({
    keys: { 'coqui.progress': 'after' }, books: { body: 'after' },
  }));
  await Promise.resolve();
  expect(storage[method]).not.toHaveBeenCalled();
  release.resolve();
  expect(JSON.parse(await exporting)).toMatchObject({
    keys: { 'coqui.progress': 'before' }, books: { body: 'before' },
  });
  await replacing;
  expect(storage[method]).toHaveBeenCalledOnce();
});

test.each(storageOperations)('direct capture holds the same KV queue as %s on another instance', async (operation) => {
  const keys = new Keys({ 'coqui.old': 'old' });
  const books = new Books({ old: 'old book' });
  const deleteKey = vi.spyOn(keys, 'delete');
  const deleteBook = vi.spyOn(books, 'deleteBook');
  const reading = deferredWrite();
  const release = deferredWrite();
  const original = books.readBook.bind(books);
  vi.spyOn(books, 'readBook').mockImplementationOnce(async (id) => {
    reading.resolve();
    await release.promise;
    return original(id);
  });
  const source = backup({ keys, books });
  const flush = vi.fn(() => Promise.resolve());
  const destination = backup({ keys, books, flush });
  const exporting = source.makeFile();
  await reading.promise;
  const replacing = destination[operation](file({ keys: { 'coqui.new': 'new' } }));
  expect(flush).toHaveBeenCalledOnce();
  await Promise.resolve();
  expect(deleteKey).not.toHaveBeenCalled();
  expect(deleteBook).not.toHaveBeenCalled();
  release.resolve();
  expect(JSON.parse(await exporting)).toMatchObject({
    keys: { 'coqui.old': 'old' },
    books: { old: 'old book' },
  });
  await replacing;
  expect(keys.read('coqui.old')).toBeNull();
  expect(keys.read('coqui.new')).toBe(operation === 'restore' ? 'new' : null);
});
