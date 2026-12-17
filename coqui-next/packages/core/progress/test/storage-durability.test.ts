import { expect, test, vi } from 'vitest';
import {
  BACKUP_FORMAT,
  LEGACY_PALABRAS_KEY,
  SHARED_PROGRESS_KEY,
  SPANISH,
  languageProgressKey,
} from '@coqui/contracts';
import { PalabrasStore, ProgressStores } from '../src/index';
import { drainProgressWrites, readProgress, safeWrite } from '../src/progress-storage';
import { Books, FakeClock, Keys, backup } from './fakes';

const es = languageProgressKey(SPANISH.code);
const legacy = ' { "palabras": {"pan":{"w":"pan","ear":{},"mouth":{}}}, "minutos":21 } ';

function barrier() {
  let release!: () => void;
  const promise = new Promise<void>((resolve) => { release = resolve; });
  return { promise, release };
}

const openers = [
  ['collection', (keys: Keys) => {
    const stores = new ProgressStores(keys, new FakeClock());
    return {
      migration: stores.migration,
      drain: () => stores.flush(),
      hasProgress: () => stores.hasProgress('es'),
      words: () => stores.forLanguage(SPANISH).words,
      minutes: () => stores.minutes,
    };
  }],
  ['standalone', (keys: Keys) => {
    const store = new PalabrasStore(keys, new FakeClock(), { language: SPANISH });
    return {
      migration: store.migration,
      drain: () => drainProgressWrites(keys),
      hasProgress: () => store.hasProgress,
      words: () => store.words,
      minutes: () => store.minutes,
    };
  }],
] as const;

const failures = [
  ['rejected', (keys: Keys, key: string) => { keys.failWriteOnceOn = key; }],
  ['dropped', (keys: Keys, key: string) => { keys.skipWriteOnceOn = key; }],
  ['mismatched', (keys: Keys, key: string) => {
    const write = keys.write.bind(keys);
    const fake = vi.spyOn(keys, 'write').mockImplementation((name, value) => {
      if (name !== key) return write(name, value);
      fake.mockRestore();
      return write(name, '{}');
    });
  }],
] as const;

for (const [name, open] of openers) {
  for (const key of [es, SHARED_PROGRESS_KEY]) {
    test.each(failures)(`${name} keeps legacy progress after a %s copy of ${key} and repairs on reopening`, async (_mode, fail) => {
      const keys = new Keys({ [LEGACY_PALABRAS_KEY]: legacy });
      fail(keys, key);
      const first = open(keys);
      await expect(first.drain()).resolves.toBeUndefined();
      await expect(first.migration).resolves.toEqual({ status: 'incomplete', unconfirmedKeys: [key] });
      expect(first.hasProgress()).toBe(true);
      expect([...first.words()].map(({ w }) => w)).toEqual(['pan']);
      expect(first.minutes()).toBe(21);
      await expect(backup({ keys }).makeFile()).rejects.toThrow(key);

      const reopened = open(keys);
      await expect(reopened.migration).resolves.toEqual({ status: 'verified' });
      expect(keys.read(es)).toBe(legacy);
      expect(keys.read(SHARED_PROGRESS_KEY)).toContain('"minutos":21');
      expect(keys.read(LEGACY_PALABRAS_KEY)).toBe(legacy);
      expect(reopened.hasProgress()).toBe(true);
      const codec = backup({ keys });
      expect(codec.inspect(await codec.makeFile()).wordsByLanguage['es']).toBe(1);
    });
  }

  test(`${name} migration exposes cached learner progress while both copies are delayed`, async () => {
    const keys = new Keys({ [LEGACY_PALABRAS_KEY]: legacy });
    const writes = barrier();
    const write = keys.write.bind(keys);
    const save = vi.spyOn(keys, 'write').mockImplementation(async (key, value) => {
      await writes.promise;
      await write(key, value);
    });
    const first = open(keys);
    const reopened = open(keys);
    expect(reopened.hasProgress()).toBe(true);
    expect([...first.words()].map(({ w }) => w)).toEqual(['pan']);
    expect(first.minutes()).toBe(21);
    expect(keys.read(es)).toBeNull();
    expect(keys.read(SHARED_PROGRESS_KEY)).toBeNull();
    expect(save).toHaveBeenCalledTimes(2);
    writes.release();
    await expect(first.migration).resolves.toEqual({ status: 'verified' });
    await expect(reopened.migration).resolves.toEqual({ status: 'verified' });
    expect(keys.read(es)).toBe(legacy);
    expect(keys.read(SHARED_PROGRESS_KEY)).toContain('"minutos":21');
  });
}

test('partial migration keeps saved shared progress when the Spanish copy needs repair', async () => {
  const shared = '{"minutos":77,"idioma":"fr"}';
  const keys = new Keys({ [LEGACY_PALABRAS_KEY]: legacy, [SHARED_PROGRESS_KEY]: shared });
  keys.failWriteOnceOn = es;
  const first = new ProgressStores(keys, new FakeClock());
  await expect(first.migration).resolves.toEqual({ status: 'incomplete', unconfirmedKeys: [es] });
  const later = new ProgressStores(keys, new FakeClock());
  await expect(later.migration).resolves.toEqual({ status: 'verified' });
  expect(later.minutes).toBe(77);
  expect(later.currentLanguageCode).toBe('fr');
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe(shared);
  expect(keys.read(es)).toBe(legacy);
});

test.each([es, SHARED_PROGRESS_KEY])('preserves damaged %s exactly and skips occupied archive slots', async (key) => {
  const damaged = ' \n {missing closing brace';
  const base = `${key}_unreadable`;
  const keys = new Keys({ [key]: damaged, [base]: 'prior damage', [`${base}_2`]: '' });
  const stores = new ProgressStores(keys, new FakeClock());
  if (key === es) stores.forLanguage(SPANISH).heard('pan', { save: true });
  else stores.currentLanguageCode = 'fr';
  await stores.flush();
  expect(keys.read(key)).not.toBe(damaged);
  expect(keys.read(`${base}_3`)).toBe(damaged);
  expect(keys.read(base)).toBe('prior damage');
  expect(keys.read(`${base}_2`)).toBe('');
  await expect(backup({ keys }).makeFile()).resolves.toContain(`${base}_3`);
});

test.each(failures)('keeps the original when the archive write is %s and retries without losing bytes', async (_mode, fail) => {
  const damaged = ' {oops';
  const base = `${es}_unreadable`;
  const keys = new Keys({ [es]: damaged });
  fail(keys, base);
  const stores = new ProgressStores(keys, new FakeClock());
  const store = stores.forLanguage(SPANISH);
  store.heard('pan', { save: true });
  await drainProgressWrites(keys);
  expect(keys.read(es)).toBe(damaged);
  expect(store.hasProgress).toBe(true);
  await expect(backup({ keys }).makeFile()).rejects.toThrow(es);
  await stores.flush();
  expect([keys.read(base), keys.read(`${base}_2`)].filter((value) => value === damaged)).toHaveLength(1);
  expect(keys.read(es)).toContain('"pan"');
  await expect(backup({ keys }).makeFile()).resolves.toContain(base);
});

test('retries archive verification when a rejected adapter write changed its read cache anyway', async () => {
  const damaged = ' {oops';
  const base = `${SHARED_PROGRESS_KEY}_unreadable`;
  const keys = new Keys({ [SHARED_PROGRESS_KEY]: damaged });
  const write = keys.write.bind(keys);
  const spy = vi.spyOn(keys, 'write').mockImplementationOnce(async (key, value) => {
    await write(key, value);
    throw new Error('cache updated before durable write failed');
  });
  expect(await safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":1}')).toBe(false);
  expect(keys.read(base)).toBe(damaged);
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe(damaged);
  expect(await safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":2}')).toBe(true);
  expect(spy.mock.calls.map(([key]) => key)).toEqual([base, base, SHARED_PROGRESS_KEY]);
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe('{"minutos":2}');
});

test('does not duplicate an existing verified damaged copy after an archive gap', async () => {
  const damaged = ' {oops';
  const base = `${es}_unreadable`;
  const keys = new Keys({ [es]: damaged, [`${base}_3`]: damaged });
  expect(await safeWrite(keys, es, '{}')).toBe(true);
  expect(keys.writes).toEqual([es]);
  expect(keys.read(`${base}_3`)).toBe(damaged);
});

test('a pending save fails export, and only the newest confirmed write releases it', async () => {
  const keys = new Keys({ [SHARED_PROGRESS_KEY]: '{"minutos":1}' });
  const first = barrier();
  const second = barrier();
  const write = keys.write.bind(keys);
  const save = vi.spyOn(keys, 'write')
    .mockImplementationOnce(async (key, value) => {
      await first.promise;
      await write(key, value);
    })
    .mockImplementationOnce(async (key, value) => {
      await second.promise;
      await write(key, value);
    });
  const older = safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":2}');
  const newer = safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":3}');
  expect(save).toHaveBeenCalledTimes(1);
  const codec = backup({ keys });
  await expect(codec.makeFile()).rejects.toThrow(SHARED_PROGRESS_KEY);
  first.release();
  expect(await older).toBe(true);
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe('{"minutos":2}');
  await expect(codec.makeFile()).rejects.toThrow(SHARED_PROGRESS_KEY);
  second.release();
  expect(await newer).toBe(true);
  expect(codec.inspect(await codec.makeFile()).totalMinutes).toBe(3);
});

test('synchronous saves are immediately visible and a failed latest write survives flush', async () => {
  const keys = new Keys();
  const first = safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":1}');
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe('{"minutos":1}');
  const second = safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":2}');
  expect(keys.read(SHARED_PROGRESS_KEY)).toBe('{"minutos":2}');
  keys.failWriteOnceOn = SHARED_PROGRESS_KEY;
  const failed = safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":3}');
  expect(await Promise.all([first, second, failed])).toEqual([true, true, false]);
  await drainProgressWrites(keys);
  expect(readProgress(keys, SHARED_PROGRESS_KEY)).toBe('{"minutos":3}');
  const codec = backup({ keys });
  await expect(codec.makeFile()).rejects.toThrow(SHARED_PROGRESS_KEY);
  expect(await safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":4}')).toBe(true);
  expect(codec.inspect(await codec.makeFile()).totalMinutes).toBe(4);
});

test('a confirmed write during book capture cannot produce a stale export', async () => {
  const keys = new Keys({ [SHARED_PROGRESS_KEY]: '{"minutos":1}' });
  const books = new Books({ book: 'body' });
  const reading = barrier();
  const release = barrier();
  vi.spyOn(books, 'readBook').mockImplementation(async () => {
    reading.release();
    await release.promise;
    return 'body';
  });
  const codec = backup({ keys, books });
  const capturing = codec.makeFile();
  await reading.promise;
  expect(await safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":2}')).toBe(true);
  release.release();
  await expect(capturing).rejects.toThrow('progress changed');
  expect(codec.inspect(await codec.makeFile()).totalMinutes).toBe(2);
});

test.each(['restore', 'eraseAll'] as const)('successful %s clears failed writes and waits for in-flight saves', async (operation) => {
  const keys = new Keys({ [SHARED_PROGRESS_KEY]: '{"minutos":1}' });
  keys.failWriteOnceOn = SHARED_PROGRESS_KEY;
  expect(await safeWrite(keys, SHARED_PROGRESS_KEY, '{"minutos":2}')).toBe(false);
  const hold = barrier();
  const write = keys.write.bind(keys);
  vi.spyOn(keys, 'write').mockImplementationOnce(async (key, value) => {
    await hold.promise;
    await write(key, value);
  });
  const delayed = safeWrite(keys, es, legacy);
  const codec = backup({ keys });
  const replacing = codec[operation](JSON.stringify({
    format: BACKUP_FORMAT,
    version: 1,
    made: '2026-11-20T07:00:00-05:00',
    build: 'test',
    keys: { [SHARED_PROGRESS_KEY]: '{"minutos":11}' },
    books: {},
  }));
  await Promise.resolve();
  hold.release();
  expect(await delayed).toBe(true);
  await replacing;
  expect(readProgress(keys, es)).toBeNull();
  expect(codec.inspect(await codec.makeFile()).totalMinutes).toBe(operation === 'restore' ? 11 : 0);
});
