// @vitest-environment node
// A run that is over writes nothing: after a restart, after a failed start, and after a restore
// or an erase that could not be verified.
import { languageProgressKey, SPANISH, supportsBookIdListing } from '@coqui/contracts';
import {
  createNativeBookFileStore,
  openNativeStorage,
  type NativeStoragePlugin,
} from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import type { IntentInbox } from '../src/start/intents.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave, SEED_NOW } from './helpers.ts';

const intents: IntentInbox = { take: () => () => undefined, close: () => undefined };
const options = (restart: () => void = () => undefined) => ({
  navigator: fakeNavigator,
  intents,
  restart,
});
const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const SHARED = 'coqui.shared.v1';
const LEGACY = 'coqui.palabras.v1';
const settle = () => new Promise((done) => setTimeout(done, 0));
const quietly = () => vi.spyOn(console, 'error').mockImplementation(() => undefined);

const seeded = (money = 40): MemoryStorage => {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money })));
  return memory;
};

const contents = (memory: MemoryStorage) => Object.fromEntries(memory.values);
const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);

/** A promise and the way to settle it. */
function deferred() {
  let resolve: () => void = () => undefined;
  let reject: (error: Error) => void = () => undefined;
  const promise = new Promise<void>((done, fail) => {
    resolve = done;
    reject = fail;
  });
  return { promise, resolve, reject };
}

/** Writes through everything of a run that can write. */
function play(run: CoquiRun, word: string): void {
  run.engine.dispatch({ type: 'setQuietMode', enabled: true });
  words(run).markMet(word);
  void run.services.keyValueStore.write('note', word);
  void run.services.bookFileStore.writeBook('late', word);
  void run.services.bookFileStore.deleteBook('one');
  run.services.progressStore.markRead('late');
}

async function ready(controller: RunController): Promise<CoquiRun> {
  await vi.waitFor(() => {
    expect(controller.get().phase).toBe('ready');
  });
  const state = controller.get();
  if (state.phase !== 'ready') throw new Error('not ready');
  return state.run;
}

/** The phone's preferences, with writes a test can hold or refuse. */
function fakePrefs(initial: Readonly<Record<string, string>> = {}) {
  const values = new Map(Object.entries(initial));
  const holds = new Map<string, ReturnType<typeof deferred>>();
  const sets: string[] = [];
  const plugin = {
    prefsGetAll: () => Promise.resolve({ entries: Object.fromEntries(values) }),
    prefsKeys: () => Promise.resolve({ keys: [...values.keys()] }),
    prefsFlush: () => Promise.resolve(),
    prefsSet: async ({ key, value }: { key: string; value: string }) => {
      sets.push(key);
      await holds.get(key)?.promise;
      values.set(key, value);
    },
    prefsRemove: ({ key }: { key: string }) => {
      values.delete(key);
      return Promise.resolve();
    },
  } as unknown as NativeStoragePlugin;
  return {
    values,
    sets,
    hold(key: string) {
      const held = deferred();
      holds.set(key, held);
      return held;
    },
    release(key: string) {
      holds.delete(key);
    },
    plugin,
  };
}

/** The phone's book files. */
function fakeBookPlugin() {
  const files = new Map<string, string>();
  const plugin = {
    booksWrite: ({ fileName, content }: { fileName: string; content: string }) => {
      files.set(fileName, content);
      return Promise.resolve();
    },
    booksRead: ({ fileName }: { fileName: string }) =>
      Promise.resolve({ content: files.get(fileName) ?? null }),
    booksDelete: ({ fileName }: { fileName: string }) => {
      files.delete(fileName);
      return Promise.resolve();
    },
    booksList: () => Promise.resolve({ fileNames: [...files.keys()], stagingNames: [] }),
    booksDeleteStaging: () => Promise.resolve(),
  } as unknown as NativeStoragePlugin;
  return { files, plugin };
}

describe('a run that is over', { timeout: 30000 }, () => {
  it('cannot bring back what the next run erased', async () => {
    const memory = seeded();
    const restart = vi.fn();
    const fake = fakeHost({ storage: memory });
    const spanish = await startCoqui(fake.host, options(restart));
    words(spanish).markMet('perro');
    const old = words(spanish);
    spanish.extras.progressStores.currentLanguageCode = 'fr';
    await spanish.dispose();

    const french = await startCoqui(fake.host, options());
    await french.extras.progressBackup.eraseAll();
    const erased = contents(memory);

    old.markMet('gato');
    play(spanish, 'pez');
    await spanish.flush();
    await settle();
    expect(contents(memory)).toEqual(erased);
    expect([...memory.values.values()].join()).not.toMatch(/perro|gato|pez/);
    await french.dispose();
  });

  it('cannot write a book over the restored one', async () => {
    const native = fakeBookPlugin();
    const fake = fakeHost({ storage: seeded() });
    const host: Host = { ...fake.host, createBooks: () => createNativeBookFileStore(native.plugin) };
    const first = await startCoqui(host, options());
    await first.services.bookFileStore.writeBook('one', 'restored');
    const file = await first.extras.progressBackup.makeFile();
    await first.services.bookFileStore.writeBook('one', 'newer');
    await first.extras.progressBackup.restore(file);
    await first.dispose();

    const next = await startCoqui(host, options());
    await expect(next.services.bookFileStore.readBook('one')).resolves.toBe('restored');
    await first.services.bookFileStore.writeBook('one', 'late');
    await first.services.bookFileStore.deleteBook('one');
    await expect(next.services.bookFileStore.readBook('one')).resolves.toBe('restored');
    await next.dispose();
  });

  it('keeps what callers look for on the book store', async () => {
    const { host } = fakeHost({ storage: seeded() });
    const run = await startCoqui(host, options());
    const books = run.services.bookFileStore;
    await books.writeBook('one', 'text');
    expect(supportsBookIdListing(books)).toBe(true);
    if (supportsBookIdListing(books)) await expect(books.bookIds()).resolves.toEqual(['one']);
    await books.deleteBook('one');
    await expect(books.readBook('one')).resolves.toBeNull();
    await run.dispose();
  });

  it('can neither restore nor erase', async () => {
    quietly();
    const memory = seeded();
    const fake = fakeHost({ storage: memory });
    const restart = vi.fn();
    const first = await startCoqui(fake.host, options(restart));
    const file = await first.extras.progressBackup.makeFile();
    await first.dispose();
    memory.setItem(saveKey, encodeSave(makeSave({ money: 1 })));
    const before = contents(memory);

    await expect(first.extras.progressBackup.restore(file)).rejects.toThrow();
    await expect(first.extras.progressBackup.eraseAll()).rejects.toThrow();
    expect(contents(memory)).toEqual(before);
    expect(restart).not.toHaveBeenCalled();
  });

  it('closes only when the writes under way are done', async () => {
    const native = fakePrefs({ [saveKey]: encodeSave(makeSave()) });
    const fake = fakeHost();
    const host: Host = { ...fake.host, openStorage: () => openNativeStorage(native.plugin) };
    const run = await startCoqui(host, options());
    const held = native.hold('coqui.app.note');
    void run.services.keyValueStore.write('note', 'slow');
    let closed = false;
    const closing = run.dispose().then(() => {
      closed = true;
    });
    for (let i = 0; i < 10; i += 1) await settle();
    expect(closed).toBe(false);
    held.resolve();
    await closing;
    expect(native.values.get('coqui.app.note')).toBe('slow');
  });
});

describe('a start that fails with migration writes under way', { timeout: 30000 }, () => {
  // The old single-language save, with one word met and one day studied.
  const old = new ProgressStores(new FakeKeyValueStore(), new FakeClock(SEED_NOW));
  old.forLanguage(SPANISH).markMet('perro');
  const legacy = JSON.stringify({
    ...(JSON.parse(old.forLanguage(SPANISH).export()) as object),
    dias: { '2026-11-01': 1 },
  });
  const offline = (host: Host) => {
    const state = { fail: true };
    const readText = (path: string) =>
      state.fail && path.startsWith('historia/')
        ? Promise.reject(new Error('offline'))
        : host.readText(path);
    return { state, host: { ...host, readText } };
  };

  it('says so only when they are done, and the next try finds them', async () => {
    quietly();
    const native = fakePrefs({ [LEGACY]: legacy });
    const fake = fakeHost();
    const { state, host } = offline({
      ...fake.host,
      openStorage: () => openNativeStorage(native.plugin),
    });
    const held = native.hold(wordsKey);
    const controller = createRunController(host, { navigator: fakeNavigator });
    controller.start();
    for (let i = 0; i < 20; i += 1) await settle();
    // Trying again is not offered while the first try is still writing.
    expect(controller.get().phase).toBe('loading');

    native.release(wordsKey);
    held.resolve();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('failed');
    });
    const sets = native.sets.length;
    for (let i = 0; i < 20; i += 1) await settle();
    expect(native.sets).toHaveLength(sets);

    state.fail = false;
    controller.retry();
    const run = await ready(controller);
    expect(words(run).word('perro')).not.toBeNull();
    expect(native.values.get(wordsKey)).toContain('perro');
    expect(native.values.get(SHARED)).toContain('2026-11-01');
    await run.dispose();
  });

  it.each([wordsKey, SHARED])('finishes a migration that lost %s', async (lost) => {
    quietly();
    const native = fakePrefs({ [LEGACY]: legacy });
    const fake = fakeHost();
    const { state, host } = offline({
      ...fake.host,
      openStorage: () => openNativeStorage(native.plugin),
    });
    const held = native.hold(lost);
    const controller = createRunController(host, { navigator: fakeNavigator });
    controller.start();
    await vi.waitFor(() => {
      expect(native.sets).toContain(lost);
    });
    held.reject(new Error('the write was interrupted'));
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('failed');
    });
    expect(native.values.has(lost)).toBe(false);

    native.release(lost);
    state.fail = false;
    controller.retry();
    const run = await ready(controller);
    await run.flush();
    expect(native.values.get(wordsKey)).toContain('perro');
    expect(native.values.get(SHARED)).toContain('2026-11-01');
    await run.dispose();
  });
});

describe('a restore or an erase that could not be verified', { timeout: 30000 }, () => {
  /** A run under its controller, and what each try of it can write. */
  async function running() {
    const memory = seeded();
    const fake = fakeHost({ storage: memory });
    const journal = fake.journal;
    const controller = createRunController(fake.host, { navigator: fakeNavigator });
    controller.start();
    const run = await ready(controller);
    const file = await run.extras.progressBackup.makeFile();
    return { ...fake, memory, journal, controller, run, file };
  }

  it('starts again from storage and saves from then on', async () => {
    const { controller, run, file, journal, memory } = await running();
    vi.spyOn(journal, 'read').mockRejectedValueOnce(new Error('the journal cannot be read'));
    await expect(run.extras.progressBackup.restore(file)).rejects.toMatchObject({
      name: 'BackupFileError',
    });
    await vi.waitFor(() => {
      const state = controller.get();
      expect(state.phase === 'ready' && state.run !== run).toBe(true);
    });
    const next = await ready(controller);
    words(next).markMet('perro');
    await next.flush();
    expect(memory.getItem(wordsKey)).toContain('perro');
    await next.dispose();
  });

  it('keeps nothing in the old run, and offers to try again while recovery fails', async () => {
    quietly();
    const { controller, run, file, journal, memory } = await running();
    const reading = deferred();
    let reached = false;
    const read = vi.spyOn(journal, 'read').mockImplementation(async () => {
      reached = true;
      await reading.promise;
      return null;
    });
    const refused = expect(run.extras.progressBackup.restore(file)).rejects.toMatchObject({
      name: 'BackupFileError',
    });
    await vi.waitFor(() => {
      expect(reached).toBe(true);
    });
    // Held while the restore works, and dropped when it cannot be verified.
    play(run, 'gato');
    reading.reject(new Error('unreadable'));
    await refused;
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('failed');
    });
    expect(memory.getItem(wordsKey) ?? '').not.toContain('gato');

    read.mockRestore();
    controller.retry();
    const next = await ready(controller);
    words(next).markMet('perro');
    await next.flush();
    expect(memory.getItem(wordsKey)).toContain('perro');
    await next.dispose();
  });
});
