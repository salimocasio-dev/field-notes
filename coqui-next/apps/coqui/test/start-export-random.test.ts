// @vitest-environment node
// A seeded random play of exports. A web run (tab A) shares one storage with another tab (B); a
// phone has one run. The test controls when every write (phone), book read, delete and write,
// journal read and write, and storage event happens. Each file an export makes is checked
// against what was true while it was made.
//
// A file is right when it is one completed state of the storage from the time it was made: every
// backup key of the file equals that state's. A completed state is the whole set of backup keys at
// a moment when no restore, rollback, recovery or erase is under way. The one exception: a
// language, shared or Town record may instead be what A itself held in memory at some moment of
// that time while no other tab had changed the record (a save the device refused is in a file).
// Book bodies are not judged at all: books are not compared across tabs.
//
// A restore or an erase in B runs only while A has stepped aside, so the message between the
// windows is one more thing the play delivers or holds back, and B's ten seconds of waiting are
// one more thing the play lets pass (B then changes nothing, and a late message is about nothing).
// A writes that its device refuses can be A's alone, so that B's restores are not refused too.
//
// A second check: a file that is made holds A's newest records, whatever its device took, unless
// another tab has changed the record in the time the file was made. A run that has ended (another
// tab overtook it, a restore or an erase here, closing) makes no file. One more check at the end of each
// browser play: every word, hearing, minute and Town day that was in storage after an ordinary
// save is in storage after a cold start, unless a completed restore or erase replaced it later.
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
import { STEP_ASIDE_MS } from '../src/start/presence.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, startOptions, type DeviceKind, type Fault } from './device.ts';
import { fakeBrowser, fakeHost, fakeNavigator, MemoryStorage } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';
import { stubWebLocks } from './web-locks.ts';

afterEach(() => {
  vi.useRealTimers();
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
  // Writes of A's tab alone are refused or lost (a browser only: a phone has one run).
  const faultsOnA = new Map<string, FaultKind>();
  // Truth, per record: what A's run held in memory, in order, while no other tab had changed the
  // record. Values only a restore passes through are never in it.
  const heldByA = Object.fromEntries(NAMES.map((name) => [name, [] as string[]])) as Record<
    Record3,
    string[]
  >;
  // Truth, whole: every completed state of the backup keys, in order.
  const completed: { sig: string; keys: Record<string, string>; step: number }[] = [];
  let stepNow = -1;
  // What A's run last knew to be stored, as its write gate does: a record whose stored text is
  // another is one another tab has changed, and what is stored is then the truth.
  const knows = new Map<Record3, string | null>();
  // Per record, whether another tab has changed it since A's run last knew it, and how many
  // samples found it so.
  const foreign = Object.fromEntries(NAMES.map((name) => [name, false])) as Record<Record3, boolean>;
  const foreignSamples = Object.fromEntries(NAMES.map((name) => [name, 0])) as Record<Record3, number>;
  // A restore's record is in the journal (a restore or a rollback is changing the storage, or a
  // recovery has still to), or an erase has begun to delete: what is stored then is not a state to
  // make a file from. A restore or an erase still waiting for the lock changes nothing yet.
  let journaled = false;
  let erasePending = 0;
  let eraseDeleting = false;
  const tabs: RunController[] = [];
  let stored: () => Record<string, string> = () => ({});
  let setPhoneFault: (fault: Fault | null) => void = () => undefined;
  let lifecycleOfA: { move: (state: 'active' | 'background') => void } = { move: () => undefined };
  let events: { waiting: () => number; deliverOne: (index: number) => void } = {
    waiting: () => 0,
    deliverOne: () => undefined,
  };
  // The messages between windows, held back until the play delivers them.
  let messages: {
    waiting: () => number;
    deliverOne: (index: number) => void;
    releaseAll: () => void;
  } = { waiting: () => 0, deliverOne: () => undefined, releaseAll: () => undefined };
  // What a run saved in an ordinary save and storage then held, since the last completed restore
  // or erase: per word the most hearings, the most minutes, the latest Town day.
  const confirmed = { words: new Map<string, number>(), minutes: 0, townDay: 0 };
  let restoring = 0;
  let coldStart: () => Promise<CoquiRun> = () => startCoqui(device('phone', {}).host, startOptions);
  const noteSaved = (name: Record3, text: string): void => {
    if (name === 'words') {
      const words = (readText(text)['palabras'] ?? {}) as Record<string, { oida?: number }>;
      for (const [word, record] of Object.entries(words)) {
        const heard = record.oida ?? 0;
        if (heard >= (confirmed.words.get(word) ?? -1)) confirmed.words.set(word, heard);
      }
    } else if (name === 'shared') {
      const minutes = readText(text)['minutos'];
      if (typeof minutes === 'number') confirmed.minutes = Math.max(confirmed.minutes, minutes);
    } else {
      const day = readText(text)['townDay'];
      if (typeof day === 'number') confirmed.townDay = Math.max(confirmed.townDay, day);
    }
  };
  const forgetSaved = (): void => {
    confirmed.words.clear();
    confirmed.minutes = 0;
    confirmed.townDay = 0;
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
      const changedByOther = knows.has(name) && knows.get(name) !== stored;
      foreign[name] = changedByOther;
      if (changedByOther) foreignSamples[name] += 1;
      const live = run !== null && !changedByOther;
      if (!live) continue;
      const now = FROM_RUN[name](run);
      const list = heldByA[name];
      if (list[list.length - 1] !== now) list.push(now);
    }
    if (journaled || eraseDeleting) return;
    const keys = Object.fromEntries(Object.entries(text).filter(([key]) => isBackupKey(key)));
    const sig = JSON.stringify(Object.entries(keys).sort());
    if (completed[completed.length - 1]?.sig !== sig) completed.push({ sig, keys, step: stepNow });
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

  // B's ten seconds are the play's to let pass.
  if (web) vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  const hosts = web ? makeWeb() : makePhone();
  function makeWeb() {
    // The browser's Web Locks, shared and exclusive, first come first served.
    stubWebLocks();
    const memory = new MemoryStorage();
    memory.setItem(townKey, encodeSave(makeSave()));
    const browser = fakeBrowser(memory);
    void browser.books.writeBook('libro', 'a body');
    book(browser, 'book');
    wrapJournal(browser.journal);
    browser.holdMessages();
    messages = {
      waiting: () => browser.waitingMessages(),
      deliverOne: (index) => {
        browser.deliverOneMessage(index);
      },
      releaseAll: () => {
        browser.releaseMessages();
        browser.holdMessages();
      },
    };
    coldStart = () => startCoqui(fakeHost({ browser }).host, startOptions);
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
          // The first key an erase deletes: what is stored is no state to make a file from, until
          // the erase is over.
          if (next === null && erasePending > 0 && !journaled) eraseDeleting = true;
          // A writes only while it knows what is stored, or when what is stored is what it asks
          // for; it then knows what is there.
          const knowsIt = knows.get(name as Record3) === before || before === next;
          if (who === 'A' && name !== undefined && knowsIt) knows.set(name, now);
          // An ordinary save the storage took: not a restore's write, a rollback's or a recovery's.
          if (name !== undefined && next !== null && now === next && !journaled) noteSaved(name, next);
          sample();
        },
        (key, value) =>
          verdictOf(
            (who === 'A' ? faultsOnA.get(key) : undefined) ?? faults.get(key),
            value,
            memory.getItem(key)?.length ?? 0,
          ),
      );
      if (who === 'A') lifecycleOfA = fake.lifecycle;
      return { ...fake.host, openStorage: () => Promise.resolve(openWebStorage(tagged)) };
    });
  }
  function makePhone() {
    // The state before each write is sampled, so no state a snapshot can see is missed.
    const fake = device('phone', SEED, () => {
      sample();
      return pause('phone write');
    });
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
  const startOf = () => ({
    held: Object.fromEntries(NAMES.map((name) => [name, Math.max(0, heldByA[name].length - 1)])) as Record<
      Record3,
      number
    >,
    state: Math.max(0, completed.length - 1),
    foreignAtStart: { ...foreign },
    foreignSamples: { ...foreignSamples },
  });
  const check = async (file: string, from: ReturnType<typeof startOf>): Promise<void> => {
    const madeAt = stepNow;
    const keys = keysOf(file);
    // The records A held in memory in the time the file was made.
    const held = Object.fromEntries(
      NAMES.map((name) => [name, new Set(heldByA[name].slice(from.held[name]))]),
    ) as Record<Record3, Set<string>>;
    const isRight = (state: Readonly<Record<string, string>>): boolean => {
      for (const key of new Set([...Object.keys(keys), ...Object.keys(state)])) {
        const name = ofKey(key);
        // An empty record is a missing one in a file.
        const stateText = name !== undefined && state[key] === '' ? null : (state[key] ?? null);
        const fileText = keys[key] ?? null;
        if (fileText === stateText) continue;
        if (name !== undefined && held[name].has(FROM_TEXT[name](fileText))) continue;
        return false;
      }
      return true;
    };
    // A record another tab has changed in this time may be that tab's. Any other is A's own, as A
    // held it in memory in this time, whatever the device took.
    for (const name of NAMES) {
      const changed = from.foreignAtStart[name] || foreignSamples[name] > from.foreignSamples[name];
      if (changed || held[name].has(FROM_TEXT[name](keys[RECORDS[name]]))) continue;
      problems.push(
        `the file (made at step ${String(madeAt)}) holds ${name} ${FROM_TEXT[name](keys[RECORDS[name]])}, and A held ${[...held[name]].join('|')}: no other tab had changed it`,
      );
    }
    const window = completed.slice(from.state);
    if (!window.some((state) => isRight(state.keys))) {
      const differs = (state: Readonly<Record<string, string>>): string =>
        [...new Set([...Object.keys(keys), ...Object.keys(state)])]
          .filter((key) => (keys[key] ?? null) !== (state[key] ?? null))
          .map((key) => {
            const name = ofKey(key);
            if (name === undefined) return `${key} (${keys[key] === undefined ? 'missing' : 'extra'})`;
            const mine = FROM_TEXT[name](keys[key]);
            return `${name} file ${mine} state ${FROM_TEXT[name](state[key])} held ${[...held[name]].join('|')}`;
          })
          .join('; ');
      problems.push(
        `the file (made at step ${String(madeAt)}) is no completed state of its time; per state, what differs:\n  ${window.map((state) => `step ${String(state.step)}: ${differs(state.keys)}`).join('\n  ')}`,
      );
    }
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
    return `${name} writes ${kindOfFault ?? 'work again'}`;
  };
  const faultA = (): string => {
    if (!web) return fault();
    const name = pick(NAMES);
    const kindOfFault = pick<FaultKind | null>(['reject', 'drop', 'quota', null]);
    if (kindOfFault === null) faultsOnA.delete(RECORDS[name]);
    else faultsOnA.set(RECORDS[name], kindOfFault);
    return `${name} writes of A alone ${kindOfFault ?? 'work again'}`;
  };
  const actions: (() => string)[] = [
    fault,
    fault,
    faultA,
    faultA,
    ...[0, 1, 2, 3].map((how) => () => `A ${record(0, how)}`),
    ...[0, 1, 2, 3].map((how) => () => `B ${record(1, how)}`),
    () => {
      const run = runOf(1);
      if (!web || run === null) return 'B cannot restore';
      sample();
      const file = pick(files);
      restoring += 1;
      run.extras.progressBackup
        .restore(file)
        .then(forgetSaved, () => undefined)
        .finally(() => {
          restoring -= 1;
        });
      return 'B restores a known file';
    },
    () => {
      const run = runOf(1);
      if (!web || run === null) return 'B cannot start over';
      sample();
      erasePending += 1;
      restoring += 1;
      run.extras.progressBackup
        .eraseAll()
        .then(forgetSaved, () => undefined)
        .finally(() => {
          restoring -= 1;
          erasePending -= 1;
          eraseDeleting = false;
          sample();
        });
      return 'B starts over';
    },
    () => {
      const run = runOf(0);
      if (run === null || exporting >= 2) return 'A does not export';
      sample();
      const from = startOf();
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
      if (messages.waiting() === 0) return 'no message between windows waits';
      messages.deliverOne(Math.floor(rng.next() * messages.waiting()));
      return 'a message between windows is delivered';
    },
    () => {
      if (!web) return 'no other window waits';
      vi.advanceTimersByTime(STEP_ASIDE_MS + 1);
      return 'ten seconds pass';
    },
    () => {
      // As a person taps "Try again" on a run that did not start.
      const failedTabs = tabs.filter((tab) => tab.get().phase === 'failed');
      for (const tab of failedTabs) tab.retry();
      return failedTabs.length > 0 ? 'a failed run is tried again' : 'no run has failed';
    },
    () => {
      lifecycleOfA.move('background');
      lifecycleOfA.move('active');
      return 'A goes to the background and back';
    },
  ];

  // After a cold start, what was saved in an ordinary save is there, unless a completed restore or
  // erase replaced it. The run is not the one that was playing: it reads what is stored.
  const checkKept = async (): Promise<void> => {
    faults.clear();
    faultsOnA.clear();
    const run = await coldStart();
    const store = run.extras.progressStores.forLanguage(SPANISH);
    for (const [word, heard] of confirmed.words) {
      const now = store.word(word);
      if (now === null) problems.push(`the word ${word} was saved and is gone after a cold start`);
      else if (now.oida < heard) {
        problems.push(`${word} was heard ${String(heard)} times when saved, ${String(now.oida)} after a cold start`);
      }
    }
    if (run.extras.progressStores.minutes < confirmed.minutes) {
      problems.push(
        `${String(confirmed.minutes)} minutes were saved, ${String(run.extras.progressStores.minutes)} after a cold start`,
      );
    }
    const day = run.engine.characterCreated ? run.engine.exportSave().townDay : 0;
    if (day < confirmed.townDay) {
      problems.push(`Town day ${String(confirmed.townDay)} was saved, ${String(day)} after a cold start`);
    }
    await run.dispose();
  };

  for (let step = 0; step < STEPS; step += 1) {
    stepNow = step;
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
    i < 300 &&
    (exporting > 0 ||
      restoring > 0 ||
      waiting.length > 0 ||
      events.waiting() > 0 ||
      messages.waiting() > 0);
    i += 1
  ) {
    for (const next of waiting.splice(0)) next.go();
    while (events.waiting() > 0) events.deliverOne(0);
    messages.releaseAll();
    // A restore that is still waiting for a window that stays gives up after ten seconds.
    if (web && i % 20 === 19) vi.advanceTimersByTime(STEP_ASIDE_MS + 1);
    await tick();
  }
  if (exporting > 0) problems.push('an export never ended');
  if (restoring > 0) problems.push('a restore or an erase never ended');
  messages.releaseAll();
  for (let index = 0; index < tabs.length; index += 1) await runOf(index)?.dispose();
  if (web) await checkKept();
  vi.useRealTimers();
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
