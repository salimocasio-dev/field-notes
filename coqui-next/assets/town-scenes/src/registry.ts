import type { TownRoomLayout } from '@coqui/contracts';
import { filterActiveTownRooms, isRetiredTownBuilding, isRetiredTownRoom } from './retired.ts';
import { AUTHORED_SPANISH_ROOM_LAYOUTS } from './rooms/authored-rooms-data.ts';
import { buildFamilyHouseRoomScene } from './rooms/family-house.ts';
import { convertGenericTownRoom } from './rooms/generic-converter.ts';
import { GENERIC_SPANISH_ROOM_LAYOUTS } from './rooms/generic-rooms-data.ts';
import { buildHomeRoomScene } from './rooms/home.ts';
import { buildTownAuthoredRoomScene } from './rooms/town-authored.ts';
import type { TownSceneDescriptor } from './types.ts';

/**
 * Converts a canonical `TownRoomLayout` into a 3D `TownSceneDescriptor`.
 * Throws if passed a retired fort room (`fort_approach`, `fort_wall`, or `town_fort`).
 */
export function convertTownRoom(layout: TownRoomLayout): TownSceneDescriptor {
  if (isRetiredTownRoom(layout.id) || isRetiredTownBuilding(layout.buildingId)) {
    throw new Error(`Retired fort room "${layout.id}" cannot be converted into an active scene.`);
  }

  const familyHouse = buildFamilyHouseRoomScene(layout.id, layout);
  if (familyHouse !== null) return familyHouse;

  const home = buildHomeRoomScene(layout.id, layout);
  if (home !== null) return home;

  const authored = buildTownAuthoredRoomScene(layout.id, layout);
  if (authored !== null) return authored;

  return convertGenericTownRoom(layout);
}

/**
 * Filters out retired fort rooms and dynamically converts all active rooms into
 * a read-only registry keyed by room ID.
 */
export function buildActiveTownScenes(
  rooms: readonly TownRoomLayout[],
): Readonly<Record<string, TownSceneDescriptor>> {
  const active = filterActiveTownRooms(rooms);
  const out: Record<string, TownSceneDescriptor> = {};
  for (const room of active) {
    out[room.id] = convertTownRoom(room);
  }
  return out;
}

const CANONICAL_ACTIVE_LAYOUTS: readonly TownRoomLayout[] = [
  ...AUTHORED_SPANISH_ROOM_LAYOUTS,
  ...GENERIC_SPANISH_ROOM_LAYOUTS,
];

export const TOWN_SCENES: Readonly<Record<string, TownSceneDescriptor>> =
  buildActiveTownScenes(CANONICAL_ACTIVE_LAYOUTS);

export const ACTIVE_TOWN_SCENE_IDS: readonly string[] = Object.keys(TOWN_SCENES);

export function getTownScene(roomId: string): TownSceneDescriptor | null {
  return Object.hasOwn(TOWN_SCENES, roomId) ? (TOWN_SCENES[roomId] ?? null) : null;
}

function buildSceneModelInventory(
  scenes: Readonly<Record<string, TownSceneDescriptor>>,
): Readonly<Record<string, Readonly<Record<string, number>>>> {
  const inventory: Record<string, Readonly<Record<string, number>>> = {};
  for (const [roomId, scene] of Object.entries(scenes)) {
    const counts: Record<string, number> = {};
    const inc = (modelId: string): void => {
      counts[modelId] = (counts[modelId] ?? 0) + 1;
    };
    for (const prop of scene.props) {
      if (prop.modelId !== null) inc(prop.modelId);
    }
    for (const npc of scene.npcs) {
      inc(npc.bodyModelId);
      if (npc.hairModelId !== null) inc(npc.hairModelId);
    }
    const sorted: Record<string, number> = {};
    for (const key of Object.keys(counts).sort()) {
      const count = counts[key];
      if (count !== undefined) sorted[key] = count;
    }
    inventory[roomId] = sorted;
  }
  return inventory;
}

export const SCENE_MODEL_INVENTORY: Readonly<Record<string, Readonly<Record<string, number>>>> =
  buildSceneModelInventory(TOWN_SCENES);
