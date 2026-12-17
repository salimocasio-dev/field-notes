// @vitest-environment node
// A backup is refused while a restore's journal is there, and the check is made inside the lock
// that takes the snapshot: no other tab can recover and clear the journal between the two.
import { languageProgressKey, SPANISH } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { device, startOptions } from './device.ts';
import { stubWebLocks } from './web-locks.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';

const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));
const quiet = async () => {
  for (let i = 0; i < 20; i += 1) await settle();
};

const stops: RunController[] = [];

beforeEach(stubWebLocks);

afterEach(async () => {
  for (const controller of stops.splice(0)) {
    const state = controller.get();
    if (state.phase === 'ready') await state.run.dispose();
  }
  vi.unstubAllGlobals();
});

type Browser = ReturnType<typeof fakeBrowser>;

const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;
const booksOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { books: Record<string, string> }).books;
const minutesOf = (run: CoquiRun, file: string): number =>
  run.extras.progressBackup.inspect(file).totalMinutes;

/** A tab whose first run starts now, and whose later runs (after a restart) wait for `open`. */
/** `unaware`: a window of an older build, which holds no place and hears no one. */
async function openTab(browser: Browser, gated = false, unaware = false) {
  let open = (): void => undefined;
  const gate = new Promise<void>((done) => {
    open = done;
  });
  let first = true;
  const controller = createRunController(fakeHost({ browser, unaware }).host, {
    navigator: fakeNavigator,
    run: async (host, options) => {
      if (!first && gated) await gate;
      first = false;
      return startCoqui(host, options);
    },
  });
  stops.push(controller);
  controller.start();
  await vi.waitFor(() => {
    expect(controller.get().phase).toBe('ready');
  });
  const state = controller.get();
  if (state.phase !== 'ready') throw new Error('not ready');
  return { run: state.run, controller, open };
}

/** A file of a learner with one word, 90 minutes and one book, made on a device of its own. */
async function otherLearnersFile(): Promise<string> {
  const fake = fakeHost({ browser: fakeBrowser(new MemoryStorage()) });
  await fake.books.writeBook('nuevo', 'B body');
  const run = await startCoqui(fake.host, startOptions);
  words(run).markMet('gato');
  words(run).addMinutes(90);
  const file = await run.extras.progressBackup.makeFile();
  await run.dispose();
  return file;
}

/** The first book deletion waits; `reached` says it has been reached. */
function holdFirstBookDeletion(browser: { books: Browser['books'] }) {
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

/** While armed, the next read of the journal waits: the exporter "goes on" late. */
function holdNextJournalRead(browser: Browser) {
  const original = browser.journal.read.bind(browser.journal);
  let armed = false;
  let held = false;
  let release = (): void => undefined;
  const gate = new Promise<void>((done) => {
    release = done;
  });
  browser.journal.read = async () => {
    const waits = armed;
    if (waits) {
      armed = false;
      held = true;
    }
    if (waits) await gate;
    return original();
  };
  return {
    arm: () => {
      armed = true;
    },
    disarm: () => {
      armed = false;
    },
    release,
    wasHeld: () => held,
  };
}

/** Refuses the first `count` writes of the browser's storage for which `matches` is true. */
function refuseFirst(browser: Browser, count: number, matches: (key: string) => boolean) {
  const original = browser.memory.setItem.bind(browser.memory);
  let left = count;
  vi.spyOn(browser.memory, 'setItem').mockImplementation((key, value) => {
    if (left > 0 && matches(key)) {
      left -= 1;
      throw new DOMException('full', 'QuotaExceededError');
    }
    original(key, value);
  });
}

describe('a backup queued behind a restore that failed and could not be rolled back', () => {
  /**
   * B restores while A's export waits for the lock. The restore and its rollback both fail, so
   * the journal stays; B's next run (held back until `open`) then recovers it. Whatever A goes on
   * with late must not make a file from what the failed restore left.
   */
  async function play(breaks: 'a record' | 'a book') {
    const file = await otherLearnersFile();
    const browser = fakeBrowser(new MemoryStorage());
    await browser.books.writeBook('viejo', 'A body');
    const a = await openTab(browser, true, true);
    words(a.run).markMet('perro');
    words(a.run).addMinutes(7);
    await a.run.flush();
    const b = await openTab(browser, true);
    await b.run.flush();

    const journal = holdNextJournalRead(browser);
    const hold = holdFirstBookDeletion(browser);
    // The restore's write, and then its rollback's write, are refused.
    refuseFirst(browser, 2, (key) => (breaks === 'a record' ? key === wordsKey : false));
    if (breaks === 'a book') {
      const write = browser.books.writeBook.bind(browser.books);
      let refused = 0;
      browser.books.writeBook = (id, body) => {
        if (refused < 2) {
          refused += 1;
          return Promise.reject(new Error('the books are full'));
        }
        return write(id, body);
      };
    }
    const restoring = b.run.extras.progressBackup.restore(file).catch(() => undefined);
    await hold.reached;
    const made = a.run.extras.progressBackup.makeFile();
    const outcome = made.then(
      (text) => ({ text }),
      (error: unknown) => ({ error }),
    );
    await quiet();
    hold.release();
    await restoring;
    // In a package that checks the journal after the snapshot, A is here, about to read it.
    journal.arm();
    await quiet();
    journal.disarm();
    // B's next run recovers the restore and clears the journal, before A goes on.
    b.open();
    a.open();
    await vi.waitFor(() => {
      expect(b.controller.get().phase).toBe('ready');
      expect(a.controller.get().phase).toBe('ready');
    });
    expect(await browser.journal.read()).toBeNull();
    journal.release();
    return { a, outcome };
  }

  it.each(['a record', 'a book'] as const)(
    'is refused when the restore lost %s, and works after the recovery',
    async (breaks) => {
      const { a, outcome } = await play(breaks);
      const result = await outcome;
      expect('error' in result ? String(result.error) : 'a file was made').toMatch(/restore/);
      // A's run may have started again meanwhile, as a tab does when another changed its records.
      const state = a.controller.get();
      if (state.phase !== 'ready') throw new Error('not ready');
      const file = await state.run.extras.progressBackup.makeFile();
      expect(keysOf(file)[wordsKey]).toContain('perro');
      expect(minutesOf(state.run, file)).toBe(7);
      expect(booksOf(file)).toEqual({ viejo: 'A body' });
    },
  );

  it('is refused while a restore record is left by a tab that died', async () => {
    const browser = fakeBrowser(new MemoryStorage());
    const a = (await openTab(browser)).run;
    words(a).markMet('perro');
    await browser.journal.write('{"left":"by a tab that died"}');
    await expect(a.extras.progressBackup.makeFile()).rejects.toThrow(/restore/);
    await browser.journal.clear();
    const file = await a.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toContain('perro');
  });
});

describe('a backup in a browser without Web Locks', () => {
  it('is made, and refused while a journal is left, without hanging', async () => {
    vi.stubGlobal('navigator', {});
    const browser = fakeBrowser(new MemoryStorage());
    const a = (await openTab(browser)).run;
    words(a).markMet('perro');
    const file = await a.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toContain('perro');
    await browser.journal.write('{"left":"by a tab that died"}');
    await expect(a.extras.progressBackup.makeFile()).rejects.toThrow(/restore/);
  });
});

describe('a backup on a phone without Web Locks', () => {
  /** Two runs of one phone, and a file of another learner. */
  async function twoRuns() {
    vi.stubGlobal('navigator', {});
    const file = await otherLearnersFile();
    const fake = device('phone', {});
    await fake.books.writeBook('viejo', 'A body');
    const first = await startCoqui(fake.host, startOptions);
    const second = await startCoqui(fake.host, startOptions);
    return { fake, first, second, file };
  }

  it('waits for a restore under way in the same run, and then makes no file of the run that ended', async () => {
    const { fake, first, file } = await twoRuns();
    const hold = holdFirstBookDeletion(fake);
    const restoring = first.extras.progressBackup.restore(file);
    await hold.reached;
    let done = false;
    const made = first.extras.progressBackup.makeFile().finally(() => {
      done = true;
    });
    await quiet();
    expect(done).toBe(false);
    hold.release();
    await restoring;
    // The restore ended the run: a file from it would be of a run that no longer holds anything.
    await expect(made).rejects.toThrow(/no file was made: the app started again meanwhile/);
    // A new run of the phone makes it complete.
    const next = await startCoqui(fake.host, startOptions);
    const exported = await next.extras.progressBackup.makeFile();
    expect(minutesOf(next, exported)).toBe(90);
    expect(booksOf(exported)).toEqual({ nuevo: 'B body' });
    await next.dispose();
    await first.dispose();
  });

  it('shares one queue between its runs', async () => {
    const { fake, first, second, file } = await twoRuns();
    const hold = holdFirstBookDeletion(fake);
    const restoring = first.extras.progressBackup.restore(file);
    await hold.reached;
    let done = false;
    const made = second.extras.progressBackup.makeFile().finally(() => {
      done = true;
    });
    await quiet();
    expect(done).toBe(false);
    hold.release();
    await restoring;
    const exported = await made;
    // The second run is a stale copy of the first: the books are the restored ones all the same.
    expect(booksOf(exported)).toEqual({ nuevo: 'B body' });
    await first.dispose();
    await second.dispose();
  });
});
