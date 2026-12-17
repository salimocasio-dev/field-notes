import { recordedClipIds, supportsHouseTurns, type TownPack } from '@coqui/contracts';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseOptions } from '@coqui/world';

/**
 * The props the Family House's rooms script themselves, by room: the rest of its targets are read
 * from the pack. The same ids the Town screen's own runner names.
 */
const SCRIPTED_PROP_IDS: NonNullable<FamilyHouseOptions['scriptedPropIds']> = {
  [FAMILY_HOUSE_ROOMS.front]: new Set([
    'porch_shutters',
    'porch_table_water',
    'porch_table_juice',
    'porch_side_table',
    'plant_big_planter',
    'plant_small_pot_1',
    'plant_small_pot_2',
    'plant_window_box',
    'porch_chair_empty_glass',
    'porch_chair_kid',
    'porch_chair_mama',
    'porch_chair_1',
    'porch_chair_2',
    'porch_umbrella',
  ]),
  [FAMILY_HOUSE_ROOMS.living]: new Set(['living_empty_glass', 'living_table', 'living_chair', 'living_sofa']),
  [FAMILY_HOUSE_ROOMS.kitchen]: new Set(['kitchen_guineo']),
  [FAMILY_HOUSE_ROOMS.patio]: new Set(['patio_flowers', 'patio_ball_big', 'patio_ball_small']),
  [FAMILY_HOUSE_ROOMS.bathroom]: new Set(['bathroom_sink']),
  [FAMILY_HOUSE_ROOMS.bedroom]: new Set(['bedroom_bed']),
};

/** What the world engine needs to run the Family House, or null for a pack that has none. */
export function familyHouseOptionsOf(
  pack: TownPack,
  gender: 'boy' | 'girl',
): FamilyHouseOptions | null {
  if (!supportsHouseTurns(pack) || pack.houseTurns === null) return null;
  return {
    houseTurns: pack.houseTurns,
    availableRecordings: recordedClipIds(pack) ?? new Set<string>(),
    scriptedPropIds: SCRIPTED_PROP_IDS,
    gender,
  };
}
