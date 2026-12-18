import type { LoadedFamilyHouseQuests, LoadedTownPack } from '@coqui/content';
import { loadFamilyHouseQuests } from '@coqui/content';

import type { Host } from './host.ts';

const loads = new WeakMap<Host['readText'], Promise<LoadedFamilyHouseQuests>>();

/**
 * Loads the Family House quests once per reader. The quests are the same files for the whole page
 * session, so a restart (a restore, another tab, a switch back to Spanish) reuses the first load
 * instead of compiling the Ink again. A failed load is not kept: the next start tries again.
 */
export function loadFamilyHouseQuestsOnce(
  readText: Host['readText'],
  pack: LoadedTownPack,
): Promise<LoadedFamilyHouseQuests> {
  const held = loads.get(readText);
  if (held !== undefined) return held;
  const load = loadFamilyHouseQuests(readText, pack);
  loads.set(readText, load);
  load.catch(() => {
    if (loads.get(readText) === load) loads.delete(readText);
  });
  return load;
}
