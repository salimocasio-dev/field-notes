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
