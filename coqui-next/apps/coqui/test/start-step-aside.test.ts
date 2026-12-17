// @vitest-environment node
// Browser only: a window steps aside for another window's restore only when it holds nothing the
// device has not taken, and a backup being made is finished first. Without that, a window whose
// device is full would drop its newest words when another window asked to restore, and a backup
// made at that moment would call the old words its own.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import type { Host } from '../src/start/host.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { startOptions } from './device.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';
import { stubWebLocks } from './web-locks.ts';

const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const settle = () => new Promise((done) => setTimeout(done, 0));
const quiet = async () => {
  for (let i = 0; i < 20; i += 1) await settle();
};
/** The same while the timers are the test's: only microtasks move. */
const idle = async () => {
  for (let i = 0; i < 40; i += 1) await vi.advanceTimersByTimeAsync(0);
};

const stops: RunController[] = [];
const owners = new WeakMap<CoquiRun, RunController>();

beforeEach(() => {
  stubWebLocks();
});

afterEach(async () => {
  vi.useRealTimers();
  for (const controller of stops.splice(0)) {
    const state = controller.get();
    if (state.phase === 'ready') await state.run.dispose();
  }
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

type Browser = ReturnType<typeof fakeBrowser>;

function seeded(): Browser {
  const memory = new MemoryStorage();
  memory.setItem(saveKey, encodeSave(makeSave({ money: 40 })));
  return fakeBrowser(memory);
}

const words = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;
const wordCount = (text: string | null | undefined): number =>
  Object.keys((JSON.parse(text ?? '{}') as { palabras?: object }).palabras ?? {}).length;
const minutesIn = (text: string | null | undefined): number =>
  (JSON.parse(text ?? '{}') as { minutos?: number }).minutos ?? 0;

interface TabOptions {
  readonly edit?: (host: Host) => Host;
}

/** A window of `browser` with the app running in it. `runs()` counts its runs. */
async function openTab(browser: Browser, options: TabOptions = {}) {
  const fake = fakeHost({ browser });
  const host = options.edit?.(fake.host) ?? fake.host;
  const controller = createRunController(host, { navigator: fakeNavigator });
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
  controller.start();
  await vi.waitFor(() => {
    expect(controller.get().phase).toBe('ready');
  });
  owners.set(run(), controller);
  await run().flush();
  /** The run this window has once it has started again, in place of `old`. */
  const restarted = async (old: CoquiRun): Promise<CoquiRun> => {
    await vi.waitFor(() => {
      const state = controller.get();
      expect(state.phase === 'ready' && state.run !== old).toBe(true);
    });
    return run();
  };
  return { ...fake, controller, run, runs: () => runs, restarted };
}

/** A file of a learner with the word `pez` and 90 minutes, made in a browser of its own. */
async function learnersFile(): Promise<string> {
  const browser = seeded();
  const tab = await openTab(browser);
  words(tab.run()).markMet('pez');
  words(tab.run()).addMinutes(90);
  const file = await tab.run().extras.progressBackup.makeFile();
  await tab.run().dispose();
  return file;
}

/** The first book read waits for `release`; `reached` says it has been made. */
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

const settled = <T>(promise: Promise<T>) =>
  promise.then(
    (value) => ({ value }) as const,
    (error: unknown) => ({ error: String(error) }) as const,
  );

/** What a settled promise failed with, or null when it did not fail. */
const failure = (outcome: { readonly error: string } | { readonly value: unknown }): string | null =>
  'error' in outcome ? outcome.error : null;

type Learning = 'words' | 'minutes';
/** When A hears of B's request: while B waits for it, or after B gave up. */
type Timing = 'while B waits' | 'after B gave up';

/**
 * A holds 31 words (or 43 minutes) and the device has 3 (or 7): it is full. A's backup is
 * paused in its first book read when B asks to restore. B waits 10 seconds and changes nothing.
 */
async function fullDevice(learning: Learning, timing: Timing, third: boolean) {
  const file = await learnersFile();
  const browser = seeded();
  await browser.books.writeBook('libro', 'a body');
  const a = await openTab(browser);
  if (learning === 'words') for (const w of ['uno', 'dos', 'tres']) words(a.run()).markMet(w);
  else words(a.run()).addMinutes(7);
  await a.run().flush();
  const b = await openTab(browser);
  await b.run().flush();
  // A third window that holds its place and never answers.
  if (third) {
    await openTab(browser, {
      edit: (host) => ({
        ...host,
        windows: { announce: () => undefined, listen: () => () => undefined },
      }),
    });
  }
  const key = learning === 'words' ? wordsKey : SHARED_PROGRESS_KEY;
  let refusing = true;
  const original = browser.memory.setItem.bind(browser.memory);
  vi.spyOn(browser.memory, 'setItem').mockImplementation((k, value) => {
    if (refusing && k === key) throw new DOMException('full', 'QuotaExceededError');
    original(k, value);
  });
  if (learning === 'words') for (let n = 0; n < 28; n += 1) words(a.run()).markMet(`n${String(n)}`);
  else words(a.run()).addMinutes(36);
  await a.run().flush();
  const stored = () => (learning === 'words' ? wordCount(browser.memory.getItem(key)) : minutesIn(browser.memory.getItem(key)));
  const held = learning === 'words' ? 31 : 43;
  expect(stored()).toBe(learning === 'words' ? 3 : 7);
  expect(learning === 'words' ? Array.from(words(a.run()).words).length : a.run().extras.progressStores.minutes).toBe(held);

  const before = Object.fromEntries(browser.memory.values);
  browser.holdMessages();
  const hold = holdBookReads(browser);
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  const exporting = settled(a.run().extras.progressBackup.makeFile());
  await hold.reached;
  const restoring = settled(b.run().extras.progressBackup.restore(file));
  await idle();
  if (timing === 'while B waits') {
    browser.releaseMessages();
    await idle();
  }
  await vi.advanceTimersByTimeAsync(10_001);
  const restored = await restoring;
  if (timing === 'after B gave up') {
    browser.releaseMessages();
    await idle();
  }
  hold.release();
  const made = await exporting;
  vi.useRealTimers();
  const room = async (): Promise<void> => {
    refusing = false;
    await a.run().flush();
  };
  return { browser, a, b, key, before, held, stored, restored, made, room };
}

describe('a window whose device is full, and another window that asks to restore', { timeout: 30000 }, () => {
  it.each([
    ['words', 'while B waits', false],
    ['words', 'after B gave up', false],
    ['minutes', 'while B waits', false],
    ['minutes', 'after B gave up', false],
    ['words', 'while B waits', true],
    ['minutes', 'after B gave up', true],
  ] as const)(
    'holds all of its %s in its backup when B hears %s (a third window that never answers: %s)',
    async (learning, timing, third) => {
      const { browser, a, key, before, held, restored, made, stored, room } = await fullDevice(
        learning,
        timing,
        third,
      );
      // B gave up with nothing changed.
      expect(failure(restored)).toMatch(/another window is still open/);
      expect(Object.fromEntries(browser.memory.values)).toEqual(before);
      // A's backup holds what A holds, not what the device took.
      expect('value' in made).toBe(true);
      if (!('value' in made)) return;
      const record = keysOf(made.value)[key];
      expect(learning === 'words' ? wordCount(record) : minutesIn(record)).toBe(held);
      // A stayed: nothing started again, and what it holds is still its own.
      expect(a.runs()).toBe(1);
      expect(learning === 'words' ? Array.from(words(a.run()).words).length : a.run().extras.progressStores.minutes).toBe(held);
      // Once there is room it saves them.
      expect(stored()).toBe(learning === 'words' ? 3 : 7);
      await room();
      if (stored() !== held) {
        // The store writes again with its next change.
        words(a.run()).addMinutes(0);
        if (learning === 'words') words(a.run()).markMet('n0');
        await a.run().flush();
      }
      expect(stored()).toBe(held);
    },
  );

  it('keeps what it held after a cold start once there is room', async () => {
    const { browser, a, stored, room } = await fullDevice('words', 'while B waits', false);
    await room();
    if (stored() !== 31) {
      words(a.run()).markMet('n0');
      await a.run().flush();
    }
    expect(stored()).toBe(31);
    for (const controller of stops.splice(0)) {
      const state = controller.get();
      if (state.phase === 'ready') await state.run.dispose();
    }
    const next = await startCoqui(fakeHost({ browser }).host, startOptions);
    expect(Array.from(words(next).words).length).toBe(31);
    await next.dispose();
  });
});

describe('a window that holds nothing unsaved, and another window that asks to restore', { timeout: 30000 }, () => {
  /** B asks; A's export is in flight or not. */
  async function healthy(exporting: boolean) {
    const file = await learnersFile();
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    await b.run().flush();
    const hold = exporting ? holdBookReads(browser) : { reached: Promise.resolve(), release: () => undefined };
    const old = a.run();
    const made = exporting ? settled(old.extras.progressBackup.makeFile()) : null;
    if (made !== null) await hold.reached;
    let done = false;
    const restoring = b.run().extras.progressBackup.restore(file).then(() => {
      done = true;
    });
    await quiet();
    return { a, b, old, made, hold, restoring, done: () => done };
  }

  it('steps aside at once', async () => {
    const { a, old, restoring } = await healthy(false);
    await restoring;
    const next = await a.restarted(old);
    expect(words(next).word('pez')).not.toBeNull();
    expect(words(next).word('perro')).toBeNull();
  });

  it('finishes the backup it is making first, and then steps aside', async () => {
    const { a, old, made, hold, restoring, done } = await healthy(true);
    // The restore waits for the backup: A's run has not ended.
    expect(done()).toBe(false);
    expect(a.runs()).toBe(1);
    hold.release();
    const file = await made;
    await restoring;
    // The backup is complete, and holds A's progress as A had it.
    expect('value' in (file ?? {})).toBe(true);
    if (file === null || !('value' in file)) return;
    expect(keysOf(file.value)[wordsKey]).toContain('perro');
    const next = await a.restarted(old);
    expect(words(next).word('pez')).not.toBeNull();
    // And a backup of the new run is complete too.
    expect(keysOf(await next.extras.progressBackup.makeFile())[wordsKey]).toContain('pez');
  });

  it('does not restart for a request that is over', async () => {
    const file = await learnersFile();
    const browser = seeded();
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    await a.run().flush();
    const b = await openTab(browser);
    await b.run().flush();
    // The message reaches A only after B has given up.
    browser.holdMessages();
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const restoring = settled(b.run().extras.progressBackup.restore(file));
    await idle();
    await vi.advanceTimersByTimeAsync(10_001);
    expect(failure(await restoring)).toMatch(/still open/);
    browser.releaseMessages();
    await idle();
    vi.useRealTimers();
    await quiet();
    expect([a.runs(), b.runs()]).toEqual([1, 1]);
    expect(words(a.run()).word('perro')).not.toBeNull();
  });
});

describe('a backup that has begun', { timeout: 30000 }, () => {
  it('is finished before its run is closed, and the closing does not hang', async () => {
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    words(a.run()).markMet('perro');
    const hold = holdBookReads(browser);
    const run = a.run();
    const made = settled(run.extras.progressBackup.makeFile());
    await hold.reached;
    let closed = false;
    const closing = run.dispose().then(() => {
      closed = true;
    });
    await quiet();
    expect(closed).toBe(false);
    hold.release();
    await closing;
    const file = await made;
    expect('value' in file).toBe(true);
    if (!('value' in file)) return;
    expect(keysOf(file.value)[wordsKey]).toContain('perro');
    // A run that is closed makes no file.
    await expect(run.extras.progressBackup.makeFile()).rejects.toThrow(
      /no file was made: the app started again meanwhile/,
    );
  });

  it.each(['restore', 'erase'] as const)(
    'does not hang a run that closes while it restores or erases and a backup waits behind it (%s)',
    async (what) => {
      const file = await learnersFile();
      const browser = seeded();
      await browser.books.writeBook('viejo', 'A body');
      const a = await openTab(browser);
      const run = a.run();
      const hold = holdFirstBookDeletion(browser);
      const working = settled(
        what === 'restore' ? run.extras.progressBackup.restore(file) : run.extras.progressBackup.eraseAll(),
      );
      await hold.reached;
      const made = settled(run.extras.progressBackup.makeFile());
      const closing = run.dispose();
      await quiet();
      hold.release();
      await closing;
      await working;
      expect(failure(await made)).toMatch(/no file was made: the app started again meanwhile/);
    },
  );

  it('makes no file when another tab has overtaken the run, and the next run holds the other tab', async () => {
    const browser = seeded();
    await browser.books.writeBook('libro', 'a body');
    const a = await openTab(browser);
    const b = await openTab(browser);
    const hold = holdBookReads(browser);
    const old = a.run();
    const made = settled(old.extras.progressBackup.makeFile());
    await hold.reached;
    words(b.run()).addMinutes(70);
    await b.run().flush();
    // The storage event reaches A while its backup reads the books.
    browser.deliver();
    await quiet();
    hold.release();
    expect(failure(await made)).toMatch(/no file was made: the app started again meanwhile/);
    const next = await a.restarted(old);
    const file = await next.extras.progressBackup.makeFile();
    expect(minutesIn(keysOf(file)[SHARED_PROGRESS_KEY])).toBe(70);
  });
});
