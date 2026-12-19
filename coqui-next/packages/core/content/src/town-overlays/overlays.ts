import { makeTownRoomDoorway, type TownRoomDoorway } from '@coqui/contracts';
import {
  TOWN_OVERLAY_SCHEMA_VERSION,
  type TownDoorwayOverlayEntry,
  type TownDoorwayOverlayPair,
  type TownDoorwayOverlaySet,
} from './types.ts';

export const BEACH_RECIPROCAL_DOORWAY_PAIR: TownDoorwayOverlayPair = {
  id: 'beach_shore_beach_shade',
  buildingId: 'town_beach',
  from: {
    roomId: 'beach_shore',
    buildingId: 'town_beach',
    doorway: makeTownRoomDoorway({
      id: 'door_to_beach_shade',
      targetKind: 'room',
      targetRoomId: 'beach_shade',
      x: 184,
      y: 296,
      w: 32,
      h: 52,
      direction: 'east',
      labelKey: 'sign_beach_shade',
    }),
  },
  to: {
    roomId: 'beach_shade',
    buildingId: 'town_beach',
    doorway: makeTownRoomDoorway({
      id: 'door_to_beach_shore',
      targetKind: 'room',
      targetRoomId: 'beach_shore',
      x: 0,
      y: 296,
      w: 32,
      h: 52,
      direction: 'west',
      labelKey: 'sign_town_beach',
    }),
  },
};

export const PARK_RECIPROCAL_DOORWAY_PAIR: TownDoorwayOverlayPair = {
  id: 'park_path_park_grounds',
  buildingId: 'town_park',
  from: {
    roomId: 'park_path',
    buildingId: 'town_park',
    doorway: makeTownRoomDoorway({
      id: 'door_to_park_grounds',
      targetKind: 'room',
      targetRoomId: 'park_grounds',
      x: 184,
      y: 260,
      w: 32,
      h: 52,
      direction: 'east',
      labelKey: 'sign_park_grounds',
    }),
  },
  to: {
    roomId: 'park_grounds',
    buildingId: 'town_park',
    doorway: makeTownRoomDoorway({
      id: 'door_to_park_path',
      targetKind: 'room',
      targetRoomId: 'park_path',
      x: 0,
      y: 260,
      w: 32,
      h: 52,
      direction: 'west',
      labelKey: 'sign_town_park',
    }),
  },
};

export const TOWN_DOORWAY_OVERLAY_PAIRS: readonly TownDoorwayOverlayPair[] = [
  BEACH_RECIPROCAL_DOORWAY_PAIR,
  PARK_RECIPROCAL_DOORWAY_PAIR,
];

export const TOWN_DOORWAY_OVERLAY_ENTRIES: readonly TownDoorwayOverlayEntry[] =
  TOWN_DOORWAY_OVERLAY_PAIRS.flatMap((pair) => [pair.from, pair.to]);

function groupOverlaysByRoom(
  entries: readonly TownDoorwayOverlayEntry[],
): Readonly<Record<string, readonly TownRoomDoorway[]>> {
  const grouped = new Map<string, TownRoomDoorway[]>();
  for (const entry of entries) {
    const existing = grouped.get(entry.roomId);
    if (existing !== undefined) {
      existing.push(entry.doorway);
    } else {
      grouped.set(entry.roomId, [entry.doorway]);
    }
  }
  return Object.fromEntries(grouped);
}

export const TOWN_DOORWAY_OVERLAYS_BY_ROOM: Readonly<Record<string, readonly TownRoomDoorway[]>> =
  groupOverlaysByRoom(TOWN_DOORWAY_OVERLAY_ENTRIES);

export const TOWN_DOORWAY_OVERLAYS: TownDoorwayOverlaySet = {
  schemaVersion: TOWN_OVERLAY_SCHEMA_VERSION,
  pairs: TOWN_DOORWAY_OVERLAY_PAIRS,
  entries: TOWN_DOORWAY_OVERLAY_ENTRIES,
  byRoomId: TOWN_DOORWAY_OVERLAYS_BY_ROOM,
};

/** Returns overlay doorways registered for `roomId`, or an empty array. */
export function getDoorwayOverlaysForRoom(
  roomId: string,
  overlays: TownDoorwayOverlaySet = TOWN_DOORWAY_OVERLAYS,
): readonly TownRoomDoorway[] {
  if (!Object.hasOwn(overlays.byRoomId, roomId)) {
    return [];
  }
  return overlays.byRoomId[roomId] ?? [];
}
