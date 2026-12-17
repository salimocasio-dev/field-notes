// @vitest-environment node
// town_save_resilience_test.dart, the AppTownEngine group.
import type { LoadedTownPack } from '@coqui/content';
import { beforeAll, describe, expect, it, vi } from 'vitest';

import { TOWN_SAVE_KEY, TOWN_UNREADABLE_SAVE_KEY } from '../src/start/town-engine.ts';
import {
  encodeSave,
  loadPack,
  makeEngine,
  makeSave,
  storedSave,
  ToggleStore,
} from './helpers.ts';

let pack: LoadedTownPack;
beforeAll(async () => {
  pack = await loadPack('es');
});

const start = (store: ToggleStore) => makeEngine(pack, store, { metA1: true }).engine;
const seeded = () => new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(makeSave()) });
const travel = (buildingId: string, roomId: string | null = null) =>
  ({ type: 'travelTo', buildingId, roomId }) as const;
const sleep = { type: 'sleepAtHome' } as const;

describe('AppTownEngine save resilience', () => {
  it('a healthy save writes town_save and no unreadable copy', async () => {
    const store = seeded();
    const engine = start(store);
    expect(engine.saveFailed.get()).toBe(false);
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBeNull();
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
  });

  it('dropped writes set saveFailed, keep retrying, and clear when writes stick again', async () => {
    const store = seeded();
    const first = store.read(TOWN_SAVE_KEY);
    const engine = start(store);
    const changes: boolean[] = [];
    engine.saveFailed.subscribe((failed) => changes.push(failed));

    store.dropWrites = true;
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(changes).toEqual([true]);
    expect(store.read(TOWN_SAVE_KEY)).toBe(first);
    expect(engine.state.currentBuildingId).toBe('grocery_store');

    engine.dispatch(travel('family_house'));
    await engine.flushWrites();
    expect(changes).toEqual([true]);
    expect(store.read(TOWN_SAVE_KEY)).toBe(first);

    store.dropWrites = false;
    engine.dispatch(sleep);
    await engine.flushWrites();
    expect(changes).toEqual([true, false]);
    expect(storedSave(store).townDay).toBe(2);
    expect(storedSave(store).currentBuildingId).toBe('family_house');
  });

  it('throwing writes set saveFailed and clear on the next good write', async () => {
    const store = seeded();
    const engine = start(store);
    store.throwOnWrite = true;
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(true);

    store.throwOnWrite = false;
    engine.dispatch(travel('family_house'));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(storedSave(store).currentBuildingId).toBe('family_house');
  });

  it('keeps a broken save untouched before new saves are written', async () => {
    const broken = '  {not valid json  ';
    const store = new ToggleStore({ [TOWN_SAVE_KEY]: broken });
    const engine = start(store);
    await engine.flushWrites();
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(broken);
    expect(store.read(TOWN_SAVE_KEY)).toBe(broken);

    await engine.writeExternalSave(encodeSave(makeSave()));
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(broken);
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
    expect(storedSave(store).worldFlags['characterCreated']).toBe(true);
  });

  it.each([
    ['refused', () => Promise.reject(new Error('no room'))],
    // As a full browser storage does: the write resolves and nothing is kept.
    ['dropped', () => Promise.resolve()],
  ])('leaves a broken save alone while its copy is %s', async (_name, fail) => {
    const broken = '  {not valid json  ';
    const store = new ToggleStore({ [TOWN_SAVE_KEY]: broken });
    const write = store.write.bind(store);
    const blocked = vi
      .spyOn(store, 'write')
      .mockImplementation((key, value) =>
        key === TOWN_UNREADABLE_SAVE_KEY ? fail() : write(key, value),
      );
    const engine = start(store);

    await engine.writeExternalSave(encodeSave(makeSave())).catch(() => undefined);
    await engine.flushWrites();
    expect(store.read(TOWN_SAVE_KEY)).toBe(broken);
    expect(engine.saveFailed.get()).toBe(true);

    blocked.mockRestore();
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(broken);
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
    expect(engine.saveFailed.get()).toBe(false);
  });

  it('never replaces the first unreadable copy', async () => {
    const first = '  {first broken save  ';
    const store = new ToggleStore({ [TOWN_SAVE_KEY]: first });
    const engine = start(store);
    await engine.flushWrites();
    store.values.set(TOWN_SAVE_KEY, '  {second broken save  ');
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(first);
  });

  it.each([{}, { [TOWN_SAVE_KEY]: '' }])('keeps no copy of a missing or empty save', async (kept) => {
    const store = new ToggleStore(kept);
    const engine = start(store);
    await engine.flushWrites();
    await engine.writeExternalSave(encodeSave(makeSave()));
    await engine.flushWrites();
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBeNull();
    await engine.dispose();
  });

  it('a dropped outside write is retried by the next dispatch', async () => {
    const store = new ToggleStore();
    store.dropWrites = true;
    const engine = start(store);
    expect(engine.characterCreated).toBe(false);
    await engine.writeExternalSave(encodeSave(makeSave()));
    expect(engine.saveFailed.get()).toBe(true);
    expect(engine.characterCreated).toBe(true);
    expect(store.read(TOWN_SAVE_KEY)).toBeNull();

    store.dropWrites = false;
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
  });

  it('a throwing outside write rejects and marks saveFailed', async () => {
    const store = new ToggleStore();
    store.throwOnWrite = true;
    const engine = start(store);
    await expect(engine.writeExternalSave(encodeSave(makeSave()))).rejects.toThrow('simulated');
    expect(engine.saveFailed.get()).toBe(true);
    store.throwOnWrite = false;
    engine.dispatch(travel('grocery_store'));
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
  });

  it.each([
    ['a readable save', encodeSave(makeSave({ room: 'family_house_front' }))],
    ['an unreadable save', '  {corrupt town save :::  '],
  ])('a held store keeps outside flags and a later trip, over %s', async (_name, saved) => {
    const store = new ToggleStore({ [TOWN_SAVE_KEY]: saved });
    const release = store.hold();
    const engine = start(store);
    const outside = engine.writeExternalSave(
      encodeSave(makeSave({ room: 'family_house_front', flags: { enteredLiving: true } })),
    );
    engine.dispatch(travel('family_house', 'family_house_living'));
    release();
    await outside;
    await engine.flushWrites();
    expect(engine.saveFailed.get()).toBe(false);
    expect(storedSave(store).currentRoomId).toBe('family_house_living');
    expect(storedSave(store).worldFlags['enteredLiving']).toBe(true);
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(saved.startsWith('  {') ? saved : null);
  });

  it('writes nothing before the character is made', async () => {
    const store = new ToggleStore();
    const engine = start(store);
    engine.dispatch(travel('grocery_store'));
    engine.dispatch(sleep);
    await engine.flushWrites();
    expect(store.calls).toBe(0);
  });

  it('writes nothing once closed, and finishes what was queued', async () => {
    const store = seeded();
    const release = store.hold();
    const engine = start(store);
    engine.dispatch(travel('grocery_store'));
    const closed = engine.dispose();
    release();
    await closed;
    const writes = store.calls;
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
    await expect(engine.writeExternalSave(encodeSave(makeSave()))).rejects.toThrow('closed');
    expect(store.calls).toBe(writes);
  });

  it.each(['not a day', '2026-11-31'])(
    'keeps a save whose day is %s and starts the Town fresh',
    async (day) => {
      const raw = encodeSave({ ...makeSave({ money: 77 }), lastRealDayUtc: day });
      const store = new ToggleStore({ [TOWN_SAVE_KEY]: raw });
      const engine = start(store);
      await engine.flushWrites();
      expect(engine.characterCreated).toBe(false);
      expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBe(raw);
      expect(store.read(TOWN_SAVE_KEY)).toBe(raw);
    },
  );

  it('takes only the change from a value with a day that is none', async () => {
    const store = seeded();
    const engine = start(store);
    const value = encodeSave({
      ...makeSave({ flags: { enteredLiving: true } }),
      lastRealDayUtc: '2026-11-31',
    });
    await engine.writeExternalSave(value);
    await engine.flushWrites();
    expect(store.payloads).not.toContain(value);
    expect(storedSave(store).worldFlags['enteredLiving']).toBe(true);
    expect(storedSave(store).lastRealDayUtc).toBe('2026-11-20');
    expect(store.read(TOWN_UNREADABLE_SAVE_KEY)).toBeNull();
  });
});
