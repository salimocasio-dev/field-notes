import type { TownLayout, TownPack, TownRoomDoorway, TownRoomLayout } from '@coqui/contracts';
import { getDoorwayOverlaysForRoom, TOWN_DOORWAY_OVERLAYS } from './overlays.ts';
import {
  filterActiveTownLayout,
  filterActiveTownRooms,
  isRetiredTownBuilding,
  isRetiredTownRoom,
} from './retired.ts';
import type { ActiveTownTopology, TownDoorwayOverlaySet } from './types.ts';

function doorwaysEqual(a: TownRoomDoorway, b: TownRoomDoorway): boolean {
  return (
    a.id === b.id &&
    a.targetKind === b.targetKind &&
    a.targetRoomId === b.targetRoomId &&
    a.x === b.x &&
    a.y === b.y &&
    a.w === b.w &&
    a.h === b.h &&
    a.direction === b.direction &&
    a.labelKey === b.labelKey
  );
}

function resolveRoomOverlays(
  room: TownRoomLayout,
  overlays: TownDoorwayOverlaySet,
): readonly TownRoomDoorway[] {
  const matchingEntries = overlays.entries.filter((entry) => entry.roomId === room.id);
  for (const entry of matchingEntries) {
    if (entry.buildingId !== room.buildingId) {
      throw new Error(
        `Doorway overlay "${entry.doorway.id}" for room "${room.id}" expects building "${entry.buildingId}", got "${room.buildingId}".`,
      );
    }
  }
  if (Object.hasOwn(overlays.byRoomId, room.id)) {
    return getDoorwayOverlaysForRoom(room.id, overlays);
  }
  return matchingEntries.map((entry) => entry.doorway);
}

/**
 * Applies doorway overlays to a single room without mutating the input room.
 * Retired fort rooms are returned unchanged, and identical existing overlays
 * are skipped idempotently.
 */
export function applyDoorwayOverlaysToRoom(
  room: TownRoomLayout,
  overlays: TownDoorwayOverlaySet = TOWN_DOORWAY_OVERLAYS,
): TownRoomLayout {
  if (isRetiredTownRoom(room.id) || isRetiredTownBuilding(room.buildingId)) {
    return room;
  }

  const overlayDoorways = resolveRoomOverlays(room, overlays);
  if (overlayDoorways.length === 0) {
    return room;
  }

  const existingById = new Map<string, TownRoomDoorway>();
  for (const existing of room.doorways) {
    existingById.set(existing.id, existing);
  }

  const nextDoorways: TownRoomDoorway[] = [...room.doorways];
  for (const doorway of overlayDoorways) {
    const existing = existingById.get(doorway.id);
    if (existing !== undefined) {
      if (!doorwaysEqual(existing, doorway)) {
        throw new Error(
          `Conflicting doorway "${doorway.id}" in room "${room.id}" cannot be overwritten by overlay.`,
        );
      }
      continue;
    }
    existingById.set(doorway.id, doorway);
    nextDoorways.push(doorway);
  }

  if (nextDoorways.length === room.doorways.length) {
    return room;
  }

  return {
    ...room,
    doorways: nextDoorways,
  };
}

/**
 * Applies doorway overlays across a room record without mutating the input.
 */
export function applyTownDoorwayOverlays(
  rooms: Readonly<Record<string, TownRoomLayout>>,
  overlays: TownDoorwayOverlaySet = TOWN_DOORWAY_OVERLAYS,
): Readonly<Record<string, TownRoomLayout>> {
  return Object.fromEntries(
    Object.entries(rooms).map(([key, room]) => [key, applyDoorwayOverlaysToRoom(room, overlays)]),
  );
}

/**
 * Filters out retired coastal-fort entities and applies active doorway
 * overlays without mutating `layout` or `rooms`.
 */
export function prepareActiveTownTopology(
  layout: TownLayout,
  rooms: Readonly<Record<string, TownRoomLayout>>,
  overlays: TownDoorwayOverlaySet = TOWN_DOORWAY_OVERLAYS,
): ActiveTownTopology {
  const excludedBuildingIds = layout.buildings
    .filter((building) => isRetiredTownBuilding(building.id))
    .map((building) => building.id);

  const excludedRoomIds = Object.entries(rooms)
    .filter(
      ([key, room]) =>
        isRetiredTownRoom(key) || isRetiredTownRoom(room.id) || isRetiredTownBuilding(room.buildingId),
    )
    .map(([key]) => key);

  const activeLayout = filterActiveTownLayout(layout);
  const activeRooms = filterActiveTownRooms(rooms);
  const overlaidRooms = applyTownDoorwayOverlays(activeRooms, overlays);
  const overlaidRoomMap = new Map<string, TownRoomLayout>(Object.entries(overlaidRooms));

  let appliedOverlayCount = 0;
  for (const [roomId, activeRoom] of Object.entries(activeRooms)) {
    const overlaidRoom = overlaidRoomMap.get(roomId);
    if (overlaidRoom !== undefined) {
      appliedOverlayCount += overlaidRoom.doorways.length - activeRoom.doorways.length;
    }
  }

  return {
    layout: activeLayout,
    rooms: overlaidRooms,
    excludedBuildingIds,
    excludedRoomIds,
    appliedOverlayCount,
  };
}

/**
 * Returns a shallow copy of `pack` with retired fort entities removed and
 * doorway overlays applied to active rooms.
 */
export function prepareActiveTownPack<T extends Pick<TownPack, 'layout' | 'rooms'>>(
  pack: T,
  overlays: TownDoorwayOverlaySet = TOWN_DOORWAY_OVERLAYS,
): T {
  const active = prepareActiveTownTopology(pack.layout, pack.rooms, overlays);
  return {
    ...pack,
    layout: active.layout,
    rooms: active.rooms,
  };
}
