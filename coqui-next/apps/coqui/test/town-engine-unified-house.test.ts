// @vitest-environment node
// The app's Town engine is built without the native Family House; the Town feature hosts
// the house with its unified quests and owns `quest.family_house` in the save.
import type { LoadedTownPack } from '@coqui/content';
import { isMet, townItemProgressKey } from '@coqui/contracts';
import { beforeAll, describe, expect, it } from 'vitest';

import { TOWN_SAVE_KEY, type AppTownEngine } from '../src/start/town-engine.ts';
import { changeOf, isEngineOwnedFlag } from '../src/start/town-external-change.ts';
import {
  changed,
  encodeSave,
  loadPack,
  makeEngine,
  makeSave,
  SEED_NOW,
  storedSave,
  ToggleStore,
  type SaveChanges,
} from './helpers.ts';

let pack: LoadedTownPack;
beforeAll(async () => {
  pack = await loadPack('es');
});

const FLAG = 'quest.family_house';

// What the old native engine wrote (family-house-save.ts: writeFamilyHouseFlag).
const LEGACY = {
  heldItemId: null,
  heldPropId: null,
  heldLiquidId: null,
  heldCanDrink: false,
  v: 1,
  questNumber: 3,
  taughtLedger: {},
  provenNeeds: [],
  scriptState: {
    scriptVersion: 4,
    step: 'q3GiveAbuela1',
    quest: 3,
    completedQuests: ['quest_house_00', 'quest_house_01', 'quest_house_02'],
    headlessPhase: 'task',
    headlessBeats: [],
    turnActive: false,
    turnModelPlaying: false,
  },
};

const UNIFIED = {
  v: 2,
  questFactory: 'family_house',
  questFactoryFrom: 0,
  scriptState: { step: 'q0SayMami' },
};

const seeded = (changes: SaveChanges = {}) =>
  new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(makeSave(changes)) });
const open = (store: ToggleStore) => makeEngine(pack, store);
const count = (engine: AppTownEngine) => {
  const seen = { emitted: 0 };
  engine.changes.subscribe(() => {
    seen.emitted += 1;
  });
  return seen;
};
const a1Ids = (): string[] =>
  Object.values(pack.items)
    .filter((item) => item.level === 'a1')
    .map((item) => item.id);

describe('AppTownEngine without the native Family House', () => {
  it.each([
    ['a fresh seeded save', {}],
    ['a save with a legacy native flag', { flags: { [FLAG]: LEGACY } }],
  ])('offers no native house on %s', async (_name, changes) => {
    const { engine } = open(seeded(changes));
    expect(engine.familyHouse).toBeNull();
    // Exactly the check @coqui/feature-town uses (supportsNativeFamilyHouse) to choose between the
    // native house and its unified FamilyHouseQuestRunner.
    expect(typeof Reflect.get(engine, 'dispatchFamilyHouse')).toBe('undefined');
    expect(typeof Reflect.get(engine, 'setFamilyHouseSpeechAvailable')).toBe('undefined');
    expect(typeof Reflect.get(engine, 'commitFamilyHouseSleep')).toBe('undefined');
    expect(engine.homeBuildingId).toBe('family_house');
    expect(engine.isA1KidMode).toBe(true);
    await engine.dispose();
  });

  it('keeps a legacy native flag verbatim, through opening and a saving action', async () => {
    const store = seeded({ flags: { [FLAG]: LEGACY } });
    const { engine } = open(store);
    expect(engine.exportSave().worldFlags[FLAG]).toEqual(LEGACY);
    engine.dispatch({ type: 'travelTo', buildingId: 'grocery_store', roomId: null });
    await engine.flushWrites();
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
    expect(storedSave(store).worldFlags[FLAG]).toEqual(LEGACY);
    await engine.dispose();
  });

  it('takes the feature\'s value for the flag without reloading the world engine', async () => {
    const store = seeded({ flags: { [FLAG]: LEGACY } });
    const { engine } = open(store);
    const seen = count(engine);
    await engine.writeExternalSave(
      encodeSave(changed(engine.exportSave(), { flags: { [FLAG]: UNIFIED } })),
    );
    expect(engine.exportSave().worldFlags[FLAG]).toEqual(UNIFIED);
    expect(storedSave(store).worldFlags[FLAG]).toEqual(UNIFIED);
    expect(seen.emitted).toBe(0);

    await engine.writeExternalSave(
      encodeSave(changed(engine.exportSave(), { flags: { [FLAG]: null } })),
    );
    expect(Object.hasOwn(engine.exportSave().worldFlags, FLAG)).toBe(false);
    expect(Object.hasOwn(storedSave(store).worldFlags, FLAG)).toBe(false);
    expect(seen.emitted).toBe(0);
    await engine.dispose();
  });

  it('carries the flag of a save it is given by loadSave', async () => {
    const { engine } = open(seeded({ flags: { [FLAG]: LEGACY } }));
    engine.loadSave(changed(engine.exportSave(), { flags: { [FLAG]: UNIFIED } }));
    expect(engine.exportSave().worldFlags[FLAG]).toEqual(UNIFIED);
    await engine.dispose();
  });
});

describe('who owns which world flag', () => {
  it('leaves quest.family_house to the feature', () => {
    expect(isEngineOwnedFlag(FLAG)).toBe(false);
    for (const key of ['world.x', 'lifeStage', 'movedOut', 'a1Stage']) {
      expect(isEngineOwnedFlag(key)).toBe(true);
    }
  });

  it('reports a change of the flag as set, or removed', () => {
    const base = makeSave({ flags: { [FLAG]: LEGACY } });
    const parsed = changed(base, { flags: { [FLAG]: UNIFIED } });
    const change = changeOf(parsed, base, true);
    expect(change.set).toEqual({ [FLAG]: UNIFIED });
    const gone = changeOf(changed(base, { flags: { [FLAG]: null } }), base, true);
    expect(gone.removed.has(FLAG)).toBe(true);
    expect(Object.hasOwn(gone.set, FLAG)).toBe(false);
  });
});

describe('what the Town feature records through AppTownEngine', () => {
  it('marks a taught word met, counts it once, and saves', async () => {
    const store = seeded();
    const { engine, progress } = open(store);
    const id = a1Ids()[0] ?? '';
    const item = pack.items[id];
    if (item === undefined) throw new Error('no a1 item');
    const key = townItemProgressKey(item);
    expect(isMet(progress, key)).toBe(false);
    const counter = (): unknown => engine.exportSave().worldFlags['world.newWordsMetToday'];
    const before = Number(counter());
    await engine.flushWrites();
    const written = store.payloads.length;
    engine.recordWordMet(id);
    expect(isMet(progress, key)).toBe(true);
    expect(Number(counter())).toBe(before + 1);
    await engine.flushWrites();
    expect(store.payloads.length).toBeGreaterThan(written);
    engine.recordWordMet(id);
    expect(Number(counter())).toBe(before + 1);
    await engine.dispose();
  });

  it('grades a check once, saves it, and remembers it after a reopen', async () => {
    const store = seeded();
    const { engine, progress } = open(store);
    const id = a1Ids()[0] ?? '';
    const item = pack.items[id];
    if (item === undefined) throw new Error('no a1 item');
    const key = townItemProgressKey(item);
    engine.recordWordMet(id);
    await engine.flushWrites();
    const outcome = {
      outcomeId: `family_house:3:step:0:${String(SEED_NOW)}`,
      occurredAtMs: SEED_NOW,
      wordId: id,
      skill: 'ear',
      ok: true,
    } as const;
    const answers = (): number => progress.word(key)?.ear.n ?? 0;
    const n = answers();
    const written = store.payloads.length;
    expect(engine.recordLearningOutcome(outcome)).toBe(true);
    expect(answers()).toBe(n + 1);
    await engine.flushWrites();
    expect(store.payloads.length).toBeGreaterThan(written);

    expect(engine.recordLearningOutcome(outcome)).toBe(false);
    expect(answers()).toBe(n + 1);
    await engine.dispose();

    const again = makeEngine(pack, store).engine;
    expect(again.recordLearningOutcome(outcome)).toBe(false);
    await again.dispose();
  });
});
