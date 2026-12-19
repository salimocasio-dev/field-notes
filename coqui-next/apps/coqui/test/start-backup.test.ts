// @vitest-environment node
// The backup against Town saves the app cannot open: a file is refused before it replaces
// anything, and the file the app makes is one it can restore.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { createRunController } from '../src/start/controller.ts';
import { startCoqui, type CoquiRun } from '../src/start/start.ts';
import { TOWN_SAVE_KEY, TOWN_UNREADABLE_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { welcomeFinished, WELCOME_SETTING_KEY } from '../src/start/welcome-once.ts';
import { device, DEVICES, startOptions } from './device.ts';
import { fakeNavigator } from './fake-host.ts';
import { encodeSave, makeSave } from './helpers.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

const saveKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const keptKey = `coqui.${townPackStorageSpace('es')}.${TOWN_UNREADABLE_SAVE_KEY}`;
const frenchKey = `coqui.${townPackStorageSpace('fr')}.${TOWN_SAVE_KEY}`;
const frenchKeptKey = `coqui.${townPackStorageSpace('fr')}.${TOWN_UNREADABLE_SAVE_KEY}`;

const HEALTHY = encodeSave(makeSave({ money: 40 }));
const NO_SUCH_DAY = encodeSave({ ...makeSave({ money: 7 }), lastRealDayUtc: '2026-11-31' });
const BROKEN = '  {bad';

const words = Array.from({ length: 30 }, (_, index) => `palabra_${String(index)}`);

/** Thirty words met and forty-three minutes studied. */
function study(run: CoquiRun): void {
  const store = run.extras.progressStores.forLanguage(SPANISH);
  for (const word of words) store.markMet(word);
  store.addMinutes(43);
}

const knowsAll = (run: CoquiRun): boolean => {
  const store = run.extras.progressStores.forLanguage(SPANISH);
  return words.every((word) => store.word(word) !== null);
};

const keysOf = (file: string): Record<string, string> =>
  (JSON.parse(file) as { keys: Record<string, string> }).keys;

const withKeys = (file: string, keys: Readonly<Record<string, string>>): string =>
  JSON.stringify({ ...(JSON.parse(file) as object), keys: { ...keysOf(file), ...keys } });

describe.each(DEVICES)('the backup on a %s', (kind) => {
  it.each([
    ['the active', saveKey],
    ['another', frenchKey],
  ])('refuses %s Town save with a day that is none, and changes nothing', async (_name, key) => {
    const phone = device(kind, { [saveKey]: HEALTHY });
    const run = await startCoqui(phone.host, startOptions);
    study(run);
    await run.flush();
    const file = withKeys(await run.extras.progressBackup.makeFile(), { [key]: NO_SUCH_DAY });
    const before = phone.stored();

    expect(() => run.extras.progressBackup.inspect(file)).toThrow(
      expect.objectContaining({ name: 'BackupFileError', reason: 'damaged' }),
    );
    await expect(run.extras.progressBackup.restore(file)).rejects.toMatchObject({
      name: 'BackupFileError',
      reason: 'damaged',
      detail: expect.stringContaining(key) as unknown,
    });
    expect(phone.stored()).toEqual(before);
    await expect(phone.journal.read()).resolves.toBeNull();
    await run.dispose();
  });

  it.each([
    ['Spanish', languageProgressKey(SPANISH.code), '{"w":"zzz"}'],
    ['French', languageProgressKey('fr'), '{"w":"zzz"}'],
    ['French', languageProgressKey('fr'), '{"w":"zzz","ear":{},"mouth":{},"primera":"x"}'],
  ])('refuses a %s record with a word it cannot read: %s %s', async (_name, key, word) => {
    const phone = device(kind, { [saveKey]: HEALTHY });
    const run = await startCoqui(phone.host, startOptions);
    study(run);
    await run.flush();
    const file = withKeys(await run.extras.progressBackup.makeFile(), {
      [key]: `{"palabras":{"zzz":${word}}}`,
    });
    const before = phone.stored();

    await expect(run.extras.progressBackup.restore(file)).rejects.toMatchObject({
      name: 'BackupFileError',
      reason: 'damaged',
      detail: expect.stringContaining(key) as unknown,
    });
    expect(phone.stored()).toEqual(before);
    await expect(phone.journal.read()).resolves.toBeNull();
    await run.dispose();
  });

  it('opens over a stored save with a day that is none, and keeps it', async () => {
    const phone = device(kind, { [saveKey]: NO_SUCH_DAY });
    const controller = createRunController(phone.host, { navigator: fakeNavigator });
    controller.start();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('ready');
    });
    const state = controller.get();
    if (state.phase !== 'ready') throw new Error('not ready');
    await state.run.flush();
    expect(phone.stored()[keptKey]).toBe(NO_SUCH_DAY);
    expect(phone.stored()[saveKey]).toBe(NO_SUCH_DAY);
    await state.run.dispose();
  });

  it.each([
    ['the active Town save is broken', { [saveKey]: BROKEN }, saveKey, keptKey],
    [
      'the French Town save is broken',
      { [saveKey]: HEALTHY, [frenchKey]: BROKEN },
      frenchKey,
      frenchKeptKey,
    ],
    [
      'the French day is none',
      { [saveKey]: HEALTHY, [frenchKey]: NO_SUCH_DAY },
      frenchKey,
      frenchKeptKey,
    ],
  ])('makes a file it can restore when %s', async (_name, seed, liveKey, asideKey) => {
    const raw = (seed as Record<string, string>)[liveKey];
    const phone = device(kind, seed);
    const run = await startCoqui(phone.host, startOptions);
    study(run);
    await run.flush();
    const before = phone.stored();

    const file = await run.extras.progressBackup.makeFile();
    // The export only reads.
    expect(phone.stored()).toEqual(before);
    expect(keysOf(file)).not.toHaveProperty([liveKey]);
    expect(keysOf(file)[asideKey]).toBe(raw);
    expect(run.extras.progressBackup.inspect(file)).toMatchObject({
      wordsByLanguage: { es: 30 },
      totalMinutes: 43,
    });
    await run.extras.progressBackup.restore(file);
    await run.dispose();

    const next = await startCoqui(phone.host, startOptions);
    await next.flush();
    expect(knowsAll(next)).toBe(true);
    expect(next.extras.progressStores.minutes).toBe(43);
    expect(phone.stored()[asideKey]).toBe(raw);
    await next.dispose();
  });

  it('keeps a second broken save beside an earlier copy, once', async () => {
    const seed = {
      [saveKey]: HEALTHY,
      [frenchKey]: BROKEN,
      [frenchKeptKey]: 'earlier',
      [`${frenchKeptKey}_2`]: 'another',
    };
    const phone = device(kind, seed);
    const run = await startCoqui(phone.host, startOptions);
    const kept = keysOf(await run.extras.progressBackup.makeFile());
    expect(kept[frenchKeptKey]).toBe('earlier');
    expect(kept[`${frenchKeptKey}_2`]).toBe('another');
    expect(kept[`${frenchKeptKey}_3`]).toBe(BROKEN);
    await run.dispose();

    const same = device(kind, { [saveKey]: HEALTHY, [frenchKey]: BROKEN, [frenchKeptKey]: BROKEN });
    const other = await startCoqui(same.host, startOptions);
    const once = keysOf(await other.extras.progressBackup.makeFile());
    expect(once[frenchKeptKey]).toBe(BROKEN);
    expect(once).not.toHaveProperty([`${frenchKeptKey}_2`]);
    await other.dispose();
  });

  it('leaves an empty Town save out of the file', async () => {
    const phone = device(kind, { [saveKey]: HEALTHY, [frenchKey]: '' });
    const run = await startCoqui(phone.host, startOptions);
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)).not.toHaveProperty([frenchKey]);
    expect(keysOf(file)).not.toHaveProperty([frenchKeptKey]);
    expect(() => run.extras.progressBackup.inspect(file)).not.toThrow();
    await run.dispose();
  });

  it.each([
    ['French', languageProgressKey('fr')],
    ['shared', SHARED_PROGRESS_KEY],
  ])('leaves an empty %s record out of the file, which opens and restores', async (_n, key) => {
    const phone = device(kind, { [saveKey]: HEALTHY, [key]: '' });
    const run = await startCoqui(phone.host, startOptions);
    const file = await run.extras.progressBackup.makeFile();
    expect(keysOf(file)).not.toHaveProperty([key]);
    expect(() => run.extras.progressBackup.inspect(file)).not.toThrow();
    await run.extras.progressBackup.restore(file);
    await run.dispose();
    const next = await startCoqui(phone.host, startOptions);
    await next.dispose();
  });

  it('makes no file over a broken language record', async () => {
    const phone = device(kind, { [saveKey]: HEALTHY, [languageProgressKey('fr')]: BROKEN });
    const run = await startCoqui(phone.host, startOptions);
    await expect(run.extras.progressBackup.makeFile()).rejects.toThrow(
      /the backup could not be opened again.*coqui\.fr\.palabras\.v1/u,
    );
    expect(phone.stored()[languageProgressKey('fr')]).toBe(BROKEN);
    await run.dispose();
  });
});

describe('welcome gate after start over, restore, and language switch', { timeout: 30_000 }, () => {
  const readyRun = (controller: ReturnType<typeof createRunController>, runNumber: number) =>
    vi.waitFor(
      () => {
        const state = controller.get();
        if (state.phase !== 'ready' || state.number !== runNumber) throw new Error('not ready');
        return state.run;
      },
      { timeout: 15_000 },
    );

  it.each(['es', 'ar'] as const)(
    'does not rewrite bienvenida after erasing all from %s, while normal language switch keeps it',
    async (startCode) => {
      const phone = device('browser', {
        [SHARED_PROGRESS_KEY]: JSON.stringify({ idioma: startCode }),
      });
      const controller = createRunController(phone.host, { navigator: fakeNavigator });
      controller.start();
      const first = await readyRun(controller, 1);
      expect(first.services.language.code).toBe(startCode);
      first.services.progressStore.setSetting(WELCOME_SETTING_KEY, 1);
      await first.flush();

      // Normal language switch carries bienvenida: 1 into the next language.
      const nextCode = startCode === 'es' ? 'fr' : 'es';
      first.extras.progressStores.currentLanguageCode = nextCode;
      const switched = await readyRun(controller, 2);
      expect(switched.services.language.code).toBe(nextCode);
      expect(welcomeFinished(switched.services.progressStore)).toBe(true);

      // Start over (eraseAll) resets welcome memory so the fresh Spanish run has no bienvenida: 1.
      await switched.extras.progressBackup.eraseAll();
      const erased = await readyRun(controller, 3);
      expect(erased.services.language.code).toBe('es');
      expect(welcomeFinished(erased.services.progressStore)).toBe(false);
      await erased.flush();
      expect(erased.services.progressStore.setting(WELCOME_SETTING_KEY)).toBe(0);
      expect(phone.stored()[languageProgressKey('es')] ?? '').not.toContain('"bienvenida":1');
      await erased.dispose();
    },
  );

  it('preserves the backup file bienvenida setting when restoring', async () => {
    const phone = device('browser', {});
    const controller = createRunController(phone.host, { navigator: fakeNavigator });
    controller.start();
    const first = await readyRun(controller, 1);
    const freshBackup = await first.extras.progressBackup.makeFile();

    first.services.progressStore.setSetting(WELCOME_SETTING_KEY, 1);
    await first.flush();
    await first.extras.progressBackup.restore(freshBackup);

    const restored = await readyRun(controller, 2);
    expect(welcomeFinished(restored.services.progressStore)).toBe(false);
    await restored.dispose();
  });
});
