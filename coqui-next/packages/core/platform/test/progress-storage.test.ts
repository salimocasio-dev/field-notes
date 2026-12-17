import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  type CoquiStorage,
  createMemoryRestoreJournal,
  createWebBookFileStore,
  createWebRestoreJournal,
  createNativeBookFileStore,
  createNativeCredentialStore,
  createNativeRestoreJournal,
  createMemoryCredentialStore,
  ErasureIncompleteError,
  openNativeStorage,
  openWebStorage,
  ProgressStorage,
  type ProgressStorageOptions,
  RestoreFailedError,
  type RestoreJournal,
  type StorageSnapshot,
} from '../src/index';
import { fakeLock, FakeIdb, FakeNativeStorage, FakeStorage, pluginError } from './fakes';

const before: StorageSnapshot = {
  keys: { 'coqui.shared.v1': 'old shared', 'coqui.es.palabras.v1': 'old words' },
  books: { a: 'old a', b: 'old b' },
};
const next: StorageSnapshot = {
  keys: { 'coqui.shared.v1': 'new shared', 'coqui.leer.settings': 'new settings' },
  books: { a: 'new a', c: 'new c' },
};
const excluded = { 'coqui.palabras.v1': 'legacy', 'coqui.hablaprueba.run': 'diag' };

/** A `ProgressStorage` as the phone app makes it: one page, with or without Web Locks. */
const onPhone = (options: ProgressStorageOptions): ProgressStorage =>
  new ProgressStorage({ isNativeHost: () => true, ...options });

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
    onPhone({ storage: await openNativeStorage(plugin), books, journal });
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

  it('rolls back when the journal cannot be cleared, and reports it as not finished', async () => {
    const { plugin, journal, make } = await device();
    const progress = await make();
    const start = state(plugin);
    journal.clear = () => Promise.reject(new Error('locked'));
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    expect(state(plugin)).toEqual(start);
    expect(await journal.read()).not.toBeNull();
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
    const progress = onPhone({
      storage: openWebStorage(raw),
      books: createNativeBookFileStore(new FakeNativeStorage()),
      journal: createMemoryRestoreJournal(),
    });
    await expect(progress.eraseAll()).rejects.toMatchObject({ remainingKeys: ['coqui.a'] });
  });
});

describe('two instances of one origin', () => {
  const settle = (): Promise<void> => new Promise((resolve) => setTimeout(resolve, 0));

  /** A browser tab over the shared stores; `die` stops everything it does, as closing it would. */
  async function tab(
    plugin: FakeNativeStorage,
    journal: RestoreJournal,
    lock: ReturnType<typeof fakeLock> | undefined,
    pauseAfter: string | null = null,
    dieAt: string | null = null,
  ): Promise<{ progress: ProgressStorage; paused: () => boolean; resume: () => void }> {
    let dead = false;
    let paused = false;
    let resume = (): void => undefined;
    const gate = new Promise<void>((resolve) => {
      resume = resolve;
    });
    const view = new Proxy(plugin, {
      get: (target, name) => {
        const method = Reflect.get(target, name) as (options?: unknown) => Promise<unknown>;
        return async (options?: { key?: string; fileName?: string }) => {
          const call = `${String(name)} ${options?.key ?? options?.fileName ?? ''}`;
          if (call === dieAt) dead = true;
          if (dead) throw pluginError('KILLED');
          const result = await method.call(target, options);
          if (call === pauseAfter) {
            paused = true;
            await gate;
          }
          return result;
        };
      },
    });
    const alive = <T>(action: () => Promise<T>): Promise<T> =>
      dead ? Promise.reject(pluginError('KILLED')) : action();
    const progress = onPhone({
      storage: await openNativeStorage(view),
      books: createNativeBookFileStore(view),
      journal: {
        read: () => alive(() => journal.read()),
        write: (text) => alive(() => journal.write(text)),
        clear: () => alive(() => journal.clear()),
      },
      ...(lock === undefined ? {} : { lock }),
    });
    return { progress, paused: () => paused, resume };
  }

  it('a second start cannot take the journal of a running restore', async () => {
    const { plugin, journal, make } = await device();
    const start = state(plugin);
    const lock = fakeLock();
    const first = await tab(
      plugin,
      journal,
      lock,
      'prefsRemove coqui.shared.v1',
      'booksWrite 61.book',
    );
    const second = await tab(plugin, journal, lock);

    const restoring = first.progress.replaceAll(next).catch((error: unknown) => error);
    while (!first.paused()) await settle();
    const recovering = second.progress.recover();
    for (let i = 0; i < 5; i++) await settle();
    // The record is still there: the second instance is waiting.
    expect(await journal.read()).not.toBeNull();

    first.resume();
    expect(await restoring).toBeInstanceOf(RestoreFailedError);
    expect(await recovering).toBe('rolledBack');
    expect(state(plugin)).toEqual(start);
    expect(await (await make()).recover()).toBe('none');
  });

  it('by default the whole origin shares one exclusive Web Lock', async () => {
    const lock = fakeLock();
    const requests: unknown[] = [];
    vi.stubGlobal('navigator', {
      locks: {
        request: <T>(name: string, options: unknown, work: () => Promise<T>): Promise<T> => {
          requests.push([name, options]);
          return lock(work);
        },
      },
    });
    try {
      const { plugin, journal } = await device();
      const first = await tab(plugin, journal, undefined, 'prefsRemove coqui.shared.v1');
      const second = await tab(plugin, journal, undefined);
      const restoring = first.progress.replaceAll(next);
      while (!first.paused()) await settle();
      let recovered = false;
      const recovering = second.progress.recover().then((result) => {
        recovered = true;
        return result;
      });
      for (let i = 0; i < 5; i++) await settle();
      expect(recovered).toBe(false);
      first.resume();
      await restoring;
      expect(await recovering).toBe('none');
      await second.progress.snapshot();
      await second.progress.eraseAll();
      expect(requests).toHaveLength(4);
      expect(requests[0]).toEqual(['coqui.progress-storage', { mode: 'exclusive' }]);
    } finally {
      vi.unstubAllGlobals();
    }
  });
});

describe('a pending recovery', () => {
  async function open(): Promise<{
    plugin: FakeNativeStorage;
    journal: RestoreJournal;
    storage: CoquiStorage;
    progress: ProgressStorage;
    repair: () => void;
  }> {
    const { plugin, journal } = await device();
    const clear = journal.clear.bind(journal);
    journal.clear = () => Promise.reject(new Error('locked'));
    const storage = await openNativeStorage(plugin);
    const books = createNativeBookFileStore(plugin);
    const progress = onPhone({ storage, books, journal });
    return {
      plugin,
      journal,
      storage,
      progress,
      repair: () => {
        journal.clear = clear;
      },
    };
  }

  const refusesWrites = async (storage: CoquiStorage): Promise<void> => {
    await expect(storage.progress.write('coqui.shared.v1', 'later')).rejects.toThrow('suspended');
    await expect(storage.progress.delete('coqui.shared.v1')).rejects.toThrow('suspended');
    await expect(storage.space('juego').write('ult', 'later')).rejects.toThrow('suspended');
    await expect(storage.space('juego').delete('ult')).rejects.toThrow('suspended');
  };

  it('refuses writes until the journal is cleared, so none is rolled back later', async () => {
    const { plugin, journal, storage, progress, repair } = await open();
    const start = state(plugin);
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    await refusesWrites(storage);
    await expect(progress.recover()).rejects.toMatchObject({ rolledBack: false });
    await refusesWrites(storage);
    expect(state(plugin)).toEqual(start);

    repair();
    expect(await progress.recover()).toBe('rolledBack');
    expect(await journal.read()).toBeNull();
    expect(state(plugin)).toEqual(start);
    await storage.progress.write('coqui.shared.v1', 'later');
    expect(await progress.recover()).toBe('none');
    expect(plugin.prefs.get('coqui.shared.v1')).toBe('later');
  });

  it('a new start that cannot finish recovery refuses writes too', async () => {
    const { plugin, journal, progress, repair } = await open();
    await progress.replaceAll(next).catch(() => undefined);
    const storage = await openNativeStorage(plugin);
    const restarted = onPhone({
      storage,
      books: createNativeBookFileStore(plugin),
      journal,
    });
    await expect(restarted.recover()).rejects.toMatchObject({ rolledBack: false });
    await refusesWrites(storage);
    repair();
    await restarted.eraseAll();
    await storage.progress.write('coqui.shared.v1', 'fresh');
    expect(plugin.prefs.get('coqui.shared.v1')).toBe('fresh');
  });

  it('refuses writes while a restore is running', async () => {
    const { plugin, journal } = await device();
    const storage = await openNativeStorage(plugin);
    const progress = onPhone({
      storage,
      books: createNativeBookFileStore(plugin),
      journal,
    });
    const refused: Promise<unknown>[] = [];
    plugin.fail = (call) => {
      if (call === 'booksWrite 61.book') {
        refused.push(storage.progress.write('coqui.other', 'x'));
      }
      return null;
    };
    await progress.replaceAll(next);
    expect(refused).toHaveLength(1);
    await expect(refused[0]).rejects.toThrow('suspended');
    expect(plugin.prefs.has('coqui.other')).toBe(false);
    await storage.progress.write('coqui.other', 'x');
  });

  it('a commit that cannot be read back is left for recover, not rolled back', async () => {
    const { plugin, journal } = await device();
    const storage = await openNativeStorage(plugin);
    const progress = onPhone({
      storage,
      books: createNativeBookFileStore(plugin),
      journal,
    });
    const read = journal.read.bind(journal);
    const clear = journal.clear.bind(journal);
    let cleared = false;
    journal.clear = () => {
      cleared = true;
      return clear();
    };
    journal.read = () => (cleared ? Promise.reject(new Error('gone')) : read());
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    await expect(storage.progress.write('coqui.shared.v1', 'x')).rejects.toThrow('suspended');
    journal.read = read;
    expect(await progress.recover()).toBe('none');
    expect(await progress.snapshot()).toEqual(next);
    await storage.progress.write('coqui.shared.v1', 'x');
  });

  it('a journal write that cannot be undone is not reported as safe', async () => {
    const { plugin, journal, storage, progress } = await open();
    const start = state(plugin);
    const write = journal.write.bind(journal);
    journal.write = async (text) => {
      await write(text);
      throw new Error('late failure');
    };
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    await refusesWrites(storage);
    expect(state(plugin)).toEqual(start);
  });
});

describe('preferences are flushed before the journal goes', () => {
  async function open(): Promise<{ plugin: FakeNativeStorage; progress: ProgressStorage }> {
    const { plugin } = await device();
    const progress = onPhone({
      storage: await openNativeStorage(plugin),
      books: createNativeBookFileStore(plugin),
      journal: createNativeRestoreJournal(plugin),
    });
    plugin.calls.length = 0;
    return { plugin, progress };
  }
  const changes = /^prefs(Set|Remove) /;
  const flushedBeforeClear = (calls: readonly string[]): void => {
    const changed = calls.findLastIndex((call) => changes.test(call));
    const flushed = calls.indexOf('prefsFlush', changed);
    expect(changed).toBeGreaterThanOrEqual(0);
    expect(flushed).toBeGreaterThan(changed);
    expect(calls.indexOf('journalClear')).toBeGreaterThan(flushed);
  };

  it('on a restore', async () => {
    const { plugin, progress } = await open();
    await progress.replaceAll(next);
    flushedBeforeClear(plugin.calls);
  });

  it('on a rollback, also the one recover does', async () => {
    const { plugin, progress } = await open();
    plugin.fail = (call) => (call === 'booksWrite 63.book' ? pluginError('IO') : null);
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: true });
    flushedBeforeClear(plugin.calls);
  });

  it('on erasure', async () => {
    const { plugin, progress } = await open();
    await progress.eraseAll();
    flushedBeforeClear(plugin.calls);
  });

  it('a failed flush keeps the journal', async () => {
    const { plugin, progress } = await open();
    plugin.fail = (call) => (call === 'prefsFlush' ? pluginError('IO') : null);
    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    expect(plugin.journal).not.toBeNull();
    await expect(progress.recover()).rejects.toMatchObject({ rolledBack: false });
    await expect(progress.eraseAll()).rejects.toThrow('IO');
    expect(plugin.journal).not.toBeNull();
  });
});

describe('what a restore or start over must not leave behind', () => {
  it('a legacy Spanish key that does not delete fails the restore', async () => {
    const raw = new FakeStorage({ 'coqui.shared.v1': 'old', 'coqui.palabras.v1': 'legacy' });
    const remove = raw.removeItem.bind(raw);
    raw.removeItem = (key) => {
      if (key !== 'coqui.palabras.v1') remove(key);
    };
    const journal = createMemoryRestoreJournal();
    const progress = onPhone({
      storage: openWebStorage(raw),
      books: createNativeBookFileStore(new FakeNativeStorage()),
      journal,
    });
    await expect(
      progress.replaceAll({ keys: { 'coqui.shared.v1': 'new' }, books: {} }),
    ).rejects.toMatchObject({ rolledBack: true });
    expect(Object.fromEntries(raw.data)).toEqual({
      'coqui.shared.v1': 'old',
      'coqui.palabras.v1': 'legacy',
    });
    expect(await journal.read()).toBeNull();
  });

  it('start over removes a book whose id starts with U+FEFF', async () => {
    const { plugin, make } = await device();
    const books = createNativeBookFileStore(plugin);
    await books.writeBook('\uFEFFa', 'private');
    expect(await books.bookIds()).toContain('\uFEFFa');
    await (await make()).eraseAll();
    expect(plugin.files.size).toBe(0);
  });

  it('start over removes half-written books and nothing foreign', async () => {
    const { plugin, make } = await device();
    plugin.files.set('61.book.177-1.tmp', 'private');
    plugin.files.set('notes.txt', 'foreign');
    plugin.files.set('other.book.1-2.tmp', 'foreign');
    await (await make()).eraseAll();
    expect([...plugin.files.keys()]).toEqual(['notes.txt', 'other.book.1-2.tmp']);
  });

  it('a half-written book that stays fails start over', async () => {
    const { plugin, make } = await device();
    plugin.files.set('61.book.177-1.tmp', 'private');
    plugin.fail = (call) =>
      call === 'booksDeleteStaging 61.book.177-1.tmp' ? pluginError('IO') : null;
    await expect((await make()).eraseAll()).rejects.toMatchObject({
      name: 'ErasureIncompleteError',
      remainingBooks: ['61.book.177-1.tmp'],
    });
  });

  it('start over removes preferences that are not readable text', async () => {
    const { plugin, make } = await device();
    plugin.otherPrefs.set('coqui.count', 5);
    plugin.otherPrefs.set('coqui.list', ['a']);
    plugin.otherPrefs.set('flutter.count', 1);
    await (await make()).eraseAll();
    expect([...plugin.otherPrefs.keys()]).toEqual(['flutter.count']);
  });

  it('a preference that is not readable text and stays fails start over', async () => {
    const { plugin, make } = await device();
    plugin.otherPrefs.set('coqui.count', 5);
    plugin.fail = (call) => (call === 'prefsRemove coqui.count' ? pluginError('IO') : null);
    await expect((await make()).eraseAll()).rejects.toMatchObject({
      name: 'ErasureIncompleteError',
      remainingKeys: ['coqui.count'],
    });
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

describe('without Web Locks', () => {
  const settle = (): Promise<void> => new Promise((resolve) => setTimeout(resolve, 0));
  const noLocks = (): void => {
    vi.stubGlobal('navigator', {});
  };
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  async function browser(): Promise<{
    raw: FakeStorage;
    idb: FakeIdb;
    journal: RestoreJournal;
    tab: () => ProgressStorage;
  }> {
    noLocks();
    const raw = new FakeStorage(before.keys);
    const idb = new FakeIdb();
    const books = createWebBookFileStore(idb.factory);
    for (const [id, body] of Object.entries(before.books)) await books.writeBook(id, body);
    const journal = createWebRestoreJournal(idb.factory);
    const tab = (): ProgressStorage =>
      new ProgressStorage({
        storage: openWebStorage(raw),
        books: createWebBookFileStore(idb.factory),
        journal,
        isNativeHost: () => false,
      });
    return { raw, idb, journal, tab };
  }

  const stored = (raw: FakeStorage, idb: FakeIdb): unknown => ({
    keys: Object.fromEntries(raw.data),
    books: Object.fromEntries(idb.store('coqui_books', 'books')),
  });

  it('a browser refuses to restore or start over, with nothing touched', async () => {
    const { raw, idb, journal, tab } = await browser();
    const start = stored(raw, idb);
    const write = vi.spyOn(journal, 'write');
    const clear = vi.spyOn(journal, 'clear');
    const refused = { name: 'RestoreFailedError', rolledBack: true, detail: 'no exclusive lock' };
    await expect(tab().replaceAll(next)).rejects.toMatchObject(refused);
    await expect(tab().eraseAll()).rejects.toMatchObject(refused);
    expect(stored(raw, idb)).toEqual(start);
    expect(write).not.toHaveBeenCalled();
    expect(clear).not.toHaveBeenCalled();
    expect(await tab().snapshot()).toEqual(before);
    expect(await tab().recover()).toBe('none');
  });

  it('a browser keeps a journal it cannot replay safely', async () => {
    const { raw, idb, journal, tab } = await browser();
    const record = JSON.stringify({ version: 1, previous: before, target: { keys: [], books: [] } });
    await journal.write(record);
    const start = stored(raw, idb);
    await expect(tab().recover()).rejects.toMatchObject({
      rolledBack: false,
      detail: 'no exclusive lock',
    });
    expect(await journal.read()).toBe(record);
    expect(stored(raw, idb)).toEqual(start);
  });

  it('on a phone every instance in the page waits its turn', async () => {
    noLocks();
    const { plugin, journal, make } = await device();
    const start = state(plugin);
    let paused = false;
    const isPaused = (): boolean => paused;
    let resume = (): void => undefined;
    const gate = new Promise<void>((resolve) => {
      resume = resolve;
    });
    const first = new Proxy(plugin, {
      get: (target, name) => {
        const method = Reflect.get(target, name) as (options?: unknown) => Promise<unknown>;
        return async (options?: { key?: string }) => {
          const result = await method.call(target, options);
          if (name === 'prefsRemove' && options?.key === 'coqui.shared.v1' && !paused) {
            paused = true;
            await gate;
          }
          return result;
        };
      },
    });
    const restoring = onPhone({
      storage: await openNativeStorage(first),
      books: createNativeBookFileStore(plugin),
      journal,
    }).replaceAll(next);
    while (!isPaused()) await settle();
    let recovered = false;
    const recovering = (await make()).recover().then((result) => {
      recovered = true;
      return result;
    });
    for (let i = 0; i < 5; i++) await settle();
    expect(recovered).toBe(false);
    expect(await journal.read()).not.toBeNull();
    resume();
    await restoring;
    expect(await recovering).toBe('none');
    expect(state(plugin)).not.toEqual(start);
    expect(await (await make()).snapshot()).toEqual(next);
  });
});

describe('book writes while a restore is running or waiting', () => {
  it.each(['phone', 'browser'])('are refused like key writes (%s)', async (host) => {
    const idb = new FakeIdb();
    const books =
      host === 'phone'
        ? createNativeBookFileStore(new FakeNativeStorage())
        : createWebBookFileStore(idb.factory);
    for (const [id, body] of Object.entries(before.books)) await books.writeBook(id, body);
    const journal = createMemoryRestoreJournal();
    const clear = journal.clear.bind(journal);
    journal.clear = () => Promise.reject(new Error('locked'));
    const progress = onPhone({ storage: openWebStorage(new FakeStorage()), books, journal });

    await expect(progress.replaceAll(next)).rejects.toMatchObject({ rolledBack: false });
    await expect(books.writeBook('a', 'saved later')).rejects.toThrow('suspended');
    await expect(books.deleteBook('b')).rejects.toThrow('suspended');
    expect(await books.readBook('a')).toBe('old a');

    journal.clear = clear;
    expect(await progress.recover()).toBe('rolledBack');
    await books.writeBook('a', 'saved after');
    expect(await progress.recover()).toBe('none');
    expect(await books.readBook('a')).toBe('saved after');
  });

  it('start over writes through the gate and opens it again', async () => {
    const books = createWebBookFileStore(new FakeIdb().factory);
    await books.writeBook('a', 'x');
    const journal = createMemoryRestoreJournal();
    const progress = onPhone({ storage: openWebStorage(new FakeStorage()), books, journal });
    await progress.eraseAll();
    expect(await books.bookIds()).toEqual([]);
    await books.writeBook('a', 'fresh');
    expect(await books.readBook('a')).toBe('fresh');
  });
});

describe('a preference a restore cannot keep', () => {
  it('is never overwritten or rolled back over', async () => {
    const { plugin, journal, make } = await device();
    plugin.otherPrefs.set('coqui.count', 17);
    const start = state(plugin);
    const progress = await make();
    plugin.calls.length = 0;
    let failed = false;
    plugin.fail = (call) => {
      if (call !== 'booksDelete 61.book' || failed) return null;
      failed = true;
      return pluginError('IO');
    };
    await expect(
      progress.replaceAll({ keys: { 'coqui.count': 'text' }, books: {} }),
    ).rejects.toMatchObject({ name: 'RestoreFailedError', rolledBack: true });
    expect(plugin.otherPrefs.get('coqui.count')).toBe(17);
    expect(state(plugin)).toEqual(start);
    expect(plugin.calls.filter((call) => /^(prefs(Set|Remove)|books(Write|Delete)) /.test(call)))
      .toEqual([]);
    expect(await journal.read()).toBeNull();
  });
});

describe('the commit is confirmed once', () => {
  async function open(): Promise<{
    storage: CoquiStorage;
    journal: RestoreJournal;
    progress: ProgressStorage;
  }> {
    const { plugin, journal } = await device();
    const storage = await openNativeStorage(plugin);
    const progress = onPhone({ storage, books: createNativeBookFileStore(plugin), journal });
    return { storage, journal, progress };
  }

  /** Reads after `clear` fail, except the first `good` ones. */
  function failReadsAfterClear(journal: RestoreJournal, good: number): () => void {
    const read = journal.read.bind(journal);
    const clear = journal.clear.bind(journal);
    let reads: number | null = null;
    journal.clear = () => {
      reads = 0;
      return clear();
    };
    journal.read = () =>
      reads !== null && ++reads > good ? Promise.reject(new Error('gone')) : read();
    return () => {
      journal.read = read;
      journal.clear = clear;
    };
  }

  it.each(['replaceAll', 'eraseAll'] as const)(
    '%s that resolves leaves writes allowed',
    async (operation) => {
      const { storage, journal, progress } = await open();
      failReadsAfterClear(journal, 1);
      await (operation === 'replaceAll' ? progress.replaceAll(next) : progress.eraseAll());
      await storage.progress.write('coqui.shared.v1', 'later');
    },
  );

  it.each(['replaceAll', 'eraseAll'] as const)(
    '%s whose confirmation cannot be read rejects and keeps writes refused',
    async (operation) => {
      const { storage, journal, progress } = await open();
      const repair = failReadsAfterClear(journal, 0);
      await expect(
        operation === 'replaceAll' ? progress.replaceAll(next) : progress.eraseAll(),
      ).rejects.toMatchObject({
        name: 'RestoreFailedError',
        rolledBack: false,
        detail: 'commit not confirmed',
      });
      await expect(storage.progress.write('coqui.shared.v1', 'x')).rejects.toThrow('suspended');
      repair();
      expect(await progress.recover()).toBe('none');
      await storage.progress.write('coqui.shared.v1', 'x');
    },
  );
});

describe('a snapshot while a restore journal exists', () => {
  it('is refused, and nothing is captured', async () => {
    const { plugin, journal } = await device();
    const reads: string[] = [];
    const books = createNativeBookFileStore(plugin);
    const spied = {
      ...books,
      bookIds: () => {
        reads.push('bookIds');
        return books.bookIds();
      },
      readBook: (id: string) => {
        reads.push('readBook');
        return books.readBook(id);
      },
    };
    await journal.write('{"waiting":true}');
    const progress = onPhone({ storage: await openNativeStorage(plugin), books: spied, journal });
    await expect(progress.snapshot()).rejects.toBeInstanceOf(RestoreFailedError);
    await expect(progress.snapshot()).rejects.toThrow('waiting to be recovered');
    expect(reads).toEqual([]);
  });

  it('is refused when the journal cannot be read', async () => {
    const { plugin } = await device();
    const journal: RestoreJournal = {
      read: () => Promise.reject(new Error('disk')),
      write: () => Promise.resolve(),
      clear: () => Promise.resolve(),
    };
    const progress = onPhone({
      storage: await openNativeStorage(plugin),
      books: createNativeBookFileStore(plugin),
      journal,
    });
    await expect(progress.snapshot()).rejects.toThrow('could not be read');
  });

  it('reads the journal inside the lock, after the reload and before the capture', async () => {
    const { plugin } = await device();
    const order: string[] = [];
    const storage = await openNativeStorage(plugin);
    const reload = storage.reload.bind(storage);
    storage.reload = () => {
      order.push('reload');
      return reload();
    };
    const books = createNativeBookFileStore(plugin);
    const journal: RestoreJournal = {
      read: () => {
        order.push('journal');
        return Promise.resolve(null);
      },
      write: () => Promise.resolve(),
      clear: () => Promise.resolve(),
    };
    const lock = fakeLock();
    const progress = onPhone({
      storage,
      books: {
        ...books,
        bookIds: () => {
          order.push('capture');
          return books.bookIds();
        },
      },
      journal,
      lock: <T>(work: () => Promise<T>) => {
        order.push('lock');
        return lock(work);
      },
    });
    expect(await progress.snapshot()).toEqual(before);
    expect(order).toEqual(['lock', 'reload', 'journal', 'capture']);
  });
});

describe('a cache read before another instance committed', () => {
  it.each(['recover', 'snapshot'] as const)('is read again inside the lock by %s', async (how) => {
    const { plugin, journal, make } = await device();
    const writer = await make();
    // Opened while the preferences were as before.
    const stale = await openNativeStorage(plugin);
    const reader = onPhone({
      storage: stale,
      books: createNativeBookFileStore(plugin),
      journal,
    });
    await writer.replaceAll(next);
    if (how === 'recover') {
      expect(await reader.recover()).toBe('none');
      expect(stale.progress.read('coqui.shared.v1')).toBe('new shared');
    } else {
      expect(await reader.snapshot()).toEqual(next);
    }
  });

  it('is read again before start over lists what to delete', async () => {
    const { plugin, journal } = await device();
    const stale = await openNativeStorage(plugin);
    plugin.prefs.set('coqui.late', 'x');
    plugin.calls.length = 0;
    await onPhone({
      storage: stale,
      books: createNativeBookFileStore(plugin),
      journal,
    }).eraseAll();
    expect(plugin.calls[0]).toBe('prefsGetAll');
    expect(plugin.prefs.size).toBe(0);
  });
});

describe('a staged backup left in the app', () => {
  it('is removed by start over', async () => {
    const { plugin, journal } = await device();
    let purged = 0;
    await onPhone({
      storage: await openNativeStorage(plugin),
      books: createNativeBookFileStore(plugin),
      journal,
      backupStaging: {
        purgeStaging: () => {
          purged++;
          return Promise.resolve([]);
        },
      },
    }).eraseAll();
    expect(purged).toBe(1);
  });

  it('that stays fails start over', async () => {
    const { plugin, journal } = await device();
    const progress = onPhone({
      storage: await openNativeStorage(plugin),
      books: createNativeBookFileStore(plugin),
      journal,
      backupStaging: { purgeStaging: () => Promise.resolve(['pending.json']) },
    });
    await expect(progress.eraseAll()).rejects.toMatchObject({
      name: 'ErasureIncompleteError',
      remainingBooks: ['backup-staging:pending.json'],
    });
  });

  it('that cannot be checked fails start over', async () => {
    const { plugin, journal } = await device();
    const progress = onPhone({
      storage: await openNativeStorage(plugin),
      books: createNativeBookFileStore(plugin),
      journal,
      backupStaging: { purgeStaging: () => Promise.reject(pluginError('IO', 'no listing')) },
    });
    await expect(progress.eraseAll()).rejects.toThrow('no listing');
  });
});

describe('a staged restore journal left in the app', () => {
  const stagedName = 'coqui_restore_journal.json.177-1.tmp';

  async function nativeDevice(): Promise<{
    plugin: FakeNativeStorage;
    storage: CoquiStorage;
    books: ReturnType<typeof createNativeBookFileStore>;
    journal: RestoreJournal;
    progress: ProgressStorage;
  }> {
    const { plugin } = await device();
    const storage = await openNativeStorage(plugin);
    const books = createNativeBookFileStore(plugin);
    const journal = createNativeRestoreJournal(plugin);
    const progress = onPhone({ storage, books, journal });
    return { plugin, storage, books, journal, progress };
  }

  it('is deleted before the final journal and foreign files stay untouched', async () => {
    const { plugin, journal, progress } = await nativeDevice();
    await journal.write('live');
    plugin.supportFiles.set(stagedName, JSON.stringify(before));
    plugin.supportFiles.set('notes.txt', 'foreign');
    plugin.supportFiles.set('coqui_restore_journal.json.manual.tmp', 'foreign');
    let finalJournalDuringStagedDelete: string | null = null;
    plugin.fail = (call) => {
      if (call === `journalDeleteStaging ${stagedName}`) {
        finalJournalDuringStagedDelete = plugin.journal;
      }
      return null;
    };
    await progress.eraseAll();
    expect(finalJournalDuringStagedDelete).toBe('live');
    expect(await journal.read()).toBeNull();
    expect([...plugin.supportFiles.keys()]).toEqual([
      'notes.txt',
      'coqui_restore_journal.json.manual.tmp',
    ]);
  });

  it('that stays after a failed staged delete fails start over', async () => {
    const { plugin, storage, books, journal, progress } = await nativeDevice();
    await journal.write('live');
    plugin.supportFiles.set(stagedName, JSON.stringify(before));
    plugin.fail = (call) =>
      call === `journalDeleteStaging ${stagedName}` ? pluginError('IO', 'busy') : null;
    await expect(progress.eraseAll()).rejects.toMatchObject({
      name: 'ErasureIncompleteError',
      remainingKeys: [],
      remainingBooks: [`journal-staging:${stagedName}`],
    });
    await expect(journal.clear()).rejects.toThrow('busy');
    expect(await journal.read()).toBeNull();
    // The final record is gone, so normal writes are not left wedged.
    await storage.progress.write('coqui.shared.v1', 'fresh');
    await books.writeBook('a', 'fresh');
  });

  it('whose listing fails rejects start over', async () => {
    const { plugin, progress } = await nativeDevice();
    plugin.supportFiles.set(stagedName, JSON.stringify(before));
    plugin.fail = (call) =>
      call === 'journalListStaging' ? pluginError('IO', 'no support listing') : null;
    await expect(progress.eraseAll()).rejects.toThrow('no support listing');
  });

  it.each(['passes', 'fails'])(
    'refuses writes while the last listing runs, and takes them again when it %s',
    async (outcome) => {
      const { plugin, storage, books, progress } = await nativeDevice();
      const list = plugin.journalStagingNames.bind(plugin);
      let reached = (): void => undefined;
      const listing = new Promise<void>((resolve) => (reached = resolve));
      let release = (): void => undefined;
      const held = new Promise<void>((resolve) => (release = resolve));
      plugin.journalStagingNames = async () => {
        reached();
        await held;
        if (outcome === 'fails') throw pluginError('IO', 'no support listing');
        return list();
      };

      const erased = progress.eraseAll().then(
        () => 'passes',
        () => 'fails',
      );
      await listing;
      await expect(storage.progress.write('coqui.shared.v1', 'autosave')).rejects.toThrow(
        'writes are suspended',
      );
      await expect(books.writeBook('a', 'autosave')).rejects.toThrow('writes are suspended');
      release();

      expect(await erased).toBe(outcome);
      expect(plugin.prefs.has('coqui.shared.v1')).toBe(false);
      expect(plugin.files.size).toBe(0);
      await storage.progress.write('coqui.shared.v1', 'fresh');
      await books.writeBook('a', 'fresh');
    },
  );

  it('does not roll back a committed restore when only staged cleanup fails', async () => {
    const { plugin, storage, books, journal, progress } = await nativeDevice();
    plugin.supportFiles.set(stagedName, JSON.stringify(before));
    plugin.fail = (call) =>
      call === `journalDeleteStaging ${stagedName}` ? pluginError('IO', 'busy') : null;

    await progress.replaceAll(next);
    expect(await progress.snapshot()).toEqual(next);
    expect(await journal.read()).toBeNull();
    expect(plugin.supportFiles.has(stagedName)).toBe(true);
    await storage.progress.write('coqui.shared.v1', 'after commit');
    await books.writeBook('c', 'after commit');

    // The next eraseAll reports the leftover staged journal until it can be deleted.
    await expect(progress.eraseAll()).rejects.toMatchObject({
      name: 'ErasureIncompleteError',
      remainingBooks: [`journal-staging:${stagedName}`],
    });
    plugin.fail = () => null;
    await progress.eraseAll();
    expect(plugin.supportFiles.size).toBe(0);
  });

  it('does not fail a verified rollback commit when only staged cleanup fails', async () => {
    const { plugin, storage, journal, progress } = await nativeDevice();
    const start = state(plugin);
    plugin.supportFiles.set(stagedName, 'earlier');
    let failedWrite = false;
    plugin.fail = (call) => {
      if (call === 'booksWrite 63.book' && !failedWrite) {
        failedWrite = true;
        return pluginError('IO', 'disk');
      }
      if (call === `journalDeleteStaging ${stagedName}`) return pluginError('IO', 'busy');
      return null;
    };

    await expect(progress.replaceAll(next)).rejects.toMatchObject({
      name: 'RestoreFailedError',
      rolledBack: true,
    });
    expect(state(plugin)).toEqual(start);
    expect(await journal.read()).toBeNull();
    expect(plugin.supportFiles.has(stagedName)).toBe(true);
    await storage.progress.write('coqui.shared.v1', 'after rollback');
  });
});
