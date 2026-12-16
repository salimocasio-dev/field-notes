// @vitest-environment node
// Browser only: a tab never writes over what another tab saved. Two runs share one storage.
import { languageProgressKey, SPANISH } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import type { CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';

const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));

const stops: RunController[] = [];

beforeEach(() => {
  // The browser's Web Locks, which a restore and an erase need.
  let tail: Promise<unknown> = Promise.resolve();
  vi.stubGlobal('navigator', {
    locks: {
      request: (_name: string, _options: unknown, work: () => Promise<unknown>) => {
        const next = tail.then(work);
        tail = next.catch(() => undefined);
        return next;
      },
    },
  });
});

afterEach(async () => {
  for (const controller of stops.splice(0)) {
    const state = controller.get();
    if (state.phase === 'ready') await state.run.dispose();
  }
  vi.unstubAllGlobals();
});

const contents = (memory: MemoryStorage) => Object.fromEntries(memory.values);

function seeded(money = 40): MemoryStorage {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money })));
  return memory;
}

type Browser = ReturnType<typeof fakeBrowser>;

/** A tab of `browser` with the app running in it. `runs` counts its starts. */
async function openTab(browser: Browser) {
  const fake = fakeHost({ browser });
  const controller = createRunController(fake.host, { navigator: fakeNavigator });
  stops.push(controller);
  let runs = 0;
  let seen = 0;
  controller.subscribe(() => {
    const state = controller.get();
    if (state.phase === 'ready' && state.number !== seen) {
      seen = state.number;
      runs += 1;
    }
  });
  const ready = async (): Promise<CoquiRun> => {
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('ready');
    });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    return state.run;
  };
  controller.start();
  const run = await ready();
  return { ...fake, controller, run, ready, runs: () => runs };
}

const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);

/** Time for a restart to happen, if one is coming. */
async function quiet(): Promise<void> {
  for (let i = 0; i < 20; i += 1) await settle();
}

describe('two tabs', () => {
  it('do not let an idle one write over what the other saved', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    const b = await openTab(browser);
    words(b.run).markMet('perro');
    await b.run.flush();
    const saved = contents(browser.memory);
    expect(saved[wordsKey]).toContain('perro');

    // Before the storage events arrive: the comparison alone has to hold.
    a.lifecycle.move('background');
    await quiet();
    expect(contents(browser.memory)).toEqual(saved);
    // Off the screen it waits.
    expect(a.runs()).toBe(1);

    a.lifecycle.move('active');
    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
    expect(words(await a.ready()).word('perro')).not.toBeNull();
    expect(contents(browser.memory)).toEqual(saved);
  });

  it('start a visible tab again as soon as it hears of the other', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    const b = await openTab(browser);
    words(b.run).markMet('perro');
    await b.run.flush();
    const saved = contents(browser.memory);
    browser.deliver();
    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
    await quiet();
    browser.deliver();
    await quiet();
    expect([a.runs(), b.runs()]).toEqual([2, 1]);
    expect(words(await a.ready()).word('perro')).not.toBeNull();
    expect(contents(browser.memory)).toEqual(saved);
  });

  it('keep what the first one saved when both changed something', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    const b = await openTab(browser);
    const old = words(a.run);
    words(b.run).markMet('perro');
    await b.run.flush();
    old.markMet('gato');
    await quiet();
    const stored = browser.memory.getItem(wordsKey);
    expect(stored).toContain('perro');
    expect(stored).not.toContain('gato');

    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
    // The old run writes nothing more.
    old.markMet('pez');
    void a.run.services.keyValueStore.write('note', 'old');
    await quiet();
    expect(browser.memory.getItem(wordsKey)).not.toContain('pez');
    expect(browser.memory.getItem('coqui.app.note')).toBeNull();
    // The new one does.
    const next = await a.ready();
    words(next).markMet('pato');
    await next.flush();
    expect(browser.memory.getItem(wordsKey)).toContain('pato');
    expect(browser.memory.getItem(wordsKey)).toContain('perro');
  });

  it('do not let one bring back what the other erased', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    words(a.run).markMet('perro');
    await a.run.flush();
    const b = await openTab(browser);
    await b.run.extras.progressBackup.eraseAll();
    await b.ready();

    a.lifecycle.move('background');
    words(a.run).markMet('gato');
    await quiet();
    expect([...browser.memory.values.values()].join()).not.toMatch(/perro|gato/);
    a.lifecycle.move('active');
    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
    expect(words(await a.ready()).word('perro')).toBeNull();
  });

  it('do not let one write over what the other restored', async () => {
    const browser = fakeBrowser(seeded(40));
    const a = await openTab(browser);
    const file = await a.run.extras.progressBackup.makeFile();
    a.run.engine.dispatch({ type: 'setQuietMode', enabled: true });
    words(a.run).markMet('perro');
    await a.run.flush();
    const b = await openTab(browser);
    await b.run.extras.progressBackup.restore(file);
    await b.ready();
    const restored = contents(browser.memory);

    a.lifecycle.move('background');
    words(a.run).markMet('gato');
    await quiet();
    expect(contents(browser.memory)).toEqual(restored);
    a.lifecycle.move('active');
    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
    await quiet();
    expect(words(await a.ready()).word('perro')).toBeNull();
    expect(contents(browser.memory)).toEqual(restored);
  });

  it('take a cleared storage as another tab having written', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    browser.open().storage.clear();
    browser.deliver();
    await vi.waitFor(() => {
      expect(a.runs()).toBe(2);
    });
  });

  it('write nothing by starting, so they never start each other in a loop', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    words(a.run).markMet('perro');
    await a.run.flush();
    browser.deliver();

    const written = vi.spyOn(browser.memory, 'setItem');
    const removed = vi.spyOn(browser.memory, 'removeItem');
    const b = await openTab(browser);
    expect(written).not.toHaveBeenCalled();
    for (const tab of [a, b, a, b]) {
      tab.lifecycle.move('background');
      await quiet();
      browser.deliver();
      tab.lifecycle.move('active');
      await quiet();
    }
    expect(written).not.toHaveBeenCalled();
    expect(removed).not.toHaveBeenCalled();
    expect([a.runs(), b.runs()]).toEqual([1, 1]);
  });

  it('settle down when a fresh learner has both open', async () => {
    const browser = fakeBrowser();
    const a = await openTab(browser);
    const b = await openTab(browser);
    for (let round = 0; round < 4; round += 1) {
      for (const tab of [a, b]) {
        tab.lifecycle.move('background');
        await quiet();
        browser.deliver();
        await quiet();
        tab.lifecycle.move('active');
        await quiet();
      }
    }
    // At most one of them had to read what the other made first.
    expect(a.runs() + b.runs()).toBeLessThanOrEqual(3);
  });

  it('are not mistaken for each other when the storage is full', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    const set = vi.spyOn(browser.memory, 'setItem').mockImplementation(() => {
      throw new DOMException('full', 'QuotaExceededError');
    });
    words(a.run).markMet('perro');
    await a.run.flush();
    set.mockRestore();
    words(a.run).markMet('gato');
    await a.run.flush();
    expect(a.runs()).toBe(1);
    expect(browser.memory.getItem(wordsKey)).toContain('gato');
  });

  it('stop listening when the run closes', async () => {
    const browser = fakeBrowser(seeded());
    const a = await openTab(browser);
    expect(a.tab?.listeners.size).toBe(1);
    await a.run.dispose();
    expect(a.tab?.listeners.size).toBe(0);
  });
});

describe('a phone', () => {
  // Its reads are cached and its writes are late: there is one page and nothing to compare.
  it('writes without comparing', async () => {
    const memory = seeded();
    const { host } = fakeHost({ storage: memory });
    const restart = vi.fn();
    const controller = createRunController(host, { navigator: fakeNavigator });
    controller.subscribe(restart);
    stops.push(controller);
    controller.start();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('ready');
    });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    memory.setItem(wordsKey, '{"palabras":{}}');
    words(state.run).markMet('perro');
    await state.run.flush();
    await quiet();
    expect(memory.getItem(wordsKey)).toContain('perro');
    expect(controller.get()).toBe(state);
  });
});
