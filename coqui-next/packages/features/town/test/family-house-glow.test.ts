import { describe, expect, it } from 'vitest';
import {
  familyHouseHighlightStageIds,
  familyHouseStageIdsForProp,
} from '../src/family-house-targets.ts';

const FRONT = 'family_house_front';

describe('Family House glow ids', () => {
  it('maps a house prop to the touch areas, bound anchors and its own id', () => {
    const water = familyHouseStageIdsForProp(FRONT, 'porch_table_water');
    expect(water).toEqual(expect.arrayContaining(['porch_table_water', 'ta_fh_front_water', 'front_water']));
    const pot = familyHouseStageIdsForProp(FRONT, 'plant_small_pot_1');
    expect(pot).toEqual(expect.arrayContaining(['plant_small_pot_1', 'decor_street_planter_l']));
    expect(pot).not.toContain('decor_street_planter_r');
    expect(familyHouseStageIdsForProp(FRONT, 'porch_shutters')).toEqual(
      expect.arrayContaining(['porch_shutters', 'ta_fh_front_window']),
    );
  });

  it('lights the asked-for prop and its distractor in the task phase', () => {
    const ids = familyHouseHighlightStageIds(FRONT, 'q3PickWater1', 'task', null);
    expect(ids.has('ta_fh_front_water')).toBe(true);
    expect(ids.has('ta_fh_front_juice')).toBe(true);
    expect(ids.has('ta_fh_front_window')).toBe(false);
  });

  it('lights bound porch anchors when the step needs the held item', () => {
    const holding = familyHouseHighlightStageIds(FRONT, 'q5WaterBig', 'task', 'item_water');
    expect(holding.has('decor_porch_plant')).toBe(true);
    expect(holding.has('plant_big_planter')).toBe(true);
    expect(familyHouseHighlightStageIds(FRONT, 'q5WaterBig', 'task', null).size).toBe(0);
  });

  it('lights nothing outside the task phase', () => {
    for (const phase of ['intro', 'turn', 'resolve', 'settle', 'sleep']) {
      expect(familyHouseHighlightStageIds(FRONT, 'q3PickWater1', phase, null).size).toBe(0);
    }
  });

  it('skips actors, doors and held-item uses', () => {
    expect(familyHouseHighlightStageIds(FRONT, 'q3GiveAbuela1', 'task', 'item_water').size).toBe(0);
    expect(familyHouseHighlightStageIds(FRONT, 'q6DrinkWater', 'task', 'item_water').size).toBe(0);
    const door = familyHouseHighlightStageIds(FRONT, 'q8OpenDoorPapi', 'task', null);
    expect(door.has('door_to_living')).toBe(false);
    // The wrong prop (shutters) still glows so the task is not given away.
    expect(door.has('porch_shutters')).toBe(true);
  });
});
