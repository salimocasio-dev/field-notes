// @vitest-environment node
import { SPANISH, townSaveToJson } from '@coqui/contracts';
import { openWebStorage } from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock } from '@coqui/testing';
import { describe, expect, it, vi } from 'vitest';

import { startCoqui } from '../src/start/start.ts';
import type { IntentInbox } from '../src/start/intents.ts';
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

const seeded = (money = 77): MemoryStorage => {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money })));
  return memory;
};

const contents = (memory: MemoryStorage) => new Map(memory.values);

describe('start', () => {
  it('builds every service on the one book store', async () => {
    const { host, books } = fakeHost();
    const written = vi.spyOn(books, 'writeBook');
    const run = await startCoqui(host, options());
    // Behind the run's gate, but the very object `ProgressStorage` holds.
    await run.services.bookFileStore.writeBook('one', 'text');
    expect(written).toHaveBeenCalledWith('one', 'text');
    expect(written.mock.contexts[0]).toBe(books);
    expect(run.services.language.code).toBe('es');
    expect(run.services.townEngine).toBe(run.engine);
    expect(run.services.townStageFactory).toBe(host.stageFactory);
    expect(run.shellNames.town(run.services.language)).not.toBe('');
    expect(run.services.courseCatalog.places.length).toBeGreaterThan(0);
    await run.dispose();
  });

  it('loads the saved town and leaves it as it was', async () => {
    const memory = seeded();
    const before = memory.getItem(saveKey);
    const { host } = fakeHost({ storage: memory });
    const run = await startCoqui(host, options());
    expect(run.engine.state.money).toBe(77);
    await run.flush();
    await run.dispose();
    expect(memory.getItem(saveKey)).toBe(before);
  });

  it('writes no town save before there is a character', async () => {
    const { host, memory } = fakeHost();
    const run = await startCoqui(host, options());
    await run.flush();
    await run.dispose();
    expect(memory.getItem(saveKey)).toBeNull();
  });

  it('keeps the save, and makes no audio, when the content cannot be read', async () => {
    const memory = seeded();
    const before = contents(memory);
    const { host, audioOptions } = fakeHost({ storage: memory });
    const broken = { ...host, readText: () => Promise.reject(new Error('offline')) };
    await expect(startCoqui(broken, options())).rejects.toThrow('offline');
    expect(contents(memory)).toEqual(before);
    expect(audioOptions).toHaveLength(0);
  });

  it('undoes an interrupted restore before anything reads progress', async () => {
    const memory = seeded(5);
    const { host, journal } = fakeHost({ storage: memory });
    await journal.write(
      JSON.stringify({
        version: 1,
        previous: { keys: { [saveKey]: encodeSave(makeSave({ money: 99 })) }, books: {} },
        target: { keys: [saveKey], books: [] },
      }),
    );
    const run = await startCoqui(host, options());
    expect(run.engine.state.money).toBe(99);
    expect(await journal.read()).toBeNull();
    await run.dispose();
  });

  it('writes what is held back when the app leaves the screen', async () => {
    const { host, lifecycle, memory } = fakeHost();
    const run = await startCoqui(host, options());
    run.extras.progressStores.forLanguage(SPANISH).markMet('perro');
    lifecycle.move('background');
    await vi.waitFor(() => {
      expect([...memory.values.values()].join()).toContain('perro');
    });
    await run.dispose();
  });

  it('starts again after erasing, and writes nothing of the old progress', async () => {
    const memory = seeded();
    const restart = vi.fn();
    const { host } = fakeHost({ storage: memory });
    const run = await startCoqui(host, options(restart));
    run.extras.progressStores.forLanguage(SPANISH).markMet('perro');
    await run.extras.progressBackup.eraseAll();
    expect(restart).toHaveBeenCalledOnce();
    await run.flush();
    await run.dispose();
    expect([...memory.values.keys()].filter((key) => key.startsWith('coqui.'))).toEqual([]);
  });

  it('starts again after a restore, and leaves the restored progress alone', async () => {
    const memory = seeded(40);
    const restart = vi.fn();
    const { host } = fakeHost({ storage: memory });
    const first = await startCoqui(host, options());
    const file = await first.extras.progressBackup.makeFile();
    await first.dispose();

    memory.setItem(saveKey, encodeSave(makeSave({ money: 1 })));
    const run = await startCoqui(host, options(restart));
    await run.extras.progressBackup.restore(file);
    expect(restart).toHaveBeenCalledOnce();
    run.extras.progressStores.forLanguage(SPANISH).markMet('perro');
    await run.flush();
    await run.dispose();
    expect(JSON.parse(memory.getItem(saveKey) ?? '{}')).toEqual(townSaveToJson(makeSave({ money: 40 })));
  });

  it('starts again for a new language, and then has that language', async () => {
    const memory = seeded();
    const restart = vi.fn();
    const { host } = fakeHost({ storage: memory });
    const run = await startCoqui(host, options(restart));
    run.extras.progressStores.currentLanguageCode = 'fr';
    await vi.waitFor(() => {
      expect(restart).toHaveBeenCalled();
    });
    await run.dispose();

    const french = await startCoqui(host, options());
    expect(french.services.language.code).toBe('fr');
    expect(french.services.courseCatalog.places).toEqual([]);
    await french.dispose();
    // The Spanish town is its own.
    expect(memory.getItem(saveKey)).not.toBeNull();
  });

  it('reads the language chosen before', async () => {
    const memory = new MemoryStorage();
    const stores = new ProgressStores(openWebStorage(memory).progress, new FakeClock(SEED_NOW));
    stores.currentLanguageCode = 'ar';
    await stores.flush();
    stores.dispose();
    const { host } = fakeHost({ storage: memory });
    const run = await startCoqui(host, options());
    expect(run.services.language.code).not.toBe(SPANISH.code);
    expect(run.extras.townPack.packCode).toBe('ar');
    await run.dispose();
  });

  it('gives no calls before billing, and closes the audio with the run', async () => {
    const { host, audioDispose } = fakeHost();
    const run = await startCoqui(host, options());
    expect(run.services.appInfo.callsAllowed).toBe(false);
    await run.dispose();
    expect(audioDispose).toHaveBeenCalledOnce();
  });

  it('finds a clip in the course', async () => {
    const { host, audioOptions } = fakeHost();
    const run = await startCoqui(host, options());
    const clipInfo = audioOptions[0]?.clipInfo;
    expect(clipInfo?.('no such clip')).toBeNull();
    const catalog = run.services.courseCatalog;
    const stories = catalog.places.flatMap((place) => place.stories);
    const [line] = await catalog.linesWith('a', stories, 1);
    expect(clipInfo?.(line?.clipId ?? '')?.url).toMatch(/^historia\/audio\//);
    await run.dispose();
  });
});
