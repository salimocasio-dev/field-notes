import {
  parseTownSave,
  type TownLayout,
  type TownRoomLayout,
  type TownSave,
} from '@coqui/contracts';

export const RETIRED_TOWN_BUILDING_IDS = ['town_fort'] as const;
export const RETIRED_TOWN_NODE_IDS = ['node_town_fort'] as const;
export const RETIRED_TOWN_STREET_IDS = ['street_coastal_fort', 'street_fort_shop_link'] as const;
export const RETIRED_TOWN_ROOM_IDS = ['fort_approach', 'fort_wall'] as const;

const RETIRED_BUILDINGS = new Set<string>(RETIRED_TOWN_BUILDING_IDS);
const RETIRED_NODES = new Set<string>(RETIRED_TOWN_NODE_IDS);
const RETIRED_STREETS = new Set<string>(RETIRED_TOWN_STREET_IDS);
const RETIRED_ROOMS = new Set<string>(RETIRED_TOWN_ROOM_IDS);

const DEFAULT_FALLBACK_SCENE = {
  sceneId: 'family_house_front',
  buildingId: 'family_house',
} as const;

const BUILDING_ENTRY_SCENES: Readonly<Record<string, string>> = {
  home: 'home_living',
  grocery_store: 'colmado_interior',
  town_square: 'plaza_square',
  diner: 'diner_interior',
  clothing_shop: 'clothing_shop_interior',
  bus_stop: 'bus_stop_platform',
  garage: 'garage_bay',
  bank: 'bank_lobby',
  clinic: 'clinic_reception',
  pharmacy: 'pharmacy_counter',
  workplace: 'workplace_office',
  family_house: 'family_house_front',
  town_park: 'park_path',
  town_beach: 'beach_shore',
};

export function isRetiredTownBuilding(buildingId: string): boolean {
  return RETIRED_BUILDINGS.has(buildingId);
}

export function isRetiredTownNode(nodeId: string): boolean {
  return RETIRED_NODES.has(nodeId);
}

export function isRetiredTownStreet(streetId: string): boolean {
  return RETIRED_STREETS.has(streetId);
}

export function isRetiredTownRoom(roomId: string): boolean {
  return RETIRED_ROOMS.has(roomId);
}

/**
 * Removes the retired coastal fort (`town_fort`, `node_town_fort`, and any
 * streets touching retired nodes) without mutating the input layout.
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

/** Filters out retired fort rooms while keeping the input array untouched. */
export function filterActiveTownRooms(
  rooms: readonly TownRoomLayout[],
): readonly TownRoomLayout[] {
  return rooms.filter(
    (room) => !isRetiredTownRoom(room.id) && !isRetiredTownBuilding(room.buildingId),
  );
}

/**
 * Decodes legacy `TownSave` JSON using `@coqui/contracts`, preserving any
 * retired `town_fort` / `fort_approach` / `fort_wall` fields cleanly.
 */
export function decodeLegacyTownSave(json: unknown): TownSave {
  return parseTownSave(json);
}

/**
 * Resolves the active 3D scene and building for a decoded save, redirecting
 * retired fort buildings or rooms to an active fallback scene.
 */
export function resolveSceneIdForSave(
  save: TownSave,
  activeRoomIds?: ReadonlySet<string>,
  fallback: { readonly sceneId: string; readonly buildingId: string } = DEFAULT_FALLBACK_SCENE,
): {
  readonly sceneId: string;
  readonly buildingId: string;
  readonly redirectedFromRetired: boolean;
} {
  const roomId = save.currentRoomId;
  if (
    isRetiredTownBuilding(save.currentBuildingId) ||
    (roomId !== null && isRetiredTownRoom(roomId))
  ) {
    return {
      sceneId: fallback.sceneId,
      buildingId: fallback.buildingId,
      redirectedFromRetired: true,
    };
  }

  if (roomId !== null) {
    if (activeRoomIds !== undefined && !activeRoomIds.has(roomId)) {
      return {
        sceneId: fallback.sceneId,
        buildingId: fallback.buildingId,
        redirectedFromRetired: true,
      };
    }
    return {
      sceneId: roomId,
      buildingId: save.currentBuildingId,
      redirectedFromRetired: false,
    };
  }

  const entryScene = BUILDING_ENTRY_SCENES[save.currentBuildingId];
  if (entryScene !== undefined && (activeRoomIds === undefined || activeRoomIds.has(entryScene))) {
    return {
      sceneId: entryScene,
      buildingId: save.currentBuildingId,
      redirectedFromRetired: false,
    };
  }

  return {
    sceneId: fallback.sceneId,
    buildingId: fallback.buildingId,
    redirectedFromRetired: false,
  };
}
