// @vitest-environment node
// Choosing another language starts the app again with its course. That must never throw away what
// the device has not taken: a refused save keeps the run, tells the learner, and a later switch
// works once the device takes writes again.
import { courseLanguage, languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, DEVICES, startOptions, type DeviceKind } from './device.ts';
import { encodeSave, HOUSE_DONE, makeSave } from './helpers.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const townKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const wordsKey = languageProgressKey(SPANISH.code);
const SEED = { [townKey]: encodeSave(makeSave({ flags: HOUSE_DONE })) };

const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;
const spanish = (run: CoquiRun) => run.extras.progressStores.forLanguage(SPANISH);
const choose = (run: CoquiRun, code: string): void => {
  run.extras.progressStores.currentLanguageCode = code;
};
const refused = (run: CoquiRun): boolean => run.languageRefused.get();
/** `vi.waitFor` with room for a slow machine: the default is a second. */
const eventually = (check: () => void): Promise<void> => vi.waitFor(check, { timeout: 15_000 });
/** Lets every wait of a language switch that is not held finish. */
const settled = () => new Promise<void>((done) => setTimeout(done, 20));

async function begin(kind: DeviceKind) {
  const phone = device(kind, SEED);
  const restart = vi.fn();
  const run = await startCoqui(phone.host, { ...startOptions, restart });
  return { phone, restart, run };
}

describe.each(DEVICES)('choosing a language on a %s', { timeout: 30_000 }, (kind) => {
  it('restarts once when the device takes everything', async () => {
    const { restart, run } = await begin(kind);
    spanish(run).markMet('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    await settled();
    expect(restart).toHaveBeenCalledTimes(1);
    expect(refused(run)).toBe(false);
    await run.dispose();
  });

  it('keeps the run, the word and the export when the device refuses the language record', async () => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === wordsKey ? 'reject' : null));
    spanish(run).markMet('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();
    expect(run.extras.progressStores.currentLanguageCode).toBe('es');
    expect(spanish(run).word('perro')).not.toBeNull();
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)[wordsKey]).toContain('perro');
    await run.dispose();
  });

  it('switches once the device takes writes again, with nothing changed first', async () => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === wordsKey ? 'reject' : null));
    spanish(run).markMet('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });

    phone.setFault(null);
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    // The word reached the device: the next run, in French and then in Spanish again, has it.
    expect(phone.stored()[wordsKey]).toContain('perro');
    await run.dispose();
    const french = await startCoqui(phone.host, startOptions);
    expect(french.services.language.code).toBe('fr');
    choose(french, 'es');
    await french.dispose();
    const back = await startCoqui(phone.host, startOptions);
    expect(back.services.language.code).toBe('es');
    expect(back.extras.progressStores.forLanguage(SPANISH).word('perro')).not.toBeNull();
    await back.dispose();
  });

  it('clears the refusal when a later attempt starts and when nothing is unsaved', async () => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === wordsKey ? 'reject' : null));
    spanish(run).markMet('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    phone.setFault(null);
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    expect(refused(run)).toBe(false);
    await run.dispose();
  });

  it('keeps the run when the device refuses the shared record', async () => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === SHARED_PROGRESS_KEY ? 'reject' : null));
    spanish(run).addMinutes(5);
    choose(run, 'fr');
    await settled();
    await eventually(() => {
      expect(run.extras.progressStores.currentLanguageCode).toBe('es');
    });
    expect(restart).not.toHaveBeenCalled();
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)[SHARED_PROGRESS_KEY]).toContain('"minutos":5');
    phone.setFault(null);
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    await run.dispose();
  });

  it('switches after the device takes writes again when it had refused the Town save', async () => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === townKey ? 'reject' : null));
    run.engine.dispatch({ type: 'sleepAtHome' });
    await run.engine.flushWrites();
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();
    phone.setFault(null);
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    expect(phone.stored()[townKey]).toContain('"townDay":2');
    await run.dispose();
  });

  it('asks nothing twice while a check waits, and does nothing when the learner changed back', async () => {
    const { phone, restart, run } = await begin(kind);
    spanish(run).markMet('perro');
    const release = phone.holdWrites();
    choose(run, 'fr');
    choose(run, 'de');
    choose(run, 'fr');
    // The learner is back where they began before the writes are done.
    choose(run, 'es');
    release();
    await settled();
    expect(restart).not.toHaveBeenCalled();
    expect(refused(run)).toBe(false);
    expect(run.extras.progressStores.currentLanguageCode).toBe('es');
    await run.dispose();
  });

  it('does nothing when the run is over by the time the check has finished', async () => {
    const { phone, restart, run } = await begin(kind);
    spanish(run).markMet('perro');
    const release = phone.holdWrites();
    choose(run, 'fr');
    const closing = run.dispose();
    release();
    await closing;
    await settled();
    expect(restart).not.toHaveBeenCalled();
  });
});

// A phone's backend puts a value in its cache once the plugin answers: a plugin that drops a write
// still answers, and the gate reads its own echo. What the device really holds is read back before
// a run may end.
describe('choosing a language on a phone that says saved and has not saved', { timeout: 30_000 }, () => {
  interface Record {
    readonly name: string;
    readonly key: string;
    change(run: CoquiRun): Promise<void>;
    /** What the learner has, read from the run. */
    has(run: CoquiRun): boolean;
    /** The text of the export that holds it. */
    inFile(file: Readonly<globalThis.Record<string, string>>): boolean;
    /** A later change, when the device is well again. */
    later(run: CoquiRun): Promise<void>;
    hasLater(run: CoquiRun): boolean;
    laterInFile(file: Readonly<globalThis.Record<string, string>>): boolean;
  }
  const RECORDS: readonly Record[] = [
    {
      name: 'a language record',
      key: wordsKey,
      change: (run) => {
        spanish(run).markMet('perro');
        return Promise.resolve();
      },
      has: (run) => spanish(run).word('perro') !== null,
      inFile: (keys) => (keys[wordsKey] ?? '').includes('perro'),
      later: (run) => {
        spanish(run).markMet('gato');
        return Promise.resolve();
      },
      hasLater: (run) => spanish(run).word('perro') !== null && spanish(run).word('gato') !== null,
      laterInFile: (keys) => (keys[wordsKey] ?? '').includes('gato'),
    },
    {
      name: 'the shared record',
      key: SHARED_PROGRESS_KEY,
      change: (run) => {
        spanish(run).addMinutes(5);
        return Promise.resolve();
      },
      has: (run) => run.extras.progressStores.minutes === 5,
      inFile: (keys) => (keys[SHARED_PROGRESS_KEY] ?? '').includes('"minutos":5'),
      later: (run) => {
        spanish(run).addMinutes(2);
        return Promise.resolve();
      },
      hasLater: (run) => run.extras.progressStores.minutes === 7,
      laterInFile: (keys) => (keys[SHARED_PROGRESS_KEY] ?? '').includes('"minutos":7'),
    },
    {
      name: 'the Town save',
      key: townKey,
      change: async (run) => {
        run.engine.dispatch({ type: 'sleepAtHome' });
        await run.engine.flushWrites();
      },
      has: (run) => run.engine.exportSave().townDay === 2,
      inFile: (keys) => (keys[townKey] ?? '').includes('"townDay":2'),
      later: async (run) => {
        run.engine.dispatch({ type: 'sleepAtHome' });
        await run.engine.flushWrites();
      },
      hasLater: (run) => run.engine.exportSave().townDay === 3,
      laterInFile: (keys) => (keys[townKey] ?? '').includes('"townDay":3'),
    },
  ];
  const fileOf = async (run: CoquiRun) => keysOf(await run.extras.progressBackup.makeFile());

  describe.each(RECORDS)('of $name', (record) => {
    it('keeps the run, the progress and the export when the plugin drops the write, and switches once it does not', async () => {
      const { phone, restart, run } = await begin('phone');
      phone.setFault((write) => (write.key === record.key ? 'drop' : null));
      await record.change(run);
      choose(run, 'fr');
      await eventually(() => {
        expect(refused(run)).toBe(true);
      });
      expect(restart).not.toHaveBeenCalled();
      expect(run.extras.progressStores.currentLanguageCode).toBe('es');
      expect(record.has(run)).toBe(true);
      expect(record.inFile(await fileOf(run))).toBe(true);

      // The device is well again; the learner does nothing but choose again.
      phone.setFault(null);
      choose(run, 'fr');
      await eventually(() => {
        expect(restart).toHaveBeenCalledTimes(1);
      });
      expect(refused(run)).toBe(false);
      await run.dispose();

      // A cold start in French, then back to Spanish: it is all there.
      const french = await startCoqui(phone.host, { ...startOptions, restart });
      expect(french.services.language.code).toBe('fr');
      choose(french, 'es');
      await eventually(() => {
        expect(restart).toHaveBeenCalledTimes(2);
      });
      await french.dispose();
      const back = await startCoqui(phone.host, startOptions);
      expect(back.services.language.code).toBe('es');
      expect(record.has(back)).toBe(true);
      await back.dispose();
    });

    it('holds later saves, and no older value comes back, after a refused switch', async () => {
      const { phone, run } = await begin('phone');
      phone.setFault((write) => (write.key === record.key ? 'drop' : null));
      await record.change(run);
      choose(run, 'fr');
      await eventually(() => {
        expect(refused(run)).toBe(true);
      });
      phone.setFault(null);
      await record.later(run);
      await run.flush();
      expect(record.hasLater(run)).toBe(true);
      expect(record.laterInFile(await fileOf(run))).toBe(true);
      await run.dispose();
      const next = await startCoqui(phone.host, startOptions);
      expect(record.hasLater(next)).toBe(true);
      await next.dispose();
    });
  });

  it.each(['once', 'always'] as const)('keeps the run and the progress when the plugin refuses a flush (%s)', async (mode) => {
    const { phone, restart, run } = await begin('phone');
    spanish(run).markMet('perro');
    phone.setFlushFault(mode);
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();
    expect(spanish(run).word('perro')).not.toBeNull();
    // A device that refuses every flush makes no export either: that is the export's own rule.
    if (mode === 'always') await expect(fileOf(run)).rejects.toThrow();
    phone.setFlushFault(null);
    expect((await fileOf(run))[wordsKey]).toContain('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    await run.dispose();
    const french = await startCoqui(phone.host, startOptions);
    choose(french, 'es');
    await french.dispose();
    const back = await startCoqui(phone.host, startOptions);
    expect(back.extras.progressStores.forLanguage(SPANISH).word('perro')).not.toBeNull();
    await back.dispose();
  });

  it('keeps the run and the progress when the device cannot be read back', async () => {
    const { phone, restart, run } = await begin('phone');
    spanish(run).markMet('perro');
    phone.setReadFault(true);
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();
    expect(spanish(run).word('perro')).not.toBeNull();
    // An export reads the device too: it makes no file while the device cannot be read.
    await expect(fileOf(run)).rejects.toThrow();
    phone.setReadFault(false);
    expect((await fileOf(run))[wordsKey]).toContain('perro');
    choose(run, 'fr');
    await eventually(() => {
      expect(restart).toHaveBeenCalledTimes(1);
    });
    await run.dispose();
  });

  it('counts a record asked for while the check runs', async () => {
    const { phone, restart, run } = await begin('phone');
    spanish(run).markMet('perro');
    phone.setFault((write) => (write.key === wordsKey ? 'drop' : null));
    choose(run, 'fr');
    // Asked for while the check waits: the device drops it too.
    spanish(run).markMet('gato');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();
    expect((await fileOf(run))[wordsKey]).toContain('gato');
    await run.dispose();
  });
});

describe('the line about a language that did not change', { timeout: 30_000 }, () => {
  it.each(DEVICES)('goes when the Town saves again without another choice, on a %s', async (kind) => {
    const { phone, restart, run } = await begin(kind);
    phone.setFault((write) => (write.key === townKey ? 'reject' : null));
    run.engine.dispatch({ type: 'sleepAtHome' });
    await run.engine.flushWrites();
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    expect(restart).not.toHaveBeenCalled();

    phone.setFault(null);
    await run.flush();
    expect(phone.stored()[townKey]).toContain('"townDay":2');
    expect(refused(run)).toBe(false);
    await run.dispose();
  });

  it('stays while a switch is being checked', async () => {
    const { phone, run } = await begin('phone');
    phone.setFault((write) => (write.key === townKey ? 'reject' : null));
    run.engine.dispatch({ type: 'sleepAtHome' });
    await run.engine.flushWrites();
    choose(run, 'fr');
    await eventually(() => {
      expect(refused(run)).toBe(true);
    });
    phone.setFault(null);
    const release = phone.holdWrites();
    choose(run, 'fr');
    // The check has cleared the line as the attempt starts, and nothing may bring it back early.
    await settled();
    expect(refused(run)).toBe(false);
    release();
    await eventually(() => {
      expect(run.extras.progressStores.currentLanguageCode).toBe('fr');
    });
    await run.dispose();
  });
});

describe('available courses when switched away from Spanish', { timeout: 30_000 }, () => {
  it.each(['fr', 'ar'] as const)('keeps Spanish selectable when active language is %s', async (code) => {
    const phone = device('browser', {
      [SHARED_PROGRESS_KEY]: JSON.stringify({ idioma: code }),
    });
    const run = await startCoqui(phone.host, startOptions);
    expect(run.services.language.code).toBe(code);
    expect(run.extras.availableCourses.map((course) => courseLanguage(course).code)).toEqual([
      'es',
      'fr',
      'ar',
    ]);
    await run.dispose();
  });
});
