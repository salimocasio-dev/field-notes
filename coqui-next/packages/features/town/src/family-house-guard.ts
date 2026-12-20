import type { LoadedFamilyHouseQuests } from '@coqui/content';
import type { TownEngine } from '@coqui/contracts';
import { supportsNativeFamilyHouse } from './engine-bridge.ts';
import { FAMILY_HOUSE_FLAG, isRecord, migrateHouseFlag } from './family-house-restore.ts';
import { hasMovedOut, LIFE_STAGE_KID, lifeStageOf } from './save-store.ts';

export const FAMILY_HOUSE_BUILDING_ID = 'family_house';

/** True while a kid's Family House story is played by the unified runner and not finished. */
export function unifiedFamilyHouseInProgress(
  engine: TownEngine,
  quests: LoadedFamilyHouseQuests | undefined,
): boolean {
  if (quests === undefined) return false;
  // The engine plays the house itself and guards itself.
  if (supportsNativeFamilyHouse(engine) && engine.familyHouse !== null) return false;
  const saved = engine.exportSave();
  if (!(lifeStageOf(saved, engine.state.learnerLevel) === LIFE_STAGE_KID && !hasMovedOut(saved))) return false;
  const flag: unknown = saved.worldFlags[FAMILY_HOUSE_FLAG];
  // A story that has not started only holds a learner who is in the house (it starts at Quest 0).
  if (!isRecord(flag) || Object.keys(flag).length === 0) {
    return engine.state.currentBuildingId === FAMILY_HOUSE_BUILDING_ID;
  }
  return !migrateHouseFlag(flag, quests).finished;
}
