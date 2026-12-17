// @vitest-environment node
// Browser only: a backup made in one tab while another tab restores or saves. Two runs share one
// storage, one book store and one restore journal, and the storage event has not reached the first.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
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
const quiet = async () => {
  for (let i = 0; i < 20; i += 1) await settle();
};

const stops: RunController[] = [];

beforeEach(() => {
  // The browser's Web Locks: one lock for every tab.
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

type Browser = ReturnType<typeof fakeBrowser>;

function seeded(): Browser {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money: 40 })));
  return fakeBrowser(memory);
}

async function openTab(browser: Browser): Promise<CoquiRun> {
  const controller = createRunController(fakeHost({ browser }).host, {
    navigator: fakeNavigator,
  });
  stops.push(controller);
  controller.start();
  await vi.waitFor(() => {
    expect(controller.get().phase).toBe('ready');
  });
  const state = controller.get();
  if (state.phase !== 'ready') throw new Error('not ready');
  return state.run;
}

const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;
const booksOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { books: Record<string, string> }).books;
const minutesOf = (run: CoquiRun, file: string): number =>
  run.extras.progressBackup.inspect(file).totalMinutes;

/** A file of a learner with one word, 90 minutes and one book, made on a browser of its own. */
async function otherLearnersFile(): Promise<string> {
  const browser = seeded();
  const run = await openTab(browser);
  words(run).markMet('gato');
  words(run).addMinutes(90);
  await browser.books.writeBook('nuevo', 'B body');
  const file = await run.extras.progressBackup.makeFile();
  await run.dispose();
  return file;
}

/** The first book deletion waits; `entered` says it has been reached. */
function holdFirstBookDeletion(browser: Browser) {
  const original = browser.books.deleteBook.bind(browser.books);
  let release = (): void => undefined;
  let entered = (): void => undefined;
  const reached = new Promise<void>((done) => {
    entered = done;
  });
  const gate = new Promise<void>((done) => {
    release = done;
  });
  let first = true;
  browser.books.deleteBook = async (id) => {
    if (first) {
      first = false;
      entered();
      await gate;
    }
    return original(id);
  };
  return { reached, release };
}

describe("a backup made in a tab that has not heard of another tab's restore", () => {
  it('waits for the restore and holds what it made', async () => {
    const file = await otherLearnersFile();
    const browser = seeded();
    await browser.books.writeBook('viejo', 'A body');
    const a = await openTab(browser);
    words(a).markMet('perro');
    words(a).addMinutes(7);
    await a.flush();
    const b = await openTab(browser);
    await b.flush();

    const hold = holdFirstBookDeletion(browser);
    const restoring = b.extras.progressBackup.restore(file);
    await hold.reached;
    // B has deleted the progress keys and not yet the books; A has had no storage event.
    expect(browser.memory.getItem(wordsKey)).toBeNull();
    let done = false;
    const made = a.extras.progressBackup.makeFile().finally(() => {
      done = true;
    });
    await quiet();
    expect(done).toBe(false);

    hold.release();
    await restoring;
    const exported = await made;
    expect(keysOf(exported)[wordsKey]).toContain('gato');
    expect(keysOf(exported)[wordsKey]).not.toContain('perro');
    expect(minutesOf(a, exported)).toBe(90);
    expect(booksOf(exported)).toEqual({ nuevo: 'B body' });
  });

  it('does not hang when this same run is the one restoring', async () => {
    const file = await otherLearnersFile();
    const browser = seeded();
    await browser.books.writeBook('viejo', 'A body');
    const a = await openTab(browser);
    const hold = holdFirstBookDeletion(browser);
    const restoring = a.extras.progressBackup.restore(file);
    await hold.reached;
    const made = a.extras.progressBackup.makeFile();
    await quiet();
    hold.release();
    await restoring;
    const exported = await made;
    expect(minutesOf(a, exported)).toBe(90);
    expect(booksOf(exported)).toEqual({ nuevo: 'B body' });
  });

  it('is refused while a restore record is left by a tab that died', async () => {
    const browser = seeded();
    const a = await openTab(browser);
    words(a).markMet('perro');
    await browser.journal.write('{"left":"by a tab that died"}');
    await expect(a.extras.progressBackup.makeFile()).rejects.toThrow(/restore/);
    await browser.journal.clear();
    const file = await a.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toContain('perro');
  });
});

describe('a backup made in a tab whose saves were refused after another tab saved', () => {
  async function twoTabs() {
    const browser = seeded();
    const a = await openTab(browser);
    // What a start itself saves is saved before the other tab reads, as it would be a moment on.
    await a.flush();
    const b = await openTab(browser);
    await b.flush();
    return { browser, a, b };
  }

  /** Writes of these keys by this device are refused while `refuse` is on. */
  function refusing(browser: Browser, ...keys: string[]) {
    return vi.spyOn(browser.memory, 'setItem').mockImplementation(() => {
      if (keys.length > 0) throw new DOMException('full', 'QuotaExceededError');
    });
  }

  it('holds the minutes the other tab saved, not the 43 that were refused', async () => {
    const { browser, a, b } = await twoTabs();
    const refuse = refusing(browser, SHARED_PROGRESS_KEY);
    words(a).addMinutes(43);
    await a.flush();
    refuse.mockRestore();
    words(b).addMinutes(70);
    await b.flush();
    const exported = await a.extras.progressBackup.makeFile();
    expect(minutesOf(a, exported)).toBe(70);
    expect(keysOf(exported)[SHARED_PROGRESS_KEY]).toBe(browser.memory.getItem(SHARED_PROGRESS_KEY));
  });

  it('holds the Town day the other tab saved, not the room that was refused', async () => {
    const { browser, a, b } = await twoTabs();
    const refuse = refusing(browser, saveKey);
    a.engine.dispatch({ type: 'setQuietMode', enabled: true });
    await a.engine.flushWrites();
    refuse.mockRestore();
    b.engine.dispatch({ type: 'sleepAtHome' });
    await b.engine.flushWrites();
    const exported = await a.extras.progressBackup.makeFile();
    const save = JSON.parse(keysOf(exported)[saveKey] ?? '{}') as {
      townDay?: number;
    };
    expect(save.townDay).toBe(2);
    expect(keysOf(exported)[saveKey]).toBe(browser.memory.getItem(saveKey));
  });

  it("decides per record: one overtaken, another still this run's own", async () => {
    const { browser, a, b } = await twoTabs();
    const refuse = refusing(browser, wordsKey, SHARED_PROGRESS_KEY);
    words(a).markMet('gato');
    words(a).addMinutes(43);
    await a.flush();
    refuse.mockRestore();
    // Only the shared record is changed by the other tab.
    words(b).addMinutes(70);
    await b.flush();
    expect(browser.memory.getItem(wordsKey)).not.toContain('gato');
    const exported = await a.extras.progressBackup.makeFile();
    expect(keysOf(exported)[wordsKey]).toContain('gato');
    expect(minutesOf(a, exported)).toBe(70);
  });
});

describe('a backup made in a tab whose saves were refused after another tab deleted the records', () => {
  /**
   * A saved the shared record and the Town save once, so it knows them; B has opened. Then A's
   * writes of those two records are refused (only those: its word record stays clean, so nothing
   * of A writes after the deletion), and A's storage event stays queued.
   */
  async function refusedThenDeleted() {
    const browser = seeded();
    const a = await openTab(browser);
    words(a).addMinutes(10);
    await a.flush();
    const b = await openTab(browser);
    await b.flush();
    const before = await a.extras.progressBackup.makeFile();
    const original = browser.memory.setItem.bind(browser.memory);
    const refuse = vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (key === SHARED_PROGRESS_KEY || key === saveKey) {
        throw new DOMException('full', 'QuotaExceededError');
      }
      original(key, value);
    });
    words(a).addMinutes(43);
    a.engine.dispatch({ type: 'setQuietMode', enabled: true });
    await a.flush();
    refuse.mockRestore();
    return { browser, a, b, before };
  }

  const holdsNothingOfA = (a: CoquiRun, file: string) => {
    const keys = keysOf(file);
    expect(keys[SHARED_PROGRESS_KEY]).toBeUndefined();
    expect(keys[saveKey]).toBeUndefined();
    expect(minutesOf(a, file)).toBe(0);
  };

  // This one holds nothing of A before the fix too: A's export first flushes its words, finds that
  // they were deleted, and that retires its run. It stays as the plain case of the same promise.
  it('holds nothing of A after the other tab started over', async () => {
    const { browser, a, b } = await refusedThenDeleted();
    expect(browser.memory.getItem(SHARED_PROGRESS_KEY)).not.toBeNull();
    await b.extras.progressBackup.eraseAll();
    expect(browser.memory.getItem(SHARED_PROGRESS_KEY)).toBeNull();
    const exported = await a.extras.progressBackup.makeFile();
    holdsNothingOfA(a, exported);
  });

  it('holds nothing of A after the other tab restored a file without those records', async () => {
    const { browser, a, b, before } = await refusedThenDeleted();
    // A file of this same learner's words, with no shared record and no Town save.
    const parsed = JSON.parse(before) as { keys: Record<string, string> };
    const keys = Object.fromEntries(
      Object.entries(parsed.keys).filter(([key]) => key !== SHARED_PROGRESS_KEY && key !== saveKey),
    );
    await b.extras.progressBackup.restore(JSON.stringify({ ...parsed, keys }));
    expect(browser.memory.getItem(SHARED_PROGRESS_KEY)).toBeNull();
    const exported = await a.extras.progressBackup.makeFile();
    holdsNothingOfA(a, exported);
  });
});
