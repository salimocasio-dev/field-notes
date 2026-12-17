import { BackupFileError, languageProgressKey, parseTownSave, SHARED_PROGRESS_KEY } from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { FakeClock } from '@coqui/testing';
import { expect, test } from 'vitest';
import { backupHarness, recordsOf } from './backup.ts';
import { failureFixture, flutterFile } from './fixture.ts';

const time = Date.parse(flutterFile.made);
const raw = JSON.stringify(flutterFile);
const exactRecords = { keys: flutterFile.keys, books: flutterFile.books };

test('TS restore and fresh export preserve every Dart fixture record and book body', async () => {
  const { backup, keys, snapshot } = backupHarness({ keys: {}, books: {} }, time);
  expect(backup.inspect(raw)).toEqual({
    made: time,
    build: flutterFile.build,
    wordsByLanguage: { es: 1, fr: 1 },
    streakDays: 1,
    totalMinutes: 17,
    bookCount: 2,
    savedVideoCount: 0,
  });
  await backup.restore(raw);
  expect(snapshot()).toEqual(exactRecords);
  for (const [language, word] of [['es', 'pan'], ['fr', 'pain']] as const) {
    const store = new PalabrasStore({
      read: () => keys.read(languageProgressKey(language)),
      write: () => Promise.reject(new Error('read-only verification')),
    }, new FakeClock(time));
    try {
      expect(Array.from(store.words, (record) => record.w)).toEqual([word]);
    } finally {
      store.dispose();
    }
  }
  expect(JSON.parse(keys.read(SHARED_PROGRESS_KEY) ?? '')).toMatchObject({
    minutos: 17.5, idioma: 'fr', idiomas: ['es', 'fr'],
  });
  expect(parseTownSave(JSON.parse(keys.read('coqui.town_es.town_save') ?? ''))).toMatchObject({
    currentRoomId: 'home_room', money: 20, townDay: 1,
  });
  const exported = await backup.makeFile();
  expect(recordsOf(exported)).toEqual(exactRecords);
  expect(backup.inspect(exported)).toMatchObject({ made: time, build: 'acceptance-ts' });
});

test('a failed second book write rolls back every key and book, then a retry replaces them', async () => {
  const { backup, books, snapshot, callbacks } = backupHarness(failureFixture.initialDestination, time);
  books.failOnceOn = failureFixture.failOnceOnBookWrite;
  await expect(backup.restore(raw)).rejects.toMatchObject({ reason: 'writeFailed' });
  expect(books.writes).toEqual(['sample-1', 'sample-2', 'original']);
  expect(snapshot()).toEqual(failureFixture.initialDestination);
  expect(callbacks).toEqual(['flush']);
  await backup.restore(raw);
  expect(snapshot()).toEqual({
    keys: { ...flutterFile.keys, 'unrelated.setting': 'keep' },
    books: flutterFile.books,
  });
  expect(callbacks).toEqual(['flush', 'flush', 'restored']);
});

test('backup validation rejects an unreadable Town record before any write or flush', async () => {
  const { backup, books, snapshot, callbacks } = backupHarness(failureFixture.initialDestination, time);
  const damaged = { ...flutterFile, keys: { ...flutterFile.keys, 'coqui.town_es.town_save': '{}' } };
  await expect(backup.restore(JSON.stringify(damaged))).rejects.toBeInstanceOf(BackupFileError);
  expect(books.writes).toEqual([]);
  expect(callbacks).toEqual([]);
  expect(snapshot()).toEqual(failureFixture.initialDestination);
});
