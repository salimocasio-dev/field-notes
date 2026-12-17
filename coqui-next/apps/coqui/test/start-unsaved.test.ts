// @vitest-environment node
// A device that did not take the last saves, for example because it is full: the backup file
// still holds what the learner has now, restores it, and the run goes on and saves it later.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { createRunController } from '../src/start/controller.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { encode, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, DEVICES, startOptions, type DeviceKind, type Fault } from './device.ts';
import { stubWebLocks } from './web-locks.ts';
import { fakeBrowser, fakeHost, fakeNavigator } from './fake-host.ts';
import { encodeSave, HOUSE_DONE, makeSave } from './helpers.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const townKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const SEED = { [townKey]: encodeSave(makeSave({ flags: HOUSE_DONE })) };

const language = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;

/** What a learner has: hearings of one word, minutes, days in the Town and words. */
interface Progress {
  readonly hearings: number;
  readonly minutes: number;
  readonly day: number;
  readonly words: number;
}

function progressOf(run: CoquiRun): Progress {
  const store = language(run);
  return {
    hearings: store.word('perro')?.oida ?? -1,
    minutes: run.extras.progressStores.minutes,
    day: run.engine.exportSave().townDay,
    words: Array.from(store.words).length,
  };
}

/** A night's sleep: the Town saves a new day. */
function sleep(run: CoquiRun): Promise<void> {
  run.engine.dispatch({ type: 'sleepAtHome' });
  return run.engine.flushWrites();
}

const BEFORE: Progress = { hearings: 0, minutes: 7, day: 1, words: 1 };

interface Target {
  readonly name: string;
  readonly key: string;
  /** The change that the device will not take. */
  change(run: CoquiRun): Promise<void>;
  readonly after: Progress;
  /** A later change, made when there is room again. */
  later(run: CoquiRun): Promise<void>;
  readonly end: Progress;
}

const TARGETS: readonly Target[] = [
  {
    name: 'a language record',
    key: wordsKey,
    change: (run) => {
      language(run).heard('perro');
      return Promise.resolve();
    },
    after: { ...BEFORE, hearings: 1 },
    later: (run) => {
      language(run).markMet('gato');
      return Promise.resolve();
    },
    end: { ...BEFORE, hearings: 1, words: 2 },
  },
  {
    name: 'the shared record',
    key: SHARED_PROGRESS_KEY,
    change: (run) => {
      language(run).addMinutes(36);
      return Promise.resolve();
    },
    after: { ...BEFORE, minutes: 43 },
    later: (run) => {
      language(run).addMinutes(1);
      return Promise.resolve();
    },
    end: { ...BEFORE, minutes: 44 },
  },
  {
    name: 'the Town save',
    key: townKey,
    change: (run) => sleep(run),
    after: { ...BEFORE, day: 2 },
    later: (run) => sleep(run),
    end: { ...BEFORE, day: 3 },
  },
];

const FAULTS: readonly (readonly [string, (key: string) => Fault])[] = [
  [
    'rejected once',
    (key) => {
      let done = false;
      return (write) => {
        if (write.key !== key || done) return null;
        done = true;
        return 'reject';
      };
    },
  ],
  ['rejected lastingly', (key) => (write) => (write.key === key ? 'reject' : null)],
  ['dropped', (key) => (write) => (write.key === key ? 'drop' : null)],
  // No room for anything longer than what is stored.
  ['too big for the room', () => (write) => (write.value.length > write.before ? 'reject' : null)],
];

/** A device with room that restores `file`, and is then started cold. */
async function restoredFrom(kind: DeviceKind, file: string): Promise<CoquiRun> {
  const fresh = device(kind, SEED);
  const run = await startCoqui(fresh.host, startOptions);
  await run.extras.progressBackup.restore(file);
  await run.dispose();
  return startCoqui(fresh.host, startOptions);
}

async function baseline(kind: DeviceKind) {
  const phone = device(kind, SEED);
  const run = await startCoqui(phone.host, startOptions);
  language(run).markMet('perro');
  language(run).addMinutes(7);
  await run.flush();
  expect(progressOf(run)).toEqual(BEFORE);
  return { phone, run };
}

describe.each(DEVICES)('a backup on a %s that did not take the last saves', (kind) => {
  describe.each(TARGETS)('of $name', (target) => {
    it.each(FAULTS)('holds the newest progress when it is %s', async (name, fault) => {
      const { phone, run } = await baseline(kind);
      phone.setFault(fault(target.key));
      await target.change(run);
      expect(progressOf(run)).toEqual(target.after);

      const file = await run.extras.progressBackup.makeFile();
      // A device that refused once takes it when the export asks again; any other still does not.
      if (name === 'rejected once') expect(phone.stored()[target.key]).toBe(keysOf(file)[target.key]);
      else expect(phone.stored()[target.key]).not.toBe(keysOf(file)[target.key]);
      const cold = await restoredFrom(kind, file);
      expect(progressOf(cold)).toEqual(target.after);
      await cold.dispose();

      // The export changed nothing, and the run goes on: it saves once there is room.
      phone.setFault(null);
      await target.later(run);
      await run.dispose();
      const next = await startCoqui(phone.host, startOptions);
      expect(progressOf(next)).toEqual(target.end);
      await next.dispose();
    });
  });

  it('makes a file equal to the stored text when the device took everything', async () => {
    const { phone, run } = await baseline(kind);
    await sleep(run);
    const file = await run.extras.progressBackup.makeFile();
    const stored = phone.stored();
    for (const key of [wordsKey, SHARED_PROGRESS_KEY, townKey]) {
      expect(keysOf(file)[key]).toBe(stored[key]);
    }
    await run.dispose();
  });

  it('puts the file together from storage alone when nothing is unsaved', async () => {
    const { phone, run } = await baseline(kind);
    const before = phone.stored();
    const file = await run.extras.progressBackup.makeFile();
    expect(phone.stored()).toEqual(before);
    expect(keysOf(file)).toEqual(before);
    await run.dispose();
  });

  it('keeps an empty feature key as it is, through export and restore', async () => {
    const key = 'coqui.video.transcript.clip';
    const { run } = await baseline(kind);
    const file = await run.extras.progressBackup.makeFile();
    const withMarker = JSON.stringify({
      ...(JSON.parse(file) as object),
      keys: { ...keysOf(file), [key]: '' },
    });
    const cold = await restoredFrom(kind, withMarker);
    const again = await cold.extras.progressBackup.makeFile();
    expect(keysOf(again)).toHaveProperty([key], '');
    await cold.dispose();
    await run.dispose();
  });

  it('does not put a Town the learner has not made in the file', async () => {
    const phone = device(kind, {});
    const run = await startCoqui(phone.host, startOptions);
    phone.setFault(() => 'reject');
    language(run).markMet('perro');
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)).not.toHaveProperty([townKey]);
    expect(keysOf(file)[wordsKey]).toContain('perro');
    await run.dispose();
  });

  it('keeps the unreadable Town save aside while the engine record takes its key', async () => {
    const broken = '  {bad';
    const phone = device(kind, { [townKey]: broken });
    // The copy of the unreadable save is refused, so the engine writes nothing.
    phone.setFault((write) => (write.key.endsWith('town_save_unreadable') ? 'reject' : null));
    const run = await startCoqui(phone.host, startOptions);
    await run.engine.writeExternalSave(SEED[townKey] ?? '').catch(() => undefined);
    expect(run.engine.saveFailed.get()).toBe(true);
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)[townKey]).toBe(encode(run.engine.exportSave()));
    expect(Object.values(keysOf(file))).toContain(broken);
    await run.dispose();
  });
});

describe('a backup made while a write is under way', () => {
  it('holds the text of that write', async () => {
    const phone = device('phone', SEED);
    const run = await startCoqui(phone.host, startOptions);
    const release = phone.holdWrites();
    language(run).markMet('perro');
    const made = run.extras.progressBackup.makeFile();
    await new Promise((done) => setTimeout(done, 0));
    release();
    const file = await made;
    expect(keysOf(file)[wordsKey]).toContain('perro');
    await run.dispose();
  });
});

describe('a backup made by a run another tab has overtaken', () => {
  it('makes no file of it, and the next run holds the other tab\'s progress and nothing older', async () => {
    stubWebLocks();
    const browser = fakeBrowser();
    browser.memory.setItem(townKey, SEED[townKey] ?? '');
    const open = async () => {
      const fake = fakeHost({ browser });
      const controller = createRunController(fake.host, { navigator: fakeNavigator });
      controller.start();
      await vi.waitFor(() => {
        expect(controller.get().phase).toBe('ready');
      });
      const state = controller.get();
      if (state.phase !== 'ready') throw new Error('not ready');
      return { controller, run: state.run };
    };
    const a = await open();
    const b = await open();
    language(b.run).markMet('perro');
    await b.run.flush();
    const theirs = browser.memory.getItem(wordsKey);

    // A has not heard yet: its own save is refused by the comparison, and it is overtaken.
    language(a.run).markMet('gato');
    await expect(a.run.extras.progressBackup.makeFile()).rejects.toThrow(
      /no file was made: the app started again meanwhile/,
    );
    await vi.waitFor(() => {
      const state = a.controller.get();
      expect(state.phase === 'ready' && state.run !== a.run).toBe(true);
    });
    const state = a.controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    const file = await state.run.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toBe(theirs);
    expect(keysOf(file)[wordsKey]).not.toContain('gato');
    await b.run.dispose();
    await state.run.dispose();
  });
});
