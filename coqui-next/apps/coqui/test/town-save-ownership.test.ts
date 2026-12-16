// @vitest-environment node
// town_save_ownership_test.dart: the engine is the one record of the Town save; every world flag
// has one owner.
import type { LoadedTownPack } from '@coqui/content';
import type { TownSave } from '@coqui/contracts';
import { beforeAll, describe, expect, it } from 'vitest';

import { TOWN_SAVE_KEY, type AppTownEngine } from '../src/start/town-engine.ts';
import {
  changed,
  encodeSave,
  loadPack,
  makeEngine,
  makeSave,
  storedSave,
  ToggleStore,
  type SaveChanges,
} from './helpers.ts';

let pack: LoadedTownPack;
beforeAll(async () => {
  pack = await loadPack('es');
});

const seeded = (changes: SaveChanges = {}) =>
  new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(makeSave(changes)) });
const open = (store: ToggleStore, a1Done = false) => makeEngine(pack, store, { a1Done });
const travel = (buildingId: string) => ({ type: 'travelTo', buildingId, roomId: null }) as const;
const sleep = { type: 'sleepAtHome' } as const;
const outside = (engine: AppTownEngine, changes: SaveChanges) =>
  engine.writeExternalSave(encodeSave(changed(engine.exportSave(), changes)));
const growUp = (engine: AppTownEngine) =>
  encodeSave(
    changed(engine.exportSave(), {
      building: 'home',
      room: 'home_living',
      flags: { lifeStage: 'a2_adult', movedOut: true },
    }),
  );
const restored = (store: ToggleStore): TownSave => open(store).engine.exportSave();
const count = (engine: AppTownEngine) => {
  const seen = { emitted: 0 };
  engine.changes.subscribe(() => {
    seen.emitted += 1;
  });
  return seen;
};

describe('AppTownEngine save ownership', () => {
  it('feature flags and engine state round trip through the store', async () => {
    const store = seeded();
    const { engine } = open(store);
    await outside(engine, { flags: { enteredLiving: true } });
    engine.dispatch(sleep);
    await engine.flushWrites();
    expect(storedSave(store).worldFlags['enteredLiving']).toBe(true);
    expect(storedSave(store).townDay).toBe(2);
    const again = open(store).engine;
    expect(again.exportSave().worldFlags['enteredLiving']).toBe(true);
    expect(again.exportSave().townDay).toBe(2);
    expect(again.characterCreated).toBe(true);
  });

  it('a stale outside save does not roll back what the engine owns', async () => {
    const store = seeded();
    const { engine } = open(store);
    engine.dispatch(sleep);
    await engine.flushWrites();
    const fresh = engine.exportSave();
    const worldKeys = Object.keys(fresh.worldFlags).filter((key) => key.startsWith('world.'));
    await engine.writeExternalSave(
      encodeSave({
        ...fresh,
        townDay: 0,
        money: fresh.money - 15,
        normalDailyNeedTarget: 1,
        lastRealDayUtc: '2000-01-01',
        worldFlags: {
          ...fresh.worldFlags,
          ...Object.fromEntries(worldKeys.map((key) => [key, 'stale'])),
          'world.staleOnly': true,
        },
      }),
    );
    await engine.flushWrites();
    for (const saved of [engine.exportSave(), storedSave(store)]) {
      expect(saved.money).toBe(fresh.money);
      expect(saved.townDay).toBe(fresh.townDay);
      expect(saved.lastRealDayUtc).toBe(fresh.lastRealDayUtc);
      expect(saved.worldFlags).toEqual(fresh.worldFlags);
    }
  });

  it('two outside writes both keep their keys, and a removed key stays removed', async () => {
    const store = seeded();
    const { engine } = open(store);
    await outside(engine, { flags: { porchSeen: true } });
    await outside(engine, { flags: { roomScript: 'done' } });
    expect(engine.exportSave().worldFlags['porchSeen']).toBe(true);
    await outside(engine, { flags: { porchSeen: null } });
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    for (const saved of [engine.exportSave(), storedSave(store)]) {
      expect(saved.worldFlags).not.toHaveProperty('porchSeen');
      expect(saved.worldFlags['roomScript']).toBe('done');
    }
  });

  it('a home swap keeps money, day, flags and appearance, and tells listeners', async () => {
    const { engine } = open(seeded({ flags: { roomScript: 'done' } }));
    expect(engine.homeBuildingId).toBe('family_house');
    engine.dispatch(sleep);
    const before = engine.exportSave();
    const seen = count(engine);
    await outside(engine, { flags: { movedOut: true, lifeStage: 'a2_adult' } });
    await engine.flushWrites();
    expect(engine.homeBuildingId).toBe('home');
    expect(seen.emitted).toBeGreaterThan(0);
    const after = engine.exportSave();
    expect(after.money).toBe(before.money);
    expect(after.townDay).toBe(before.townDay);
    expect(after.appearance).toEqual(before.appearance);
    expect(after.worldFlags['roomScript']).toBe('done');
    expect(after.worldFlags['movedOut']).toBe(true);
  });

  it('a home swap through dispatch keeps feature flags in the store', async () => {
    const store = seeded();
    const { engine, progress } = open(store);
    await outside(engine, { flags: { roomScript: 'done' } });
    expect(engine.homeBuildingId).toBe('family_house');
    progress.markA1Done();
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(engine.homeBuildingId).toBe('home');
    expect(storedSave(store).worldFlags['roomScript']).toBe('done');
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
  });

  it('a late room save built on a kid snapshot cannot undo grow-up', async () => {
    const store = seeded();
    const { engine } = open(store);
    const stale = engine.exportSave().worldFlags;
    await outside(engine, { flags: { lifeStage: 'a2_adult', movedOut: true } });
    engine.dispatch(travel('home'));
    await engine.flushWrites();
    await outside(engine, { flags: { ...stale, roomScript: 'late' } });
    await engine.flushWrites();
    expect(engine.homeBuildingId).toBe('home');
    for (const saved of [engine.exportSave(), storedSave(store), restored(store)]) {
      expect(saved.worldFlags['movedOut']).toBe(true);
      expect(saved.worldFlags['lifeStage']).toBe('a2_adult');
      expect(saved.worldFlags['roomScript']).toBe('late');
    }
  });

  it('an outside a1Stage is ignored once the character exists', async () => {
    const store = seeded();
    const { engine } = open(store);
    const stage = engine.exportSave().worldFlags['a1Stage'];
    const seen = count(engine);
    await outside(engine, { flags: { a1Stage: 'a1_stale_stage', roomScript: 'late' } });
    await engine.flushWrites();
    expect(seen.emitted).toBe(0);
    for (const saved of [engine.exportSave(), storedSave(store)]) {
      expect(saved.worldFlags['a1Stage']).toBe(stage);
      expect(saved.worldFlags['roomScript']).toBe('late');
    }
  });

  it('before the character is made, any life stage may be chosen', async () => {
    const store = new ToggleStore();
    const { engine } = open(store);
    const base = makeSave({ flags: { characterCreated: null } });
    await engine.writeExternalSave(
      encodeSave(changed(base, { flags: { lifeStage: 'a2_adult', movedOut: true } })),
    );
    expect(engine.exportSave().worldFlags['lifeStage']).toBe('a2_adult');
    expect(engine.characterCreated).toBe(false);
    await engine.writeExternalSave(
      encodeSave(changed(base, { flags: { lifeStage: 'a1_kid', movedOut: false } })),
    );
    await engine.flushWrites();
    expect(engine.exportSave().worldFlags['lifeStage']).toBe('a1_kid');
    expect(storedSave(store).worldFlags['lifeStage']).toBe('a1_kid');
  });

  it.each([
    ['a room flag', { flags: { roomScript: 'x' } }],
    ['nothing but an equal nested map', {}],
  ])('writing %s does not reload the world engine', async (_name, changes) => {
    const store = seeded({ flags: { 'quest.family_house': { questNumber: 7, steps: [1, 2] } } });
    const { engine } = open(store);
    const seen = count(engine);
    await outside(engine, changes);
    await engine.flushWrites();
    expect(seen.emitted).toBe(0);
    expect(storedSave(store).worldFlags['quest.family_house']).toEqual({
      questNumber: 7,
      steps: [1, 2],
    });
  });
});

describe('a life-stage move is applied only once its save is written', () => {
  it.each([false, true])('a throwing grow-up write keeps the kid (A1 done: %s)', async (a1Done) => {
    const store = seeded();
    const { engine } = open(store, a1Done);
    const home = engine.homeBuildingId;
    store.throwOnWrite = true;
    await expect(engine.writeExternalSave(growUp(engine))).rejects.toThrow('simulated');
    expect(engine.homeBuildingId).toBe(home);
    expect(engine.exportSave().worldFlags['lifeStage']).toBe('a1_kid');
    expect(engine.exportSave().worldFlags['movedOut']).toBe(false);
    expect(engine.saveFailed.get()).toBe(true);
    store.throwOnWrite = false;
    engine.dispatch(sleep);
    await engine.flushWrites();
    expect(storedSave(store).worldFlags['lifeStage']).toBe('a1_kid');
    expect(storedSave(store).worldFlags['movedOut']).toBe(false);
  });

  it('an earlier queued write never carries a move whose own write throws', async () => {
    const store = seeded();
    const { engine } = open(store);
    const release = store.hold();
    store.throwOnCall = 3;
    engine.dispatch(travel('grocery_store'));
    const room = outside(engine, { flags: { roomScript: 'x' } });
    const failed = expect(engine.writeExternalSave(growUp(engine))).rejects.toThrow('simulated');
    release();
    await room;
    await failed;
    await engine.flushWrites();
    expect(store.payloads.length).toBeGreaterThan(0);
    for (const raw of store.payloads) expect(raw).not.toContain('"movedOut":true');
    for (const saved of [engine.exportSave(), storedSave(store)]) {
      expect(saved.worldFlags['lifeStage']).toBe('a1_kid');
      expect(saved.worldFlags['roomScript']).toBe('x');
    }
  });

  it('the same grow-up write, retried, is kept', async () => {
    const store = seeded();
    const { engine } = open(store);
    store.throwOnWrite = true;
    await expect(engine.writeExternalSave(growUp(engine))).rejects.toThrow('simulated');
    store.throwOnWrite = false;
    await engine.writeExternalSave(growUp(engine));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(engine.homeBuildingId).toBe('home');
    expect(storedSave(store).worldFlags['lifeStage']).toBe('a2_adult');
    expect(storedSave(store).currentBuildingId).toBe('home');
  });

  it.each([false, true])(
    'flags changed and removed while the move waits stay so (day passed first: %s)',
    async (sleepFirst) => {
      const quest = (questNumber: number) => ({ questNumber, steps: [1, 2] });
      const store = seeded({
        flags: { temp: true, 'quest.family_house': quest(7), 'quest.other': quest(1) },
      });
      const { engine } = open(store);
      const release = store.hold();
      if (sleepFirst) engine.dispatch(sleep);
      const move = engine.writeExternalSave(growUp(engine));
      const edit = outside(engine, {
        flags: {
          roomScript: 'late',
          temp: null,
          'quest.family_house': quest(8),
          'quest.other': null,
        },
      });
      release();
      await move;
      await edit;
      await engine.flushWrites();
      for (const saved of [engine.exportSave(), storedSave(store), restored(store)]) {
        expect(saved.worldFlags['lifeStage']).toBe('a2_adult');
        expect(saved.worldFlags['roomScript']).toBe('late');
        expect(saved.worldFlags).not.toHaveProperty('temp');
        expect(saved.worldFlags).not.toHaveProperty(['quest.other']);
        expect(saved.worldFlags['quest.family_house']).toEqual(quest(8));
        expect(saved.townDay).toBe(sleepFirst ? 2 : 1);
      }
    },
  );

  it('flushWrites waits for the follow-up write queued by a held move', async () => {
    const store = seeded();
    const { engine } = open(store);
    const release = store.hold();
    const move = engine.writeExternalSave(growUp(engine));
    let flushed = false;
    const flush = engine.flushWrites().then(() => {
      flushed = true;
    });
    engine.dispatch(sleep);
    await Promise.resolve();
    expect(flushed).toBe(false);
    release();
    await flush;
    await move;
    expect(storedSave(store).worldFlags['lifeStage']).toBe('a2_adult');
    expect(storedSave(store).townDay).toBe(2);
    expect(store.payloads.length).toBeGreaterThanOrEqual(2);
    expect(store.payloads.at(-1)).toBe(store.read(TOWN_SAVE_KEY));
  });

  it('a trip and a day made while the move is held are kept', async () => {
    const store = seeded();
    const { engine } = open(store);
    const release = store.hold();
    const move = outside(engine, { flags: { lifeStage: 'a2_adult', movedOut: true } });
    engine.dispatch(sleep);
    engine.dispatch(travel('grocery_store'));
    release();
    await move;
    await engine.flushWrites();
    for (const saved of [engine.exportSave(), storedSave(store), restored(store)]) {
      expect(saved.worldFlags['movedOut']).toBe(true);
      expect(saved.townDay).toBe(2);
      expect(saved.currentBuildingId).toBe('grocery_store');
    }
  });

  it('the move is not in memory until its write is done', async () => {
    const { engine } = open(seeded());
    const seen = count(engine);
    const write = engine.writeExternalSave(growUp(engine));
    expect(engine.exportSave().worldFlags['lifeStage']).toBe('a1_kid');
    expect(engine.homeBuildingId).toBe('family_house');
    await write;
    expect(engine.exportSave().worldFlags['lifeStage']).toBe('a2_adult');
    expect(engine.homeBuildingId).toBe('home');
    expect(seen.emitted).toBeGreaterThan(0);
  });
});
