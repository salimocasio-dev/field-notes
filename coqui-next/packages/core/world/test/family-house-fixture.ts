import { prepareActiveTownPack } from '@coqui/town-overlays';
import { FAMILY_HOUSE_ROOMS as rooms, type FamilyHouseContext, type FamilyHouseOptions } from '../src/index';
import { loadSpanish, repoFileSize } from './support';

// Dynamic V4.1 targets are owned by the room script/renderer. Static targets
// and every doorway are read from the Town pack instead.
const scriptedPropIds: FamilyHouseOptions['scriptedPropIds'] = {
  [rooms.front]: new Set([
    'porch_shutters', 'porch_table_water', 'porch_table_juice', 'porch_side_table',
    'plant_big_planter', 'plant_small_pot_1', 'plant_small_pot_2', 'plant_window_box',
    'porch_chair_empty_glass', 'porch_chair_kid', 'porch_chair_mama',
    'porch_chair_1', 'porch_chair_2', 'porch_umbrella',
  ]),
  [rooms.living]: new Set(['living_empty_glass', 'living_table', 'living_chair', 'living_sofa']),
  [rooms.kitchen]: new Set(['kitchen_guineo']),
  [rooms.patio]: new Set(['patio_flowers', 'patio_ball_big', 'patio_ball_small']),
  [rooms.bathroom]: new Set(['bathroom_sink']),
  [rooms.bedroom]: new Set(['bedroom_bed']),
};

export async function loadFamilyHouseFixture() {
  const pack = prepareActiveTownPack(await loadSpanish());
  if (pack.houseTurns === null) throw new Error('Spanish house turns unavailable');
  const questRules = pack.dialogueRules.filter((rule) => rule.criteria['quest'] === 'house_v4');
  const candidates = [...new Set(questRules.flatMap(({ clipId }) =>
    clipId !== null && pack.recordedClipIds.has(clipId) ? [clipId] : [],
  ))];
  const checked = await Promise.all(candidates.map(async (id) => {
    const manifest = pack.audioManifest[id];
    return manifest !== undefined && manifest.assetPath.endsWith('.mp3') && await repoFileSize(manifest.assetPath) > 0 ? id : null;
  }));
  const options: FamilyHouseOptions = {
    availableRecordings: new Set(checked.filter((clip) => clip !== null)), houseTurns: pack.houseTurns, scriptedPropIds,
  };
  const context: FamilyHouseContext = {
    ...options, pack, gender: 'boy', speechEnabled: false, canSpeak: () => false, mouthAttempts: () => 0,
  };
  return { pack, options, context, questRules };
}
