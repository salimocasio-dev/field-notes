// @vitest-environment node
// A seeded random play of exports. A web run (tab A) shares one storage with another tab (B); a
// phone has one run. The test controls when every write (phone), book read, delete and write,
// journal read and write, and storage event happens. Each file an export makes is checked
// against what was true while it was made.
//
// Two things are known and accepted, so the truth model allows them:
// - compare-then-write between tabs is not atomic: a record another tab saves just after this run
//   compared can be written over, so a record is judged on its own, not together with the others;
// - book bodies are not compared across tabs: books are not judged at all.
import {
  isBackupKey,
  languageProgressKey,
  Mulberry32,
  SHARED_PROGRESS_KEY,
  SPANISH,
} from '@coqui/contracts';
import { openWebStorage } from '@coqui/platform';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { createRunController, type RunController } from '../src/start/controller.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, startOptions, type DeviceKind, type Fault } from './device.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const SEEDS = Number(process.env['COQUI_RANDOM_SEEDS'] ?? 40);
const FIRST = Number(process.env['COQUI_RANDOM_FIRST'] ?? 1);
const STEPS = 40;

const townKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const SEED = { [townKey]: encodeSave(makeSave()) };

// The three records a file is judged by, and how a text of each (or its absence) is read.
const RECORDS = {
  words: wordsKey,
  shared: SHARED_PROGRESS_KEY,
  town: townKey,
} as const;
type Record3 = keyof typeof RECORDS;
const NAMES = Object.keys(RECORDS) as Record3[];
const ofKey = (key: string): Record3 | undefined => NAMES.find((name) => RECORDS[name] === key);

const readText = (text: string | null | undefined): Record<string, unknown> => {
  try {
    return JSON.parse(text ?? '{}') as Record<string, unknown>;
  } catch {
    return {};
  }
};
const wordList = (entries: readonly (readonly [string, unknown])[]): string =>
  entries
    .map(([word, count]) => `${word}:${String(count)}`)
    .sort()
    .join(',');
const scalar = (value: unknown, none: string): string =>
  typeof value === 'number' || typeof value === 'string' ? String(value) : none;
const FROM_TEXT: Record<Record3, (text: string | null | undefined) => string> = {
  words: (text) => {
    const words = (readText(text)['palabras'] ?? {}) as Record<string, { oida?: number }>;
    return wordList(Object.entries(words).map(([word, record]) => [word, record.oida ?? 0]));
  },
  shared: (text) => scalar(readText(text)['minutos'], '0'),
  town: (text) => scalar(readText(text)['townDay'], 'none'),
};
/** What a run holds in memory, in the same words. */
const FROM_RUN: Record<Record3, (run: CoquiRun) => string> = {
  words: (run) =>
    wordList(
      Array.from(run.extras.progressStores.forLanguage(SPANISH).words).map((r) => [r.w, r.oida]),
    ),
  shared: (run) => String(run.extras.progressStores.minutes),
  town: (run) => (run.engine.characterCreated ? String(run.engine.exportSave().townDay) : 'none'),
};

const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;
const backupKeys = (values: ReadonlyMap<string, string>): string =>
  JSON.stringify([...values].filter(([key]) => isBackupKey(key)).sort());
const tick = () => new Promise((done) => setImmediate(done));

type FaultKind = 'reject' | 'drop' | 'quota';
const verdictOf = (kind: FaultKind | undefined, value: string, before: number) => {
  if (kind === 'quota') return value.length > before ? 'reject' : null;
  return kind ?? null;
};

/** A tab's storage that tells who wrote, and refuses or loses the writes it is told to. */
class TaggedStorage implements Storage {
  constructor(
    private readonly inner: Storage,
    /** Called after every write or delete, refused or not, with the text from before. */
    private readonly touched: (key: string, before: string | null, next: string | null) => void,
    private readonly fault: (key: string, value: string) => 'reject' | 'drop' | null,
  ) {}
  get length(): number {
    return this.inner.length;
  }
  key(index: number): string | null {
    return this.inner.key(index);
  }
  getItem(key: string): string | null {
    return this.inner.getItem(key);
  }
  setItem(key: string, value: string): void {
    const before = this.inner.getItem(key);
    try {
      const verdict = this.fault(key, value);
      if (verdict === 'reject') throw new DOMException('full', 'QuotaExceededError');
      if (verdict === null) this.inner.setItem(key, value);
    } finally {
      this.touched(key, before, value);
    }
  }
  removeItem(key: string): void {
    const before = this.inner.getItem(key);
    this.inner.removeItem(key);
    this.touched(key, before, null);
  }
  clear(): void {
    this.inner.clear();
  }
}

interface Pending {
  readonly label: string;
  readonly go: () => void;
}

async function playOnce(kind: DeviceKind, seed: number, known: string): Promise<void> {
  const rng = new Mulberry32(seed);
  const pick = <T>(list: readonly T[]): T => list[Math.floor(rng.next() * list.length)] as T;
  const log: string[] = [];
  const problems: string[] = [];
  const web = kind === 'browser';
  let pausing = false;
  const waiting: Pending[] = [];
  const pause = (label: string): Promise<void> => {
    if (!pausing || rng.next() > 0.3) return Promise.resolve();
    return new Promise<void>((go) => waiting.push({ label, go }));
  };
  const faults = new Map<string, FaultKind>();
  // Once a write has failed, a file may hold unsaved text of A's, and its keys are no longer the
  // storage's own: only a play without failures can tell a half-finished restore by its keys.
  let failed = false;

  // Truth: per record the values that were true, in order, each from a sampling moment.
  const history = Object.fromEntries(NAMES.map((name) => [name, [] as string[]])) as Record<
    Record3,
    string[]
  >;
  // What A's run last knew to be stored, as its write gate does: a record whose stored text is
  // another is one another tab has changed, and what is stored is then the truth.
  const knows = new Map<Record3, string | null>();
  const calm = new Set<string>();
  const mid = new Set<string>();
  // A restore's record is in the journal: what is stored then is not a state to make a file from.
  let journaled = false;
  const tabs: RunController[] = [];
  let stored: () => Record<string, string> = () => ({});
  let setPhoneFault: (fault: Fault | null) => void = () => undefined;
  let lifecycleOfA: { move: (state: 'active' | 'background') => void } = { move: () => undefined };
  let events: { waiting: () => number; deliverOne: (index: number) => void } = {
    waiting: () => 0,
    deliverOne: () => undefined,
  };

  const runOf = (index: number): CoquiRun | null => {
    const state = tabs[index]?.get();
    return state?.phase === 'ready' ? state.run : null;
  };
  const sample = (): void => {
    const run = runOf(0);
    const text = stored();
    for (const name of NAMES) {
      const stored = text[RECORDS[name]] ?? null;
      // A write of what is already stored is not made, and the run then knows what is stored.
      if (run !== null && knows.has(name) && FROM_RUN[name](run) === FROM_TEXT[name](stored)) {
        knows.set(name, stored);
      }
      const foreign = knows.has(name) && knows.get(name) !== stored;
      const live = run !== null && !foreign;
      const now = live ? FROM_RUN[name](run) : FROM_TEXT[name](text[RECORDS[name]]);
      const list = history[name];
      if (list[list.length - 1] !== now) list.push(now);
    }
    const values = new Map(Object.entries(text));
    (journaled ? mid : calm).add(backupKeys(values));
  };

  const book = (fake: { books: { readBook: unknown } }, label: string) => {
    const store = fake.books as unknown as Record<string, (...args: unknown[]) => Promise<unknown>>;
    for (const name of ['readBook', 'deleteBook', 'writeBook']) {
      const original = store[name]?.bind(store);
      store[name] = async (...args) => {
        await pause(`${label} ${name}`);
        return original?.(...args);
      };
    }
  };
  const wrapJournal = (journal: {
    read: () => Promise<unknown>;
    write: (t: string) => Promise<void>;
    clear: () => Promise<void>;
  }) => {
    const { read, write } = journal;
    journal.read = async () => {
      await pause('journal read');
      return read.call(journal);
    };
    journal.write = async (text) => {
      await pause('journal write');
      await write.call(journal, text);
      journaled = true;
      sample();
    };
    const { clear } = journal;
    journal.clear = async () => {
      await clear.call(journal);
      journaled = false;
      sample();
    };
  };

  const hosts = web ? makeWeb() : makePhone();
  function makeWeb() {
    // The browser's Web Locks: one lock for every tab.
    let tail: Promise<unknown> = Promise.resolve();
    vi.stubGlobal('navigator', {
      locks: {
        request: (_name: string, _how: unknown, work: () => Promise<unknown>) => {
          const next = tail.then(work);
          tail = next.catch(() => undefined);
          return next;
        },
      },
    });
    const memory = new MemoryStorage();
    memory.setItem(townKey, encodeSave(makeSave()));
    const browser = fakeBrowser(memory);
    void browser.books.writeBook('libro', 'a body');
    book(browser, 'book');
    wrapJournal(browser.journal);
    stored = () => Object.fromEntries(memory.values);
    events = {
      waiting: () => browser.waitingEvents(),
      deliverOne: (index: number) => {
        browser.deliverOne(index);
      },
    };
    return ['A', 'B'].map((who) => {
      const fake = fakeHost({ browser });
      const tagged = new TaggedStorage(
        fake.tab?.storage as Storage,
        (key, before, next) => {
          const name = ofKey(key);
          const now = memory.getItem(key);
          // A writes only while it knows what is stored, or when what is stored is what it asks
          // for; it then knows what is there.
          const knowsIt = knows.get(name as Record3) === before || before === next;
          if (who === 'A' && name !== undefined && knowsIt) knows.set(name, now);
          sample();
        },
        (key, value) =>
          who === 'A' ? verdictOf(faults.get(key), value, memory.getItem(key)?.length ?? 0) : null,
      );
      if (who === 'A') lifecycleOfA = fake.lifecycle;
      return { ...fake.host, openStorage: () => Promise.resolve(openWebStorage(tagged)) };
    });
  }
  function makePhone() {
    const fake = device('phone', SEED, () => pause('phone write'));
    void fake.books.writeBook('libro', 'a body');
    book(fake, 'book');
    wrapJournal(fake.journal);
    stored = fake.stored;
    setPhoneFault = fake.setFault;
    lifecycleOfA = fake.lifecycle;
    return [fake.host];
  }
  const setFault = (key: string, fault: FaultKind | null): void => {
    if (fault === null) faults.delete(key);
    else faults.set(key, fault);
    if (!web) setPhoneFault((w) => verdictOf(faults.get(w.key), w.value, w.before));
  };

  for (const host of hosts) {
    const controller = createRunController(host, { navigator: fakeNavigator });
    tabs.push(controller);
    if (tabs.length === 1) {
      controller.subscribe(() => {
        // A new run is about to read what is stored: that is what it knows.
        if (controller.get().phase === 'loading' && web) {
          for (const name of NAMES) knows.set(name, stored()[RECORDS[name]] ?? null);
        }
        sample();
      });
    }
    controller.start();
  }
  const ready = async (): Promise<void> => {
    for (let i = 0; i < 200 && tabs.some((_t, index) => runOf(index) === null); i += 1)
      await tick();
  };
  await ready();
  sample();
  pausing = true;

  const files = [known];
  let exporting = 0;
  const check = async (file: string, from: Record<Record3, number>): Promise<void> => {
    const to = Object.fromEntries(NAMES.map((name) => [name, history[name].length - 1])) as Record<
      Record3,
      number
    >;
    const keys = keysOf(file);
    for (const name of NAMES) {
      const seen = FROM_TEXT[name](keys[RECORDS[name]]);
      const allowed = history[name].slice(from[name], to[name] + 1);
      if (!allowed.includes(seen)) {
        problems.push(
          `${name} in the file is ${seen}, true while it was made: ${allowed.join(' | ')}; all: ${history[name].join(' > ')}`,
        );
      }
    }
    // A half-finished restore is never what a file holds.
    const sig = backupKeys(new Map(Object.entries(keys)));
    if (!failed && mid.has(sig) && !calm.has(sig))
      problems.push('the file holds the keys of a half-finished restore ' + sig.slice(0, 300));
    // (a) it opens, and a device with nothing starts cold from it.
    const run = runOf(0);
    const opener = run ?? (await startCoqui(device('phone', {}).host, startOptions));
    try {
      opener.extras.progressBackup.inspect(file);
    } catch (error) {
      problems.push(`inspect refused the file: ${String(error)}`);
    }
    if (run === null) await opener.dispose();
    const fresh = device('phone', {});
    const cold = await startCoqui(fresh.host, startOptions);
    await cold.extras.progressBackup.restore(file);
    await cold.dispose();
    await (await startCoqui(fresh.host, startOptions)).dispose();
    files.push(file);
  };

  const record = (who: number, how: number): string => {
    const run = runOf(web ? who : 0);
    if (run === null) return 'skipped (not running)';
    const store = run.extras.progressStores.forLanguage(SPANISH);
    const word = `w${String(Math.floor(rng.next() * 4))}`;
    if (how === 0) store.heard(word, { save: true });
    else if (how === 1) store.markMet(word);
    else if (how === 2) store.addMinutes(1 + Math.floor(rng.next() * 5));
    else run.engine.dispatch({ type: 'sleepAtHome' });
    return `${how === 0 ? 'heard' : how === 1 ? 'met' : how === 2 ? 'minutes' : 'a day'} ${word}`;
  };

  const fault = (): string => {
    const name = pick(NAMES);
    const kindOfFault = pick<FaultKind | null>(['reject', 'drop', 'quota', null]);
    setFault(RECORDS[name], kindOfFault);
    if (kindOfFault !== null) failed = true;
    return `${name} writes ${kindOfFault ?? 'work again'}`;
  };
  const actions: (() => string)[] = [
    fault,
    fault,
    ...[0, 1, 2, 3].map((how) => () => `A ${record(0, how)}`),
    ...[0, 1, 2, 3].map((how) => () => `B ${record(1, how)}`),
    () => {
      const run = runOf(1);
      if (!web || run === null) return 'B cannot restore';
      sample();
      const file = pick(files);
      calm.add(backupKeys(new Map(Object.entries(keysOf(file)))));
      void run.extras.progressBackup.restore(file).catch(() => undefined);
      return 'B restores a known file';
    },
    () => {
      const run = runOf(1);
      if (!web || run === null) return 'B cannot start over';
      sample();
      calm.add(backupKeys(new Map()));
      void run.extras.progressBackup.eraseAll().catch(() => undefined);
      return 'B starts over';
    },
    () => {
      const run = runOf(0);
      if (run === null || exporting >= 2) return 'A does not export';
      sample();
      const from = Object.fromEntries(
        NAMES.map((name) => [name, history[name].length - 1]),
      ) as Record<Record3, number>;
      exporting += 1;
      run.extras.progressBackup
        .makeFile()
        .then(
          (file) => check(file, from),
          () => undefined,
        )
        .catch((error: unknown) => {
          problems.push(`checking failed: ${String(error)}`);
        })
        .finally(() => {
          exporting -= 1;
        });
      return 'A exports';
    },
    () => {
      const next = waiting.splice(Math.floor(rng.next() * waiting.length), 1)[0];
      next?.go();
      return next === undefined ? 'nothing waits' : `released ${next.label}`;
    },
    () => {
      if (events.waiting() === 0) return 'no event waits';
      events.deliverOne(Math.floor(rng.next() * events.waiting()));
      return 'a storage event is delivered';
    },
    () => {
      lifecycleOfA.move('background');
      lifecycleOfA.move('active');
      return 'A goes to the background and back';
    },
  ];

  for (let step = 0; step < STEPS; step += 1) {
    const action = pick(actions);
    const said = action();
    log.push(`${String(step)}: ${said}`);
    sample();
    await tick();
  }

  // Everything is let go, and every export has to end.
  pausing = false;
  for (
    let i = 0;
    i < 300 && (exporting > 0 || waiting.length > 0 || events.waiting() > 0);
    i += 1
  ) {
    for (const next of waiting.splice(0)) next.go();
    while (events.waiting() > 0) events.deliverOne(0);
    await tick();
  }
  if (exporting > 0) problems.push('an export never ended');
  for (let index = 0; index < tabs.length; index += 1) await runOf(index)?.dispose();
  if (problems.length > 0) {
    throw new Error(`seed ${String(seed)} (${kind})\n${log.join('\n')}\n${problems.join('\n')}`);
  }
}

/** A file of a learner with a word, 90 minutes and a Town day, made on a device of its own. */
async function aKnownFile(): Promise<string> {
  const fake = device('phone', SEED);
  const run = await startCoqui(fake.host, startOptions);
  run.extras.progressStores.forLanguage(SPANISH).markMet('w9');
  run.extras.progressStores.forLanguage(SPANISH).addMinutes(90);
  run.engine.dispatch({ type: 'sleepAtHome' });
  const file = await run.extras.progressBackup.makeFile();
  await run.dispose();
  return file;
}

describe.each(['phone', 'browser'] as const)('exports played at random on a %s', (kind) => {
  it(`makes true files in ${String(SEEDS)} seeds`, async () => {
    const known = await aKnownFile();
    for (let seed = FIRST; seed < FIRST + SEEDS; seed += 1) await playOnce(kind, seed, known);
    expect(true).toBe(true);
  }, 600_000);
});
