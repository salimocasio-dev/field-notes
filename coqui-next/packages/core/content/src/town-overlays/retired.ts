import type { TownLayout, TownRoomLayout } from '@coqui/contracts';

export const RETIRED_TOWN_BUILDING_IDS = ['town_fort'] as const;
export const RETIRED_TOWN_NODE_IDS = ['node_town_fort'] as const;
export const RETIRED_TOWN_STREET_IDS = ['street_coastal_fort', 'street_fort_shop_link'] as const;
export const RETIRED_TOWN_ROOM_IDS = ['fort_approach', 'fort_wall'] as const;

const RETIRED_BUILDINGS = new Set<string>(RETIRED_TOWN_BUILDING_IDS);
const RETIRED_NODES = new Set<string>(RETIRED_TOWN_NODE_IDS);
const RETIRED_STREETS = new Set<string>(RETIRED_TOWN_STREET_IDS);
const RETIRED_ROOMS = new Set<string>(RETIRED_TOWN_ROOM_IDS);

export function isRetiredTownBuilding(id: string): boolean {
  return RETIRED_BUILDINGS.has(id);
}

export function isRetiredTownNode(id: string): boolean {
  return RETIRED_NODES.has(id);
}

export function isRetiredTownStreet(id: string): boolean {
  return RETIRED_STREETS.has(id);
}

export function isRetiredTownRoom(id: string): boolean {
  return RETIRED_ROOMS.has(id);
}

/**
 * Excludes retired coastal-fort buildings, nodes, and streets without mutating
 * the input `TownLayout`.
 */
export function filterActiveTownLayout(layout: TownLayout): TownLayout {
  const removedNodes = new Set<string>(RETIRED_NODES);
  for (const building of layout.buildings) {
    if (isRetiredTownBuilding(building.id)) {
      removedNodes.add(building.nodeId);
    }
  }
  return {
    nodes: layout.nodes.filter((node) => !removedNodes.has(node.id)),
    buildings: layout.buildings.filter((building) => !isRetiredTownBuilding(building.id)),
    streets: layout.streets.filter(
      (street) =>
        !isRetiredTownStreet(street.id) &&
        !removedNodes.has(street.fromNodeId) &&
        !removedNodes.has(street.toNodeId),
    ),
  };
}

/**
 * Excludes retired coastal-fort rooms without mutating the input room record.
 */
export function filterActiveTownRooms(
  rooms: Readonly<Record<string, TownRoomLayout>>,
): Readonly<Record<string, TownRoomLayout>> {
  const entries: [string, TownRoomLayout][] = [];
  for (const [key, room] of Object.entries(rooms)) {
    if (
      !isRetiredTownRoom(key) &&
      !isRetiredTownRoom(room.id) &&
      !isRetiredTownBuilding(room.buildingId)
    ) {
      entries.push([key, room]);
    }
  }
  return Object.fromEntries(entries);
}
