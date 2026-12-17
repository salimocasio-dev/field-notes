// @vitest-environment node
// Choosing another language starts the app again with its course. That must never throw away what
// the device has not taken: a refused save keeps the run, tells the learner, and a later switch
// works once the device takes writes again.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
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
