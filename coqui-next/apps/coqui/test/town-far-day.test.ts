// @vitest-environment node
// A saved Town day centuries back: the world engine walks every day since it, so the app hands it
// one no further back than 400 days. A word that is due stays due, so the Town ends the same.
import type { LoadedTownPack } from '@coqui/content';
import {
  Mulberry32,
  SPANISH,
  townItemProgressKey,
  townSaveToJson,
  type TownSave,
} from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { TownCalendar, TownWorldEngine } from '@coqui/world';
import { beforeAll, describe, expect, it } from 'vitest';

import { jsonEqual } from '../src/start/json-equal.ts';
import { AppTownEngine, resolveHomeBuildingId, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { encodeSave, loadPack, makeSave, SEED_NOW, ToggleStore } from './helpers.ts';

let pack: LoadedTownPack;
beforeAll(async () => {
  pack = await loadPack('es');
});

/** Progress as of `then`, read as of today; the words met are due by then. */
function progressOf(met: boolean) {
  const kv = new FakeKeyValueStore();
  if (met) {
    const earlier = new ProgressStores(kv, new FakeClock(Date.UTC(2016, 0, 1))).forLanguage(SPANISH);
    for (const item of Object.values(pack.items)) {
      if (item.level === 'a1') earlier.markMet(townItemProgressKey(item));
    }
    earlier.dispose();
  }
  return new ProgressStores(kv, new FakeClock(SEED_NOW)).forLanguage(SPANISH);
}

const saveOf = (day: string, money = 33): TownSave => ({
  ...makeSave({ money }),
  lastRealDayUtc: day,
});

function appEngine(save: TownSave, met: boolean): AppTownEngine {
  return new AppTownEngine({
    pack,
    progress: progressOf(met),
    clock: new FakeClock(SEED_NOW),
    rng: new Mulberry32(1),
    townStore: new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(save) }),
  });
}

function worldSave(save: TownSave, met: boolean): TownSave {
  const progress = progressOf(met);
  const world = new TownWorldEngine({
    pack,
    progress,
    clock: new FakeClock(SEED_NOW),
    rng: new Mulberry32(1),
    homeBuildingId: resolveHomeBuildingId(pack, progress, save),
    initialSave: save,
  });
  const out = world.exportSave();
  world.dispose();
  return out;
}

// The flags of one are in another order, which a file does not care about.
const same = (a: TownSave, b: TownSave): boolean => jsonEqual(townSaveToJson(a), townSaveToJson(b));

describe('a Town day far back', { timeout: 30000 }, () => {
  it.each([
    ['no words met', false],
    ['words met that are due', true],
  ])('ends as the world engine does for 2016-11-20 with %s', { timeout: 120_000 }, (_n, met) => {
    const save = saveOf('2016-11-20');
    const engine = appEngine(save, met);
    // Due words are what a long absence is made of.
    const other = appEngine(save, !met);
    expect(same(engine.exportSave(), other.exportSave()), 'met and not met end differently').toBe(false);
    void other.dispose();
    expect(same(engine.exportSave(), worldSave(save, met))).toBe(true);
    expect(engine.exportSave().lastRealDayUtc).toBe('2026-11-20');
    void engine.dispose();
  });

  it.each(['1000-01-01', '0000-01-01'])('starts quickly on %s and keeps the Town', async (day) => {
    const began = Date.now();
    const engine = appEngine(saveOf(day, 77), true);
    expect(Date.now() - began).toBeLessThan(5000);
    expect(engine.exportSave().money).toBe(77);
    // As the world engine ends a day 400 days back, with its room.
    const reach = TownCalendar.addDays('2026-11-20', -400);
    expect(same(engine.exportSave(), worldSave(saveOf(reach, 77), true))).toBe(true);
    await engine.dispose();
  });
});
