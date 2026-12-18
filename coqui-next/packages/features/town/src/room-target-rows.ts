import type { TownPack, TownRoomLayout } from '@coqui/contracts';
import type { FamilyHouseRoomTarget } from './porch-bindings.ts';
import { resolveItemLabel } from './labels.ts';
import { TOWN_WORDING } from './wording.ts';

/** One thing of the room in the list of what can be tapped. */
export interface RoomTargetRow {
  readonly id: string;
  readonly itemId: string | null;
  /** Where it comes from: the room's own touch areas, or what the story adds. */
  readonly source: 'area' | 'extra';
  /** What the row is called. No two rows of one list share a name. */
  readonly label: string;
}

/**
 * Things the story teaches by a describing word alone ("grande", "pequeña"): the word names what
 * the thing IS LIKE, so on its own in a list it says nothing about what would be tapped. The row
 * names the thing too, as the pack writes it.
 */
const NOUN_ITEM_OF_TARGET: Readonly<Record<string, string>> = {
  plant_big_planter: 'item_plant',
  plant_small_pot_1: 'item_plant',
  plant_small_pot_2: 'item_plant',
  patio_ball_small: 'item_ball',
};

function baseLabel(pack: TownPack, id: string, itemId: string | null): string {
  const own = itemId !== null ? resolveItemLabel(pack, itemId) : TOWN_WORDING.itemFallbackLabel(id);
  const nounItemId = NOUN_ITEM_OF_TARGET[id];
  if (nounItemId === undefined || itemId === null) return own;
  const noun = pack.items[nounItemId]?.lemma.trim() ?? '';
  // Spanish puts the describing word after the thing ("planta grande"). Another language keeps
  // the pack's own word until its order is written here.
  if (noun === '' || !pack.language.code.toLowerCase().startsWith('es')) return own;
  return `${noun} ${own}`;
}

/**
 * The things of a room as rows, in the order the list shows them. Two things with the same name
 * (two chairs, two small plants) are told apart by a number from the second on, so the first keeps
 * the plain name and no row repeats another.
 */
export function resolveRoomTargetRows(
  pack: TownPack,
  roomLayout: TownRoomLayout | undefined,
  extraRoomTargets: readonly FamilyHouseRoomTarget[],
): readonly RoomTargetRow[] {
  const candidates: Omit<RoomTargetRow, 'label'>[] = [
    ...(roomLayout?.touchAreas ?? []).map((area) => ({
      id: area.id,
      itemId: area.itemId,
      source: 'area' as const,
    })),
    ...extraRoomTargets.map((target) => ({
      id: target.id,
      itemId: target.itemId,
      source: 'extra' as const,
    })),
  ];
  const seen = new Map<string, number>();
  return candidates.map((candidate) => {
    const base = baseLabel(pack, candidate.id, candidate.itemId);
    const count = (seen.get(base) ?? 0) + 1;
    seen.set(base, count);
    return { ...candidate, label: count === 1 ? base : `${base} ${String(count)}` };
  });
}
