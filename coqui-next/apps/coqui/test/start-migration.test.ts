// @vitest-environment node
// The one-time copy of an old learner's progress out of `coqui.palabras.v1`: nothing runs on an
// empty store when the copy did not reach storage.
import {
  LEGACY_PALABRAS_KEY,
  languageProgressKey,
  SHARED_PROGRESS_KEY,
  SPANISH,
} from '@coqui/contracts';
import { openNativeStorage, type NativeStoragePlugin } from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import { createRunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import type { IntentInbox } from '../src/start/intents.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { SEED_NOW } from './helpers.ts';

const intents: IntentInbox = { take: () => () => undefined, close: () => undefined };
const options = () => ({ navigator: fakeNavigator, intents, restart: () => undefined });
const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));

/** What the old app kept: its whole progress under one key. */
function legacyProgress(words: readonly string[]): string {
  const store = new ProgressStores(
    new FakeKeyValueStore(),
    new FakeClock(SEED_NOW),
  ).forLanguage(SPANISH);
  for (const word of words) store.markMet(word);
  return store.export();
}

const LEGACY = legacyProgress(['perro']);

/** A phone's preferences, which can refuse to take a key. */
function fakePreferences(seed: Readonly<Record<string, string>> = {}) {
  const entries = new Map(Object.entries(seed));
  const sets: string[] = [];
  let refuses: (key: string) => boolean = () => false;
  const plugin = {
    prefsGetAll: () => Promise.resolve({ entries: Object.fromEntries(entries) }),
    prefsKeys: () => Promise.resolve({ keys: [...entries.keys()] }),
    prefsSet: ({ key, value }: { key: string; value: string }) => {
      sets.push(key);
      if (refuses(key)) return Promise.reject(new Error('the preferences cannot be written'));
      entries.set(key, value);
      return Promise.resolve();
    },
    prefsRemove: ({ key }: { key: string }) => {
      entries.delete(key);
      return Promise.resolve();
    },
    prefsFlush: () => Promise.resolve(),
  } as unknown as NativeStoragePlugin;
  return {
    plugin,
    entries,
    sets,
    refuse(when: (key: string) => boolean): void {
      refuses = when;
    },
    /** Refuses the next write, whatever it is, and no other. */
    refuseOnce(): void {
      let done = false;
      refuses = () => {
        const first = !done;
        done = true;
        return first;
      };
    },
  };
}

function phone(seed: Readonly<Record<string, string>>) {
  const preferences = fakePreferences(seed);
  const fake = fakeHost();
  const openStorage = vi.fn(() => openNativeStorage(preferences.plugin));
  const host: Host = { ...fake.host, openStorage };
  return { ...fake, host, preferences, openStorage };
}

/** A browser's storage with room for `quota` characters. */
class SmallStorage extends MemoryStorage {
  quota = Number.POSITIVE_INFINITY;

  used(): number {
    let used = 0;
    for (const [key, value] of this.values) used += key.length + value.length;
    return used;
  }

  override setItem(key: string, value: string): void {
    const old = this.values.get(key);
    const freed = old === undefined ? 0 : key.length + old.length;
    if (this.used() - freed + key.length + value.length > this.quota) {
      throw new DOMException('the storage is full', 'QuotaExceededError');
    }
    super.setItem(key, value);
  }
}

/** A browser whose old save is far bigger than the room left, which still takes a small record. */
function fullBrowser() {
  const memory = new SmallStorage();
  const words = Array.from({ length: 30 }, (_, index) => `palabra_${String(index)}`);
  const legacy = legacyProgress(['perro', ...words]);
  memory.setItem(LEGACY_PALABRAS_KEY, legacy);
  memory.quota = memory.used() + 1000;
  return { ...fakeHost({ storage: memory }), memory, legacy };
}

const knows = (run: CoquiRun, word: string): boolean =>
  run.extras.progressStores.forLanguage(SPANISH).word(word) !== null;

/** As the app closes and opens: it leaves the screen, is closed, and starts cold. */
async function reopen(run: CoquiRun, host: Host): Promise<CoquiRun> {
  await run.flush();
  await run.dispose();
  return startCoqui(host, options());
}

beforeEach(() => {
  vi.spyOn(console, 'error').mockImplementation(() => undefined);
});

describe('a phone whose copy of the old progress fails', () => {
  it('copies it again on its own after one failed write', async () => {
    const { host, preferences, openStorage } = phone({ [LEGACY_PALABRAS_KEY]: LEGACY });
    preferences.refuseOnce();
    let run = await startCoqui(host, options());
    expect(knows(run, 'perro')).toBe(true);
    expect(openStorage).toHaveBeenCalledTimes(2);

    run = await reopen(run, host);
    expect(knows(run, 'perro')).toBe(true);
    expect(preferences.entries.get(LEGACY_PALABRAS_KEY)).toBe(LEGACY);
    await run.dispose();
  });

  it.each([
    ['the Spanish record', wordsKey],
    ['the shared record', SHARED_PROGRESS_KEY],
  ])('does not start while %s cannot be written, and leaves the old one', async (_name, key) => {
    const { host, preferences, openStorage, audioDispose } = phone({
      [LEGACY_PALABRAS_KEY]: LEGACY,
    });
    preferences.refuse((written) => written === key);
    await expect(startCoqui(host, options())).rejects.toMatchObject({
      name: 'MigrationIncompleteError',
    });
    await settle();
    expect(openStorage).toHaveBeenCalledTimes(2);
    expect(preferences.entries.get(LEGACY_PALABRAS_KEY)).toBe(LEGACY);
    expect(preferences.entries.has(key)).toBe(false);
    // Only the migration wrote: nothing of the app did, and nothing of the Town.
    expect(
      preferences.sets.filter((one) => one !== wordsKey && one !== SHARED_PROGRESS_KEY),
    ).toEqual([]);
    expect(audioDispose).not.toHaveBeenCalled();

    preferences.refuse(() => false);
    const run = await startCoqui(host, options());
    expect(knows(run, 'perro')).toBe(true);
    await run.dispose();
  });

  it('is judged the same when the current language is not Spanish', async () => {
    const shared = JSON.stringify({ idioma: 'fr', v: 1 });
    const { host, preferences } = phone({
      [LEGACY_PALABRAS_KEY]: LEGACY,
      [SHARED_PROGRESS_KEY]: shared,
    });
    preferences.refuse((key) => key === wordsKey);
    await expect(startCoqui(host, options())).rejects.toMatchObject({
      name: 'MigrationIncompleteError',
    });
    expect(preferences.entries.get(SHARED_PROGRESS_KEY)).toBe(shared);
    expect(preferences.entries.get(LEGACY_PALABRAS_KEY)).toBe(LEGACY);
  });

  it("keeps the words through the app's own backup once it has recovered", async () => {
    const { host, preferences } = phone({ [LEGACY_PALABRAS_KEY]: LEGACY });
    preferences.refuseOnce();
    let run = await startCoqui(host, options());
    const file = await run.extras.progressBackup.makeFile();
    await run.extras.progressBackup.restore(file);
    run = await reopen(run, host);
    expect(knows(run, 'perro')).toBe(true);
    expect(preferences.entries.get(wordsKey)).toContain('perro');
    await run.dispose();
  });
});

describe('a browser with no room for the copy', () => {
  it('does not start, keeps the old progress, and copies it once there is room', async () => {
    const { host, memory, legacy } = fullBrowser();
    await expect(startCoqui(host, options())).rejects.toMatchObject({
      name: 'MigrationIncompleteError',
    });
    await settle();
    expect(memory.getItem(LEGACY_PALABRAS_KEY)).toBe(legacy);
    expect(memory.getItem(wordsKey)).toBeNull();
    expect(
      [...memory.values.keys()].filter(
        (key) => key !== LEGACY_PALABRAS_KEY && key !== SHARED_PROGRESS_KEY,
      ),
    ).toEqual([]);

    memory.quota = Number.POSITIVE_INFINITY;
    let run = await startCoqui(host, options());
    expect(knows(run, 'perro')).toBe(true);
    run = await reopen(run, host);
    expect(knows(run, 'perro')).toBe(true);
    await run.dispose();
  });

  it('says what happened, and tries again from the button', async () => {
    const { host, memory } = fullBrowser();
    const controller = createRunController(host, { navigator: fakeNavigator });
    controller.start();
    await vi.waitFor(() => {
      expect(controller.get()).toEqual({ phase: 'failed', reason: 'progress' });
    });

    memory.quota = Number.POSITIVE_INFINITY;
    controller.retry();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('ready');
    });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    expect(knows(state.run, 'perro')).toBe(true);
    await state.run.dispose();
  });
});

describe('a start with nothing wrong in the copy', () => {
  const migrated = { [LEGACY_PALABRAS_KEY]: LEGACY, [wordsKey]: LEGACY };

  it.each<readonly [string, Readonly<Record<string, string>>]>([
    ['an old learner', { [LEGACY_PALABRAS_KEY]: LEGACY }],
    ['old progress that is not JSON', { [LEGACY_PALABRAS_KEY]: '{not json' }],
    ['a learner already moved over', { ...migrated, [SHARED_PROGRESS_KEY]: '{"v":1}' }],
    ['a learner moved over without the shared record', migrated],
    ['a new learner', {}],
    ['an empty old record', { [LEGACY_PALABRAS_KEY]: '' }],
  ])('%s starts at the first try', async (_name, seed) => {
    const { host, openStorage } = phone(seed);
    const run = await startCoqui(host, options());
    expect(openStorage).toHaveBeenCalledOnce();
    await run.dispose();
  });
});
