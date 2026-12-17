// @vitest-environment node
// Browser only: a restore or an erase runs while no other window of the app has a live run. The
// other windows save, step aside and come back with the result. Without that, a window that saves
// while another captures the old progress would have its save undone by the other's rollback.
import { languageProgressKey, SPANISH } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, startOptions } from './device.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';
import { stubWebLocks, type FakeWebLocks } from './web-locks.ts';

const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));
const quiet = async () => {
  for (let i = 0; i < 20; i += 1) await settle();
};

const stops: RunController[] = [];
let locks: FakeWebLocks;

beforeEach(() => {
  locks = stubWebLocks();
});

afterEach(async () => {
  vi.useRealTimers();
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

const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const has = (run: CoquiRun, word: string): boolean => words(run).word(word) !== null;
const contents = (browser: Browser) => Object.fromEntries(browser.memory.values);

interface TabOptions {
  /** A window of an older build: it holds no place and hears no one. */
  readonly unaware?: boolean;
  /** Later runs wait for `open()`. */
  readonly gated?: boolean;
  /** Do not wait for the first run. */
  readonly noWait?: boolean;
  readonly edit?: (host: Host) => Host;
}

/** A window of `browser` with the app running in it. `runs()` counts its runs. */
async function openTab(browser: Browser, options: TabOptions = {}) {
  const fake = fakeHost({ browser, unaware: options.unaware === true });
  const host = options.edit?.(fake.host) ?? fake.host;
  let open = (): void => undefined;
  const gate = new Promise<void>((done) => {
    open = done;
  });
  let first = true;
  const controller = createRunController(host, {
    navigator: fakeNavigator,
    run: async (h, o) => {
      if (!first && options.gated === true) await gate;
      first = false;
      return startCoqui(h, o);
    },
  });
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
  const run = (): CoquiRun => {
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    return state.run;
  };
  const ready = (count = 1) =>
    vi.waitFor(() => {
      expect(runs).toBeGreaterThanOrEqual(count);
      expect(controller.get().phase).toBe('ready');
    });
  controller.start();
  if (options.noWait !== true) {
    await ready();
    // What a start itself saves is saved before the next window reads, as it would be a moment on.
    await run().flush();
  }
  return { ...fake, controller, run, ready, open, runs: () => runs };
}

/** A file of a learner with these words, 90 minutes and these books, made in a browser of its own. */
async function learnersFile(
  learnt: readonly string[],
  books: Readonly<Record<string, string>> = { nuevo: 'B body' },
  minutes = 90,
): Promise<string> {
  const browser = seeded();
  for (const [id, body] of Object.entries(books)) await browser.books.writeBook(id, body);
  const tab = await openTab(browser);
  for (const word of learnt) words(tab.run()).markMet(word);
  words(tab.run()).addMinutes(minutes);
  const file = await tab.run().extras.progressBackup.makeFile();
  await tab.run().dispose();
  return file;
}

const manyWords = Array.from({ length: 100 }, (_, n) => `palabra${String(n)}`);

/** The first `count` book reads wait for `release`; `reached` says the first has been made. */
function holdBookReads(browser: Browser) {
  const original = browser.books.readBook.bind(browser.books);
  let release = (): void => undefined;
  let reach = (): void => undefined;
  const reached = new Promise<void>((done) => {
    reach = done;
  });
  const gate = new Promise<void>((done) => {
    release = done;
  });
  let first = true;
  browser.books.readBook = async (id) => {
    if (first) {
      first = false;
      reach();
      await gate;
    }
    return original(id);
  };
  return { reached, release };
}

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

/** A cold start of a new window, then what it holds. */
async function cold(browser: Browser): Promise<CoquiRun> {
  return startCoqui(fakeHost({ browser }).host, startOptions);
}

/** Ends every run of the test, as a closed browser would. */
async function closeAll(): Promise<void> {
  for (const controller of stops) {
    const state = controller.get();
    if (state.phase === 'ready') await state.run.dispose();
  }
}

describe('a restore that fails while another window saves', { timeout: 30000 }, () => {
  /**
   * B reads the books to capture the old progress, A learns `gato` and saves, and B's restore is
   * refused and rolled back. The rollback must not undo A's save. `events` says whether B hears
   * of A's saves (the storage events) before or after the restore ends.
   */
  async function play(breaks: 'a record' | 'a book', events: 'before' | 'after') {
    const file = await learnersFile(manyWords);
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    words(a.run()).addMinutes(7);
    await a.run().flush();
    const b = await openTab(browser);
    await b.run().flush();

    browser.holdMessages();
    const hold = holdBookReads(browser);
    if (breaks === 'a record') {
      const original = browser.memory.setItem.bind(browser.memory);
      vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
        if (key === wordsKey && value.includes('palabra99')) {
          throw new DOMException('full', 'QuotaExceededError');
        }
        original(key, value);
      });
    } else {
      const write = browser.books.writeBook.bind(browser.books);
      browser.books.writeBook = (id, body) =>
        id === 'nuevo' ? Promise.reject(new Error('the books are full')) : write(id, body);
    }
    const restoring = b.run().extras.progressBackup.restore(file).then(
      () => null,
      (error: unknown) => error,
    );
    // Without the other window's place, B is now reading the books for its rollback.
    await quiet();
    words(a.run()).markMet('gato');
    await a.run().flush();
    expect(browser.memory.getItem(wordsKey)).toContain('gato');
    if (events === 'before') browser.deliver();
    browser.releaseMessages();
    hold.release();
    const error = await restoring;
    if (events === 'after') browser.deliver();
    await quiet();
    return { browser, a, b, error };
  }

  it.each([
    ['a record', 'before'],
    ['a record', 'after'],
    ['a book', 'before'],
    ['a book', 'after'],
  ] as const)(
    "keeps A's save when %s is refused and B hears of it %s the restore ends",
    async (breaks, events) => {
      const { browser, a, b, error } = await play(breaks, events);
      expect(String(error)).toMatch(/earlier progress kept/);
      // What is stored: A's save is still there.
      expect(browser.memory.getItem(wordsKey)).toContain('gato');
      expect(browser.memory.getItem(wordsKey)).toContain('perro');
      // The other window saved, stepped aside and came back with everything it had.
      await a.ready(2);
      expect(has(a.run(), 'gato')).toBe(true);
      expect(has(a.run(), 'perro')).toBe(true);
      await closeAll();
      const next = await cold(browser);
      expect(has(next, 'gato')).toBe(true);
      expect(has(next, 'perro')).toBe(true);
      expect(has(next, 'palabra99')).toBe(false);
      expect(next.extras.progressStores.minutes).toBe(7);
      expect(b.runs()).toBeGreaterThanOrEqual(1);
      await next.dispose();
    },
  );
});

describe('a restore with another window open', { timeout: 30000 }, () => {
  it('has what the other window had not saved, and what it just saved, in storage before it captures', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    const seenAtCapture: string[] = [];
    const read = browser.books.readBook.bind(browser.books);
    browser.books.readBook = (id) => {
      seenAtCapture.push(browser.memory.getItem(wordsKey) ?? '');
      return read(id);
    };
    let journaled = '';
    const journalWrite = browser.journal.write.bind(browser.journal);
    browser.journal.write = (text) => {
      journaled = text;
      return journalWrite(text);
    };
    browser.holdMessages();
    const restoring = b.run().extras.progressBackup.restore(file);
    await quiet();
    // A's save of `gato` is refused by the device and is kept in memory.
    const original = browser.memory.setItem.bind(browser.memory);
    const refuse = vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (value.includes('gato')) throw new DOMException('full', 'QuotaExceededError');
      original(key, value);
    });
    words(a.run()).markMet('gato');
    await quiet();
    expect(browser.memory.getItem(wordsKey)).not.toContain('gato');
    refuse.mockRestore();
    // And one more, made a moment before the message arrives.
    words(a.run()).markMet('pato');
    browser.releaseMessages();
    await restoring;
    expect(seenAtCapture.length).toBeGreaterThan(0);
    // The first read of a book is the capture of the old progress, before the journal.
    expect(seenAtCapture[0]).toContain('gato');
    expect(seenAtCapture[0]).toContain('pato');
    expect(journaled).toContain('gato');
    expect(journaled).toContain('pato');
    expect(journaled).toContain('perro');
  });

  it('brings the other window back with the restored progress', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    await b.run().extras.progressBackup.restore(file);
    await a.ready(2);
    await b.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
    expect(has(a.run(), 'perro')).toBe(false);
    expect(has(b.run(), 'pez')).toBe(true);
    await quiet();
    // Nothing starts anything again.
    expect([a.runs(), b.runs()]).toEqual([2, 2]);
  });

  it('brings both windows back with their progress after a rollback that was verified', async () => {
    const file = await learnersFile(manyWords);
    const browser = seeded();
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    const original = browser.memory.setItem.bind(browser.memory);
    vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (key === wordsKey && value.includes('palabra99')) {
        throw new DOMException('full', 'QuotaExceededError');
      }
      original(key, value);
    });
    await expect(b.run().extras.progressBackup.restore(file)).rejects.toThrow(/kept/);
    await a.ready(2);
    expect(has(a.run(), 'perro')).toBe(true);
    await quiet();
    // B went on with its own run, and so can restore again.
    expect(b.runs()).toBe(1);
    vi.restoreAllMocks();
    const later = await learnersFile(['pez']);
    await b.run().extras.progressBackup.restore(later);
    await a.ready(3);
    expect(has(a.run(), 'pez')).toBe(true);
  });

  it('brings both windows back with their progress after a rollback that was not verified', async () => {
    const file = await learnersFile(manyWords);
    const browser = seeded();
    const a = await openTab(browser, { gated: true });
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser, { gated: true });
    // Every write of the records is refused, the rollback's too: the journal stays.
    let refusing = true;
    const original = browser.memory.setItem.bind(browser.memory);
    vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (refusing && key === wordsKey) throw new DOMException('full', 'QuotaExceededError');
      original(key, value);
    });
    const error = await b.run().extras.progressBackup.restore(file).then(
      () => null,
      (reason: unknown) => reason,
    );
    expect(String(error)).toMatch(/NOT verified/);
    expect(await browser.journal.read()).not.toBeNull();
    refusing = false;
    a.open();
    b.open();
    // The next runs recover from the journal before they read anything.
    await a.ready(2);
    await b.ready(2);
    expect(await browser.journal.read()).toBeNull();
    expect(has(a.run(), 'perro')).toBe(true);
    expect(has(b.run(), 'perro')).toBe(true);
    expect(has(a.run(), 'palabra99')).toBe(false);
  });

  it('steps aside once, and the windows do not start each other again', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const a = await openTab(browser);
    const b = await openTab(browser);
    const c = await openTab(browser);
    await b.run().extras.progressBackup.restore(file);
    for (const tab of [a, b, c]) await tab.ready(2);
    await quiet();
    for (const tab of [a, b, c, a, b, c]) {
      tab.lifecycle.move('background');
      await quiet();
      tab.lifecycle.move('active');
      await quiet();
    }
    expect([a.runs(), b.runs(), c.runs()]).toEqual([2, 2, 2]);
    expect(locks.holders('coqui.run')).toBe(3);
  });

  it('steps aside also when the window is hidden', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const a = await openTab(browser);
    const b = await openTab(browser);
    a.lifecycle.move('background');
    await b.run().extras.progressBackup.restore(file);
    await a.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
  });

  it('waits for a window that is still starting, which then steps aside', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const b = await openTab(browser);
    let open = (): void => undefined;
    const gate = new Promise<void>((done) => {
      open = done;
    });
    let blocked = true;
    const a = await openTab(browser, {
      noWait: true,
      edit: (host) => ({
        ...host,
        readText: async (path) => {
          if (blocked) await gate;
          return host.readText(path);
        },
      }),
    });
    await vi.waitFor(() => {
      expect(locks.holders('coqui.run')).toBe(2);
    });
    let done = false;
    const restoring = b.run().extras.progressBackup.restore(file).then(() => {
      done = true;
    });
    await quiet();
    // A's first run has its place and has not finished starting.
    expect(done).toBe(false);
    expect(a.runs()).toBe(0);
    blocked = false;
    open();
    await restoring;
    await a.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
  });

  it('is waited for by a window that opens while it runs', async () => {
    const file = await learnersFile(['pez'], { nuevo: 'B body' });
    const browser = seeded();
    await browser.books.writeBook('viejo', 'A body');
    const b = await openTab(browser);
    words(b.run()).markMet('perro');
    await b.run().flush();
    const hold = holdFirstBookDeletion(browser);
    const restoring = b.run().extras.progressBackup.restore(file);
    await hold.reached;
    const c = await openTab(browser, { noWait: true });
    await quiet();
    // C waits behind the restore: it holds no place and has read nothing.
    expect(c.controller.get().phase).toBe('loading');
    expect(locks.waiting('coqui.run')).toBe(1);
    hold.release();
    await restoring;
    await c.ready();
    expect(has(c.run(), 'pez')).toBe(true);
    expect(has(c.run(), 'perro')).toBe(false);
  });
});

describe('an erase with another window open', { timeout: 30000 }, () => {
  it('has the other window saved before it deletes, and brings it back empty', async () => {
    const browser = seeded();
    const a = await openTab(browser);
    const b = await openTab(browser);
    // A's save is refused by the device, and is kept in memory until A closes its run.
    const original = browser.memory.setItem.bind(browser.memory);
    const refuse = vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (value.includes('perro')) throw new DOMException('full', 'QuotaExceededError');
      original(key, value);
    });
    words(a.run()).markMet('perro');
    await quiet();
    expect(browser.memory.getItem(wordsKey) ?? '').not.toContain('perro');
    refuse.mockRestore();
    const removed = browser.memory.removeItem.bind(browser.memory);
    let atFirstDelete: string | undefined;
    vi.spyOn(browser.memory, 'removeItem').mockImplementation((key) => {
      atFirstDelete ??= browser.memory.getItem(wordsKey) ?? '';
      removed(key);
    });
    await b.run().extras.progressBackup.eraseAll();
    // The other window's word was in storage when the erase began, and is gone after it.
    expect(atFirstDelete).toContain('perro');
    await a.ready(2);
    await b.ready(2);
    expect(has(a.run(), 'perro')).toBe(false);
    expect([...browser.memory.values.values()].join()).not.toContain('perro');
  });
});

describe('two windows that restore at the same time', { timeout: 30000 }, () => {
  it('both end, and what is stored is one file, not a mix', async () => {
    const one = await learnersFile(['gato'], {}, 90);
    const two = await learnersFile(['pez'], {}, 30);
    const browser = seeded();
    const a = await openTab(browser);
    const b = await openTab(browser);
    const outcomes = await Promise.all([
      a.run().extras.progressBackup.restore(one).then(() => 'a', (e: unknown) => String(e)),
      b.run().extras.progressBackup.restore(two).then(() => 'b', (e: unknown) => String(e)),
    ]);
    expect(outcomes).toEqual(['a', 'b']);
    await a.ready(2);
    await b.ready(2);
    await closeAll();
    const next = await cold(browser);
    const stored = Array.from(words(next).words).map((word) => word.w);
    const minutes = next.extras.progressStores.minutes;
    expect([stored.join(), minutes]).toSatisfy(
      ([list, total]) => (list === 'gato' && total === 90) || (list === 'pez' && total === 30),
    );
    await next.dispose();
  });
});

describe('a restore that the other window does not make room for', { timeout: 30000 }, () => {
  it('changes nothing after 10 seconds, and the window goes on', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    await b.run().flush();
    const before = { keys: contents(browser), books: [...browser.books.bodies] };
    // The message never arrives (a window that is hung).
    browser.holdMessages();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    let result: unknown = 'waiting';
    const restoring = b.run().extras.progressBackup.restore(file).then(
      () => {
        result = 'restored';
      },
      (error: unknown) => {
        result = error;
      },
    );
    await vi.advanceTimersByTimeAsync(9_999);
    expect(result).toBe('waiting');
    await vi.advanceTimersByTimeAsync(2);
    await restoring;
    expect(String(result)).toMatch(/earlier progress kept.*another window is still open/);
    vi.useRealTimers();
    expect(contents(browser)).toEqual(before.keys);
    expect([...browser.books.bodies]).toEqual(before.books);
    expect(await browser.journal.read()).toBeNull();
    // Both windows hold their place again, nothing waits, and nothing was started again.
    expect(locks.holders('coqui.run')).toBe(2);
    expect(locks.waiting('coqui.run')).toBe(0);
    expect([a.runs(), b.runs()]).toEqual([1, 1]);
    // It can be tried again, and then the other window hears of it.
    browser.releaseMessages();
    await b.run().extras.progressBackup.restore(file);
    await a.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
  });
});

describe('with one window', { timeout: 30000 }, () => {
  it('a restore waits for nothing and tells nobody', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const a = await openTab(browser);
    browser.holdMessages();
    await a.run().extras.progressBackup.restore(file);
    expect(browser.waitingMessages()).toBe(0);
    await a.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
  });

  it('holds one place, also when the app asks to start twice and after a restart', async () => {
    const browser = seeded();
    const a = await openTab(browser);
    a.controller.start();
    a.controller.start();
    await quiet();
    expect(locks.holders('coqui.run')).toBe(1);
    a.controller.restart();
    await a.ready(2);
    await quiet();
    expect(locks.holders('coqui.run')).toBe(1);
    expect(a.runs()).toBe(2);
  });
});

describe('a start that fails', { timeout: 30000 }, () => {
  it.each(['the storage', 'the course'] as const)('lets go of its place when %s cannot be read', async (what) => {
    const browser = seeded();
    const fake = fakeHost({ browser });
    const host: Host = {
      ...fake.host,
      ...(what === 'the storage'
        ? { openStorage: () => Promise.reject(new Error('no storage')) }
        : { readText: () => Promise.reject(new Error('offline')) }),
    };
    await expect(startCoqui(host, startOptions)).rejects.toThrow();
    expect(locks.holders('coqui.run')).toBe(0);
    expect(locks.waiting('coqui.run')).toBe(0);
    // And a restore elsewhere is not held up by it.
    const other = await openTab(browser);
    await other.run().extras.progressBackup.eraseAll();
    await other.ready(2);
  });
});

describe('a phone and a browser without Web Locks', { timeout: 30000 }, () => {
  it('a phone holds no place', async () => {
    const phone = device('phone', {});
    const run = await startCoqui(phone.host, startOptions);
    expect(locks.holders('coqui.run')).toBe(0);
    await run.dispose();
  });

  it('a browser without Web Locks starts and holds nothing', async () => {
    vi.stubGlobal('navigator', {});
    const browser = seeded();
    const a = await openTab(browser);
    expect(has(a.run(), 'perro')).toBe(false);
    expect(locks.holders('coqui.run')).toBe(0);
  });
});

describe('what cannot wait for itself', { timeout: 30000 }, () => {
  it('a restore asked for while the run closes ends, and lets go of its place', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    const run = await startCoqui(fakeHost({ browser }).host, startOptions);
    const closing = run.dispose();
    const restoring = run.extras.progressBackup.restore(file).then(
      () => 'restored',
      () => 'refused',
    );
    await Promise.all([closing, restoring]);
    await quiet();
    expect(locks.holders('coqui.run')).toBe(0);
    expect(locks.waiting('coqui.run')).toBe(0);
  });

  it('an export that waits for the lock does not hold a restore from another window up for ever', async () => {
    const file = await learnersFile(['pez']);
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    // A's export holds the storage lock while it reads a book; A is then told to step aside.
    const hold = holdBookReads(browser);
    const exporting = a.run().extras.progressBackup.makeFile().then(
      () => 'made',
      () => 'refused',
    );
    await hold.reached;
    const restoring = b.run().extras.progressBackup.restore(file);
    await quiet();
    hold.release();
    await restoring;
    await exporting;
    await a.ready(2);
    expect(has(a.run(), 'pez')).toBe(true);
  });

  it('the same window can restore twice, the first time refused', async () => {
    const first = await learnersFile(manyWords);
    const second = await learnersFile(['pez']);
    const browser = seeded();
    const b = await openTab(browser);
    const original = browser.memory.setItem.bind(browser.memory);
    vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
      if (key === wordsKey && value.includes('palabra99')) {
        throw new DOMException('full', 'QuotaExceededError');
      }
      original(key, value);
    });
    await expect(b.run().extras.progressBackup.restore(first)).rejects.toThrow(/kept/);
    expect(b.runs()).toBe(1);
    await b.run().extras.progressBackup.restore(second);
    await b.ready(2);
    expect(has(b.run(), 'pez')).toBe(true);
    expect(locks.holders('coqui.run')).toBe(1);
  });
});
