// @vitest-environment node
// Every stored record, damaged one way at a time, under the real start: the app opens or says
// the progress could not be opened, keeps a Town save it cannot open, and never makes a backup
// it would refuse.
import { languageProgressKey, SHARED_PROGRESS_KEY, SPANISH } from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { afterEach, describe, expect, it, vi } from 'vitest';

import { createRunController } from '../src/start/controller.ts';
import { startCoqui } from '../src/start/start.ts';
import { openableTownSave, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { townPackStorageSpace } from '../src/start/town-packs.ts';
import { device, DEVICES, startOptions, type DeviceKind } from './device.ts';
import { fakeNavigator } from './fake-host.ts';
import { encodeSave, makeSave, SEED_NOW } from './helpers.ts';

afterEach(() => {
  vi.unstubAllGlobals();
});

type Seed = Readonly<Record<string, string>>;

const spanishKey = languageProgressKey(SPANISH.code);
const frenchKey = languageProgressKey('fr');
const legacyKey = 'coqui.palabras.v1';
const activeKey = `coqui.${townPackStorageSpace('es')}.${TOWN_SAVE_KEY}`;
const inactiveKey = `coqui.${townPackStorageSpace('fr')}.${TOWN_SAVE_KEY}`;

/** The records of a learner with Spanish and French progress, as the stores write them. */
function healthy(): Seed {
  const written = new Map<string, string>();
  const kv = new FakeKeyValueStore();
  const write = kv.write.bind(kv);
  kv.write = (key, value) => {
    written.set(key, value);
    return write(key, value);
  };
  const stores = new ProgressStores(kv, new FakeClock(SEED_NOW));
  stores.forLanguage(SPANISH).markMet('perro');
  stores.forLanguage(SPANISH).addMinutes(43);
  stores.forLanguage({ ...SPANISH, code: 'fr' }).markMet('chien');
  stores.dispose();
  return {
    ...Object.fromEntries(written),
    [activeKey]: encodeSave(makeSave({ money: 40 })),
    [inactiveKey]: encodeSave(makeSave({ money: 12 })),
  };
}

const BASE = healthy();

/** `seed` with `raw` under `key`, or without the key. */
function damaged(seed: Seed, key: string, raw: string | null): Seed {
  const next: Record<string, string> = { ...seed };
  if (raw === null) Reflect.deleteProperty(next, key);
  else next[key] = raw;
  return next;
}

/** An old learner has only the old record and the Town. */
const OLD = damaged(
  damaged(damaged(BASE, spanishKey, null), SHARED_PROGRESS_KEY, null),
  frenchKey,
  null,
);

const RECORDS: readonly (readonly [string, string, Seed])[] = [
  ['the shared record', SHARED_PROGRESS_KEY, BASE],
  ['the Spanish record', spanishKey, BASE],
  ['the French record', frenchKey, BASE],
  ['the old Spanish record', legacyKey, { ...OLD, [legacyKey]: BASE[spanishKey] ?? '' }],
  ['the active Town save', activeKey, BASE],
  ['the other Town save', inactiveKey, BASE],
];

const WHOLE: readonly (readonly [string, string | null])[] = [
  ['missing', null],
  ['empty', ''],
  ['broken JSON', '{bad'],
  ['a list', '[]'],
  ['a string', '"x"'],
  ['a number', '5'],
  ['null', 'null'],
];

/** A Town save with `field` set to `json`, which is JSON text and so can say 1e999. */
function townWith(field: string, json: string): string {
  const save = JSON.parse(encodeSave(makeSave())) as Record<string, unknown>;
  save[field] = '#';
  return JSON.stringify(save).replace('"#"', json);
}

const townWithFlags = (flags: Record<string, unknown>): string => encodeSave(makeSave({ flags }));

const FIELDS = Object.keys(JSON.parse(encodeSave(makeSave())) as object);
const ODD = ['true', '"NaN"', '-5', '1e308', '1e999', 'null'];
const day = (value: string): string => townWith('lastRealDayUtc', JSON.stringify(value));
const plan = { id: 'plan_1', wordId: 'cama', buildingId: 'nowhere', timeBlock: 'morning' };

const TOWN: readonly (readonly [string, string])[] = [
  ...FIELDS.flatMap((field) =>
    ODD.map((json) => [`${field} is ${json}`, townWith(field, json)] as const),
  ),
  ['the building is unknown', townWith('currentBuildingId', '"nowhere"')],
  ['the room is unknown', townWith('currentRoomId', '"nowhere"')],
  ['the schema is newer', townWith('schemaVersion', '2')],
  ['the day is not a day', day('not a day')],
  ['the day is impossible', day('2026-11-31')],
  // The world engine walks every day since the save; the app hands it no day further back than 400.
  ['the day is ten years back', day('2016-11-20')],
  ['the day is centuries back', day('1000-01-01')],
  ['the day is in year 0', day('0000-01-01')],
  ['the day is in the far future', day('9999-12-31')],
  ['a plan is long due', townWith('activePlans', JSON.stringify([{ ...plan, townDay: -9 }]))],
  ['a plan is far off', townWith('activePlans', JSON.stringify([{ ...plan, townDay: 1e308 }]))],
  ['the flags are of the wrong types', townWithFlags({ lifeStage: 5, movedOut: 'x', a1Stage: [] })],
  [
    'the engine flags are of the wrong types',
    townWithFlags({
      'world.dailyState': 5,
      'world.paidExpenses': 'x',
      'world.homeItemStates': [],
      'world.nextPlanSeq': 'x',
      'world.recurringPlanIds': {},
    }),
  ],
];

const SHARED_VALUES: readonly (readonly [string, string])[] = [
  ...['"de"', '"a b"', '""', '5', '"fr-XYZ"', '"__proto__"', '"constructor"'].map(
    (language) => [`the language is ${language}`, `{"idioma":${language},"v":1}`] as const,
  ),
  ['the days are a number', '{"dias":5}'],
  ['the languages are a string', '{"idiomas":"x"}'],
  ['the minutes are a string', '{"minutos":"x"}'],
];

const CASES: readonly (readonly [string, string, Seed, string | null])[] = [
  ...RECORDS.flatMap(([record, key, seed]) =>
    WHOLE.map(([how, raw]) => [`${record} is ${how}`, key, seed, raw] as const),
  ),
  ...RECORDS.slice(4).flatMap(([record, key, seed]) =>
    TOWN.map(([how, raw]) => [`in ${record} ${how}`, key, seed, raw] as const),
  ),
  ...SHARED_VALUES.map(
    ([how, raw]) => [`in the shared record ${how}`, SHARED_PROGRESS_KEY, BASE, raw] as const,
  ),
];

const isTownKey = (key: string): boolean => key === activeKey || key === inactiveKey;

async function survives(kind: DeviceKind, key: string, seed: Seed): Promise<void> {
  const raw = seed[key] ?? '';
  const lost = isTownKey(key) && raw !== '' && openableTownSave(raw) === null;
  const phone = device(kind, seed);
  const controller = createRunController(phone.host, { navigator: fakeNavigator });
  const began = Date.now();
  controller.start();
  await vi.waitFor(
    () => {
      expect(controller.get().phase).not.toBe('loading');
    },
    { timeout: 10_000 },
  );
  // A start that never comes back does not throw.
  expect(Date.now() - began).toBeLessThan(10_000);
  const state = controller.get();
  if (state.phase !== 'ready') {
    expect(state).toEqual({ phase: 'failed', reason: 'progress' });
    expect(phone.stored()).toEqual(seed);
    return;
  }
  const { run } = state;

  // Play until the Town saves, then look for the text that could not be opened.
  await run.engine.writeExternalSave(encodeSave(makeSave()));
  run.engine.dispatch({ type: 'travelTo', buildingId: 'grocery_store', roomId: null });
  await run.flush();
  expect(openableTownSave(phone.stored()[activeKey] ?? '')).not.toBeNull();
  if (lost) expect(Object.values(phone.stored())).toContain(raw);

  let file: string;
  try {
    file = await run.extras.progressBackup.makeFile();
  } catch (error) {
    // Only a record of words or days can stop an export, never a Town save.
    expect(isTownKey(key), String(error)).toBe(false);
    await run.dispose();
    return;
  }
  run.extras.progressBackup.inspect(file);
  await run.extras.progressBackup.restore(file);
  await run.dispose();
  const next = await startCoqui(phone.host, startOptions);
  if (lost) expect(Object.values(phone.stored())).toContain(raw);
  if (key !== spanishKey && key !== legacyKey) {
    expect(next.extras.progressStores.forLanguage(SPANISH).word('perro')).not.toBeNull();
  }
  await next.dispose();
}

describe.each(DEVICES)('a damaged record on a %s', (kind) => {
  it.each(CASES)('%s', { timeout: 30_000 }, async (_name, key, seed, raw) => {
    await survives(kind, key, damaged(seed, key, raw));
  });

  it('says the progress cannot be opened for a word the Spanish record cannot read, once', async () => {
    const seed = damaged(BASE, spanishKey, '{"palabras":{"zzz":{"w":"zzz"}}}');
    const phone = device(kind, seed);
    let starts = 0;
    const controller = createRunController(phone.host, {
      navigator: fakeNavigator,
      run: (host, options) => {
        starts += 1;
        return startCoqui(host, options);
      },
    });
    controller.start();
    await vi.waitFor(() => {
      expect(controller.get().phase).toBe('failed');
    });
    expect(controller.get()).toEqual({ phase: 'failed', reason: 'progress' });
    expect(starts).toBe(1);
    expect(phone.stored()).toEqual(seed);
  });

  // Known and accepted: `@coqui/progress` opens a record of broken JSON as an empty one.
  it.each([
    ['Spanish', spanishKey],
    ['shared', SHARED_PROGRESS_KEY],
  ])('opens a broken %s record empty', async (_name, key) => {
    const phone = device(kind, damaged(BASE, key, '{bad'));
    const run = await startCoqui(phone.host, startOptions);
    const store = run.extras.progressStores.forLanguage(SPANISH);
    if (key === spanishKey) expect(store.word('perro')).toBeNull();
    else expect(run.extras.progressStores.minutes).toBe(0);
    await run.dispose();
  });
});
