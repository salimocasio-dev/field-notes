import { describe, expect, it } from 'vitest';
import {
  createMemoryRestoreJournal,
  createNativeBookFileStore,
  createNativeCredentialStore,
  createMemoryCredentialStore,
  ErasureIncompleteError,
  openNativeStorage,
  openWebStorage,
  ProgressStorage,
  RestoreFailedError,
  type RestoreJournal,
  type StorageSnapshot,
} from '../src/index';
import { FakeNativeStorage, FakeStorage, pluginError } from './fakes';

const before: StorageSnapshot = {
  keys: { 'coqui.shared.v1': 'old shared', 'coqui.es.palabras.v1': 'old words' },
  books: { a: 'old a', b: 'old b' },
};
const next: StorageSnapshot = {
  keys: { 'coqui.shared.v1': 'new shared', 'coqui.leer.settings': 'new settings' },
  books: { a: 'new a', c: 'new c' },
};
const excluded = { 'coqui.palabras.v1': 'legacy', 'coqui.hablaprueba.run': 'diag' };

async function device(): Promise<{
  plugin: FakeNativeStorage;
  journal: RestoreJournal;
  make: () => Promise<ProgressStorage>;
}> {
  const plugin = new FakeNativeStorage();
  for (const [key, value] of Object.entries({ ...before.keys, ...excluded })) {
    plugin.prefs.set(key, value);
  }
  const books = createNativeBookFileStore(plugin);
  for (const [id, body] of Object.entries(before.books)) await books.writeBook(id, body);
  const journal = createMemoryRestoreJournal();
  const make = async (): Promise<ProgressStorage> =>
    new ProgressStorage({ storage: await openNativeStorage(plugin), books, journal });
  return { plugin, journal, make };
}

const state = (plugin: FakeNativeStorage): unknown => ({
  prefs: Object.fromEntries(plugin.prefs),
  files: Object.fromEntries(plugin.files),
});

describe('snapshot', () => {
  it('holds every backup key and every book', async () => {
    const { make } = await device();
    expect(await (await make()).snapshot()).toEqual(before);
  });

  it('rejects a listed book without a body', async () => {
    const { plugin, make } = await device();
    plugin.booksRead = () => Promise.resolve({});
    await expect((await make()).snapshot()).rejects.toThrow('no body');
  });
});

describe('replaceAll', () => {
  it('replaces the progress, drops the legacy key and clears the journal', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    await progress.replaceAll(next);
    expect(await progress.snapshot()).toEqual(next);
    expect(plugin.prefs.has('coqui.palabras.v1')).toBe(false);
    expect(plugin.prefs.get('coqui.hablaprueba.run')).toBe('diag');
    expect(await journal.read()).toBeNull();
  });

  it('refuses bad input with nothing changed', async () => {
    const { plugin, make } = await device();
    const progress = await make();
    const start = state(plugin);
    for (const bad of [
      { keys: { 'coqui.palabras.v1': 'x' }, books: {} },
      { keys: { 'other.key': 'x' }, books: {} },
      { keys: {}, books: { '': 'x' } },
      { keys: {}, books: { ['x'.repeat(101)]: 'x' } },
    ]) {
      await expect(progress.replaceAll(bad)).rejects.toThrow(TypeError);
    }
    expect(state(plugin)).toEqual(start);
  });

  it('changes nothing when the current progress cannot be kept', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    const start = state(plugin);
    plugin.booksRead = () => Promise.resolve({});
    await expect(progress.replaceAll(next)).rejects.toMatchObject({
      name: 'RestoreFailedError',
      rolledBack: true,
    });
    expect(state(plugin)).toEqual(start);
    expect(await journal.read()).toBeNull();
  });

  it('changes nothing when the journal does not read back', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    const start = state(plugin);
    let written = false;
    journal.write = () => {
      written = true;
      return Promise.resolve();
    };
    journal.read = () => Promise.resolve(written ? 'garbled' : null);
    await expect(progress.replaceAll(next)).rejects.toBeInstanceOf(RestoreFailedError);
    expect(state(plugin)).toEqual(start);
  });

  it.each(['prefsSet coqui.leer.settings', 'booksWrite 63.book', 'prefsRemove coqui.es.palabras.v1'])(
    'rolls back and verifies when %s fails',
    async (failing) => {
      const { plugin, journal, make } = await device();
      const progress = await make();
      const start = state(plugin);
      let failed = false;
      plugin.fail = (call) => {
        if (call !== failing || failed) return null;
        failed = true;
        return pluginError('IO', 'disk');
      };
      await expect(progress.replaceAll(next)).rejects.toMatchObject({
        name: 'RestoreFailedError',
        rolledBack: true,
      });
      expect(failed).toBe(true);
      expect(state(plugin)).toEqual(start);
      expect(await journal.read()).toBeNull();
    },
  );

  it('rolls back when the journal cannot be cleared, which is the commit', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    const start = state(plugin);
    journal.clear = () => Promise.reject(new Error('locked'));
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: true });
    expect(state(plugin)).toEqual(start);
  });

  it('keeps the journal when the rollback fails, and recovers later', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    const start = state(plugin);
    plugin.fail = (call) => (call.startsWith('booksWrite') ? pluginError('IO') : null);
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    expect(await journal.read()).not.toBeNull();
    // A second restore does not start over a state that cannot be recovered.
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    plugin.fail = () => null;
    expect(await progress.recover()).toBe('rolledBack');
    expect(state(plugin)).toEqual(start);
    expect(await journal.read()).toBeNull();
  });
});

describe('recover', () => {
  it('is none without a journal', async () => {
    const { make } = await device();
    expect(await (await make()).recover()).toBe('none');
  });

  it('after the app was killed mid-restore, a new instance puts the progress back', async () => {
    const { plugin, journal, make } = await device();
    const start = state(plugin);
    // The process dies after the first book of the new progress is written.
    let dead = false;
    plugin.fail = (call) => {
      if (call === 'booksWrite 63.book') dead = true;
      return dead ? pluginError('KILLED') : null;
    };
    await (await make()).replaceAll(next).catch(() => undefined);
    expect(await journal.read()).not.toBeNull();
    expect(state(plugin)).not.toEqual(start);

    plugin.fail = () => null;
    const restarted = await make();
    expect(await restarted.recover()).toBe('rolledBack');
    expect(state(plugin)).toEqual(start);
    expect(await journal.read()).toBeNull();
  });

  it.each([
    'not json',
    '{"version":2}',
    JSON.stringify({
      version: 1,
      previous: { keys: {}, books: {} },
      target: { keys: ['flutter.other'], books: [] },
    }),
  ])('keeps a damaged journal: %s', async (text) => {
    const { plugin, journal, make } = await device();
    const start = state(plugin);
    await journal.write(text);
    await expect((await make()).recover()).rejects.toMatchObject({ rolledBack: false });
    expect(await journal.read()).toBe(text);
    expect(state(plugin)).toEqual(start);
  });
});

describe('eraseAll', () => {
  it('deletes every coqui. key and book and clears the journal', async () => {
    const { plugin, journal, make } = await device();
    await journal.write('anything');
    plugin.prefs.set('flutter.other', 'x');
    await (await make()).eraseAll();
    expect(Object.fromEntries(plugin.prefs)).toEqual({ 'flutter.other': 'x' });
    expect(plugin.files.size).toBe(0);
    expect(await journal.read()).toBeNull();
  });

  it('with one failing delete it goes on, then rejects and keeps the journal', async () => {
    const { plugin, journal, make } = await device();
    await journal.write('anything');
    plugin.fail = (call) =>
      call === 'prefsRemove coqui.shared.v1' || call === 'booksDelete 61.book'
        ? pluginError('IO')
        : null;
    const failure = await (await make()).eraseAll().catch((error: unknown) => error);
    expect(failure).toBeInstanceOf(ErasureIncompleteError);
    expect(failure).toMatchObject({
      remainingKeys: ['coqui.shared.v1'],
      remainingBooks: ['a'],
    });
    expect(plugin.prefs.size).toBe(1);
    expect(plugin.files.size).toBe(1);
    expect(await journal.read()).toBe('anything');
  });

  it('on the web, a delete that fails silently is still caught', async () => {
    const raw = new FakeStorage({ 'coqui.a': '1' });
    raw.removeItem = () => undefined;
    const progress = new ProgressStorage({
      storage: openWebStorage(raw),
      books: createNativeBookFileStore(new FakeNativeStorage()),
      journal: createMemoryRestoreJournal(),
    });
    await expect(progress.eraseAll()).rejects.toMatchObject({ remainingKeys: ['coqui.a'] });
  });
});

describe('credential isolation', () => {
  it('a credential is in no storage, cache or snapshot', async () => {
    const { plugin, make } = await device();
    const local = new FakeStorage();
    Object.defineProperty(globalThis, 'localStorage', { value: local, configurable: true });
    const progress = await make();
    const start = await progress.snapshot();
    const secrets = new Map<string, string>();
    const native = createNativeCredentialStore({
      get: ({ name }) => Promise.resolve({ value: secrets.get(name) ?? null }),
      set: ({ name, value }) => Promise.resolve(void secrets.set(name, value)),
      delete: ({ name }) => Promise.resolve(void secrets.delete(name)),
    });
    for (const store of [native, createMemoryCredentialStore()]) {
      await store.set('coqui.token', 'sk-secret');
      expect(await store.get('coqui.token')).toBe('sk-secret');
    }
    expect(local.length).toBe(0);
    expect(JSON.stringify([...plugin.prefs, ...plugin.files])).not.toContain('sk-secret');
    expect(await progress.snapshot()).toEqual(start);
  });
});
