import type { TownDoorwayDirection, TownRoomDoorway, TownRoomLayout, TownTouchArea } from '@coqui/contracts';
import {
  box3,
  box3FromCenter,
  canonicalFloorSpace,
  layoutPointToWorld,
  makeOverlayBinding,
  makeSignAnchor,
  makeSpotsRecord,
  vec3,
  worldPointToLayout,
} from '../helpers.ts';
import { MOBILE_SCENE_GUARDRAILS, resolveItemModelId } from '../model-catalog.ts';
import { AVATAR_RADIUS, findPath, pointBlocked, snapPointToWalkable } from '../pathfinding.ts';
import { isRetiredTownBuilding, isRetiredTownRoom } from '../retired.ts';
import type {
  SceneAtmospherePreset,
  SceneDoorway,
  SceneObstacle,
  SceneOutdoorKind,
  ScenePropPlacement,
  SceneShell,
  SceneShellKind,
  SceneSpot,
  TownSceneDescriptor,
  Vec3,
  WalkBounds,
} from '../types.ts';

const HALF_W = 3.15;
const HALF_D = 2.75;
const WALL_H = 2.65;
const DOOR_GAP_HALF = 0.68;

type PlacementKind = 'floor' | 'surface';

interface ModelPlacementSpec {
  readonly placement: PlacementKind;
  readonly targetHeight?: number;
  readonly targetMaxDim?: number;
  /** Measured bounding-box footprint `[width, height, depth]` in meters at `rotationY = 0`. */
  readonly footprint: readonly [number, number, number];
}

const DEFAULT_SURFACE_PLACEMENT_SPEC: ModelPlacementSpec = {
  placement: 'surface',
  targetMaxDim: 0.3,
  footprint: [0.28, 0.28, 0.28],
};

const PAPERWORK_ITEMS: ReadonlySet<string> = new Set([
  'item_appointment',
  'item_prescription',
  'item_driver_license',
  'item_form',
  'item_contract',
]);

// Keep paperwork at its existing display scale when using the folders GLB.
const PAPERWORK_PLACEMENT_SPEC: ModelPlacementSpec = {
  placement: 'surface',
  targetMaxDim: 0.28,
  footprint: [0.28, 0.175, 0.245],
};

const MODEL_PLACEMENT_SPECS: Readonly<Record<string, ModelPlacementSpec>> = {
  // Floor-standing models (placed at y = 0 with floor obstacle + realistic scale)
  veh_bus: { placement: 'floor', targetMaxDim: 1.9, footprint: [1.9, 1.59, 1.28] },
  veh_car_sedan: { placement: 'floor', targetMaxDim: 1.72, footprint: [1.72, 1.09, 0.97] },
  veh_food_cart: { placement: 'floor', targetMaxDim: 1.25, footprint: [1.03, 1.25, 0.87] },
  veh_bicycle: { placement: 'floor', targetMaxDim: 1.28, footprint: [1.28, 0.86, 0.46] },
  prop_bistro_chair: { placement: 'floor', targetHeight: 0.85, footprint: [0.52, 0.85, 0.52] },
  prop_office_chair: { placement: 'floor', targetHeight: 0.92, footprint: [0.6, 0.92, 0.6] },
  prop_clothes_rack: { placement: 'floor', targetMaxDim: 1.38, footprint: [1.38, 1.31, 0.96] },
  prop_menu_board: { placement: 'floor', targetHeight: 1.08, footprint: [0.78, 1.08, 0.74] },
  prop_suitcase: { placement: 'floor', targetHeight: 0.68, footprint: [0.42, 0.68, 0.3] },
  prop_moving_box: { placement: 'floor', targetHeight: 0.56, footprint: [0.56, 0.56, 0.52] },
  prop_sofa: { placement: 'floor', targetMaxDim: 1.8, footprint: [1.8, 0.92, 0.88] },
  prop_bed: { placement: 'floor', targetMaxDim: 1.8, footprint: [1.8, 0.9, 0.92] },
  prop_dining_table: { placement: 'floor', targetHeight: 0.76, footprint: [1.09, 0.76, 1.09] },
  prop_fridge: { placement: 'floor', targetHeight: 1.75, footprint: [0.9, 1.75, 0.98] },
  prop_stove: { placement: 'floor', targetHeight: 0.92, footprint: [0.76, 0.92, 0.8] },
  prop_fan: { placement: 'floor', targetHeight: 0.96, footprint: [0.62, 0.96, 0.58] },
  prop_trash_bin: { placement: 'floor', targetHeight: 0.54, footprint: [0.44, 0.54, 0.44] },
  prop_umbrella_stand: { placement: 'floor', targetHeight: 0.68, footprint: [0.46, 0.68, 0.46] },
  prop_houseplant: { placement: 'floor', targetHeight: 0.85, footprint: [0.72, 0.85, 0.7] },
  prop_broom: { placement: 'floor', targetHeight: 1.24, footprint: [0.38, 1.24, 0.32] },
  prop_mop: { placement: 'floor', targetHeight: 1.24, footprint: [0.44, 1.24, 0.48] },
  ext_park_bench: { placement: 'floor', targetMaxDim: 1.25, footprint: [1.25, 0.88, 0.72] },
  ext_tree_shade: { placement: 'floor', targetHeight: 2.15, footprint: [1.0, 2.15, 1.0] },
  ext_street_lamp: { placement: 'floor', targetHeight: 2.15, footprint: [0.64, 2.15, 0.64] },
  ext_sidewalk_planter: { placement: 'floor', targetHeight: 0.74, footprint: [0.68, 0.74, 0.64] },
  ext_plaza_fountain: { placement: 'floor', targetHeight: 1.4, footprint: [1.36, 1.4, 1.36] },
  ani_dog: { placement: 'floor', targetHeight: 0.56, footprint: [0.54, 0.56, 0.54] },
  ani_cat: { placement: 'floor', targetHeight: 0.36, footprint: [0.48, 0.36, 0.48] },

  // Surface-resting models (placed flush at minY === slot.floorY on support fixtures)
  prop_cash_register: { placement: 'surface', targetMaxDim: 0.44, footprint: [0.44, 0.44, 0.42] },
  prop_pastry_case: { placement: 'surface', targetMaxDim: 0.44, footprint: [0.44, 0.38, 0.38] },
  prop_laptop: { placement: 'surface', targetMaxDim: 0.4, footprint: [0.4, 0.31, 0.4] },
  prop_desk_lamp: { placement: 'surface', targetHeight: 0.44, footprint: [0.35, 0.44, 0.24] },
  prop_paper_grocery_bag: { placement: 'surface', targetHeight: 0.38, footprint: [0.3, 0.38, 0.24] },
  prop_shirt_stack: { placement: 'surface', targetMaxDim: 0.36, footprint: [0.36, 0.24, 0.32] },
  prop_shoebox: { placement: 'surface', targetMaxDim: 0.36, footprint: [0.36, 0.22, 0.28] },
  prop_gift_box: { placement: 'surface', targetMaxDim: 0.34, footprint: [0.34, 0.34, 0.32] },
  prop_bread: { placement: 'surface', targetMaxDim: 0.34, footprint: [0.34, 0.18, 0.22] },
  prop_folders: { placement: 'surface', targetMaxDim: 0.32, footprint: [0.32, 0.2, 0.28] },
  prop_coffee_bag: { placement: 'surface', targetHeight: 0.3, footprint: [0.24, 0.3, 0.22] },
  prop_bills_mail: { placement: 'surface', targetMaxDim: 0.28, footprint: [0.28, 0.18, 0.24] },
  prop_soup_bowl: { placement: 'surface', targetMaxDim: 0.26, footprint: [0.26, 0.24, 0.26] },
  prop_bandage_box: { placement: 'surface', targetMaxDim: 0.26, footprint: [0.26, 0.2, 0.22] },
  prop_iced_drink: { placement: 'surface', targetHeight: 0.26, footprint: [0.2, 0.26, 0.2] },
  prop_cake_slice: { placement: 'surface', targetMaxDim: 0.24, footprint: [0.24, 0.2, 0.24] },
  prop_toothbrush_soap: { placement: 'surface', targetHeight: 0.24, footprint: [0.24, 0.24, 0.18] },
  prop_thermometer: { placement: 'surface', targetMaxDim: 0.24, footprint: [0.24, 0.18, 0.18] },
  prop_tissue_box: { placement: 'surface', targetHeight: 0.22, footprint: [0.24, 0.22, 0.24] },
  prop_coffee_cup_takeaway: { placement: 'surface', targetHeight: 0.22, footprint: [0.18, 0.22, 0.18] },
  prop_medicine_bottle: { placement: 'surface', targetHeight: 0.22, footprint: [0.18, 0.22, 0.18] },
  prop_alarm_clock: { placement: 'surface', targetHeight: 0.22, footprint: [0.22, 0.22, 0.18] },
  prop_phone: { placement: 'surface', targetMaxDim: 0.22, footprint: [0.2, 0.18, 0.2] },
  prop_keys: { placement: 'surface', targetMaxDim: 0.22, footprint: [0.22, 0.22, 0.18] },
};

function getPlacementSpec(modelId: string, itemId: string | null): ModelPlacementSpec {
  if (modelId === 'prop_folders' && itemId !== null && PAPERWORK_ITEMS.has(itemId)) {
    return PAPERWORK_PLACEMENT_SPEC;
  }
  return Object.hasOwn(MODEL_PLACEMENT_SPECS, modelId)
    ? (MODEL_PLACEMENT_SPECS[modelId] ?? DEFAULT_SURFACE_PLACEMENT_SPEC)
    : DEFAULT_SURFACE_PLACEMENT_SPEC;
}

interface FixtureStyle {
  readonly northY: number;
  readonly sideY: number;
  readonly northNoun: 'counter' | 'desk' | 'table';
  readonly sideNoun: 'shelf' | 'desk' | 'table';
  readonly southNoun: 'desk' | 'table';
  readonly islandNoun: 'desk' | 'table';
}

function getFixtureStyle(layout: TownRoomLayout, kind: SceneShellKind): FixtureStyle {
  if (layout.buildingId === 'workplace' || layout.id.includes('office')) {
    return {
      northY: 0.76,
      sideY: 0.76,
      northNoun: 'desk',
      sideNoun: 'desk',
      southNoun: 'desk',
      islandNoun: 'desk',
    };
  }
  if (kind === 'outdoor') {
    return {
      northY: 0.56,
      sideY: 0.56,
      northNoun: 'table',
      sideNoun: 'table',
      southNoun: 'table',
      islandNoun: 'table',
    };
  }
  if (kind === 'home') {
    return {
      northY: 0.74,
      sideY: 0.74,
      northNoun: 'table',
      sideNoun: 'table',
      southNoun: 'table',
      islandNoun: 'table',
    };
  }
  return {
    northY: 0.78,
    sideY: 0.74,
    northNoun: 'counter',
    sideNoun: 'shelf',
    southNoun: 'table',
    islandNoun: 'table',
  };
}

type SlotZone =
  | 'north'
  | 'west'
  | 'east'
  | 'southWest'
  | 'southEast'
  | 'islandNorth'
  | 'islandSouth';

interface DisplaySlot {
  readonly zone: SlotZone;
  readonly wx: number;
  readonly wz: number;
  readonly floorY: number;
  readonly standWorld: Vec3;
  readonly rotationY: number;
  readonly alongZAxis: boolean;
}

function namedOutdoorKind(id: string): SceneOutdoorKind | null {
  const tokens = new Set(id.toLowerCase().split('_'));
  if (tokens.has('beach') || tokens.has('shore') || tokens.has('sea')) return 'beach';
  if (tokens.has('park')) return 'park';
  if (tokens.has('bus')) return 'busStop';
  if (tokens.has('plaza') || tokens.has('square')) return 'plaza';
  return null;
}

function classifyGenericShellKind(layout: TownRoomLayout): SceneShellKind {
  const tokens = layout.id.toLowerCase().split('_');
  const isShop = tokens.some((t) => t === 'shop' || t === 'store' || t === 'kiosk');
  if (layout.buildingId === 'home' || layout.buildingId === 'family_house') {
    return 'home';
  }
  if (namedOutdoorKind(layout.id) !== null && !isShop) {
    return 'outdoor';
  }
  return 'shop';
}

function atmosphereForKind(
  kind: SceneShellKind,
  outdoorKind: SceneOutdoorKind | undefined,
): SceneAtmospherePreset {
  if (kind === 'home') return 'warm_interior_day';
  if (kind === 'shop') return 'commercial_interior_day';
  switch (outdoorKind) {
    case 'beach':
      return 'coastal_breeze_day';
    case 'park':
      return 'tropical_park_day';
    case 'busStop':
      return 'old_san_juan_day';
    default:
      return 'coqui_pueblo_golden_hour';
  }
}

function buildGenericShell(
  kind: SceneShellKind,
  outdoorKind: SceneOutdoorKind | undefined,
): SceneShell {
  const atmosphere = atmosphereForKind(kind, outdoorKind);
  if (kind === 'outdoor') {
    const floorMaterial =
      outdoorKind === 'beach'
        ? 'beach_sand'
        : outdoorKind === 'park'
          ? 'park_meadow_grass'
          : outdoorKind === 'busStop'
            ? 'asphalt_street'
            : 'plaza_stone_pavers';
    return {
      kind: 'outdoor',
      ...(outdoorKind !== undefined ? { outdoorKind } : {}),
      halfW: HALF_W,
      halfD: HALF_D,
      wallHeight: WALL_H,
      floorMaterial,
      ...(outdoorKind === 'beach' ? { floorAccentMaterial: 'coastal_water' } : {}),
      ...(outdoorKind === 'park' ? { floorAccentMaterial: 'sandstone_path' } : {}),
      ...(outdoorKind === 'busStop' ? { floorAccentMaterial: 'sidewalk_stone' } : {}),
      plinthMaterial: 'plinth_stone',
      atmosphere,
    };
  }
  if (kind === 'home') {
    return {
      kind: 'home',
      halfW: HALF_W,
      halfD: HALF_D,
      wallHeight: WALL_H,
      floorMaterial: 'home_wood_floor',
      wallMaterial: 'interior_plaster',
      trimMaterial: 'mahogany',
      plinthMaterial: 'plinth_stone',
      atmosphere,
      hasWestWall: true,
      hasEastWall: true,
      hasNorthWall: true,
    };
  }
  return {
    kind: 'shop',
    halfW: HALF_W,
    halfD: HALF_D,
    wallHeight: WALL_H,
    floorMaterial: 'shop_terrazzo',
    wallMaterial: 'shop_mint_wall',
    trimMaterial: 'mahogany',
    plinthMaterial: 'plinth_stone',
    atmosphere,
    hasWestWall: true,
    hasEastWall: true,
    hasNorthWall: true,
  };
}

function doorwayForEdge(
  source: TownRoomDoorway,
  edge: TownDoorwayDirection,
  centerCoord: number,
  isOutdoor: boolean,
): SceneDoorway {
  switch (edge) {
    case 'north': {
      const walkTo = vec3(centerCoord, 0, -HALF_D + 0.62);
      return {
        id: source.id,
        targetKind: source.targetKind,
        targetRoomId: source.targetRoomId,
        direction: source.direction,
        labelKey: source.labelKey,
        position: vec3(centerCoord, 0, -HALF_D + 0.2),
        rotationY: 0,
        walkTo,
        arrival: walkTo,
        hitBox: isOutdoor
          ? box3(centerCoord - 0.61, 0, -HALF_D, centerCoord + 0.61, 0.44, -HALF_D + 0.5)
          : box3(centerCoord - 0.6, 0, -HALF_D - 0.08, centerCoord + 0.6, 2.05, -HALF_D + 0.12),
      };
    }
    case 'west': {
      const walkTo = vec3(-HALF_W + 0.62, 0, centerCoord);
      return {
        id: source.id,
        targetKind: source.targetKind,
        targetRoomId: source.targetRoomId,
        direction: source.direction,
        labelKey: source.labelKey,
        position: vec3(-HALF_W + 0.2, 0, centerCoord),
        rotationY: Math.PI * 0.5,
        walkTo,
        arrival: walkTo,
        hitBox: isOutdoor
          ? box3(-HALF_W, 0, centerCoord - 0.61, -HALF_W + 0.5, 0.44, centerCoord + 0.61)
          : box3(-HALF_W - 0.08, 0, centerCoord - 0.6, -HALF_W + 0.12, 2.05, centerCoord + 0.6),
      };
    }
    case 'east': {
      const walkTo = vec3(HALF_W - 0.62, 0, centerCoord);
      return {
        id: source.id,
        targetKind: source.targetKind,
        targetRoomId: source.targetRoomId,
        direction: source.direction,
        labelKey: source.labelKey,
        position: vec3(HALF_W - 0.2, 0, centerCoord),
        rotationY: -Math.PI * 0.5,
        walkTo,
        arrival: walkTo,
        hitBox: isOutdoor
          ? box3(HALF_W - 0.5, 0, centerCoord - 0.61, HALF_W, 0.44, centerCoord + 0.61)
          : box3(HALF_W - 0.12, 0, centerCoord - 0.6, HALF_W + 0.08, 2.05, centerCoord + 0.6),
      };
    }
    case 'south':
    case 'exit':
    default: {
      const walkTo = vec3(centerCoord, 0, HALF_D - 0.62);
      return {
        id: source.id,
        targetKind: source.targetKind,
        targetRoomId: source.targetRoomId,
        direction: source.direction,
        labelKey: source.labelKey,
        position: vec3(centerCoord, 0, HALF_D - 0.2),
        rotationY: 0,
        walkTo,
        arrival: walkTo,
        hitBox: isOutdoor
          ? box3(centerCoord - 0.61, 0, HALF_D - 0.5, centerCoord + 0.61, 0.44, HALF_D)
          : box3(centerCoord - 0.6, 0, HALF_D - 0.12, centerCoord + 0.6, 2.05, HALF_D + 0.08),
        isFrontThreshold: true,
      };
    }
  }
}

function buildGenericDoorways(
  doorways: readonly TownRoomDoorway[],
  isOutdoor: boolean,
): {
  readonly specs: readonly SceneDoorway[];
  readonly centersByEdge: Readonly<Record<string, readonly number[]>>;
} {
  const grouped: Record<string, TownRoomDoorway[]> = {
    north: [],
    south: [],
    west: [],
    east: [],
  };
  for (const d of doorways) {
    const edge = d.direction === 'exit' ? 'south' : d.direction;
    const bucket = grouped[edge];
    if (bucket !== undefined) {
      bucket.push(d);
    }
  }

  const specs: SceneDoorway[] = [];
  const centersByEdge: Record<string, number[]> = {};

  for (const edge of ['north', 'south', 'west', 'east'] as const) {
    const list = grouped[edge] ?? [];
    const centers: number[] = [];
    for (let i = 0; i < list.length; i += 1) {
      const d = list[i];
      if (d === undefined) continue;
      const c = list.length === 1 ? 0 : -1.5 + (3.0 * i) / (list.length - 1);
      centers.push(c);
      specs.push(doorwayForEdge(d, edge, c, isOutdoor));
    }
    centersByEdge[edge] = centers;
  }

  return { specs, centersByEdge };
}

function splitInterval(
  lo: number,
  hi: number,
  doorCenters: readonly number[],
): ReadonlyArray<readonly [number, number]> {
  let segments: Array<readonly [number, number]> = [[lo, hi]];
  for (const c of doorCenters) {
    const cutLo = c - DOOR_GAP_HALF;
    const cutHi = c + DOOR_GAP_HALF;
    const next: Array<readonly [number, number]> = [];
    for (const seg of segments) {
      if (cutHi <= seg[0] || cutLo >= seg[1]) {
        next.push(seg);
      } else {
        if (cutLo - seg[0] >= 0.18) next.push([seg[0], cutLo]);
        if (seg[1] - cutHi >= 0.18) next.push([cutHi, seg[1]]);
      }
    }
    segments = next;
  }
  return segments;
}

function selectDisplaySlots(
  touchCount: number,
  northY: number,
  sideY: number,
  doorCentersByEdge: Readonly<Record<string, readonly number[]>>,
): readonly DisplaySlot[] {
  const clearOfDoors = (edge: string, coord: number): boolean => {
    const doors = doorCentersByEdge[edge] ?? [];
    for (const dc of doors) {
      if (Math.abs(coord - dc) < 0.85) return false;
    }
    return true;
  };

  const northXs = [-2.4, -1.8, -1.2, -0.6, 0, 0.6, 1.2, 1.8, 2.4];
  const sideZs = [-1.74, -1.16, -0.58, 0, 0.58, 1.16, 1.74];
  const southXs = [-2.4, -1.8, -1.2, 1.2, 1.8, 2.4];
  const islandXs = [-1.2, -0.4, 0.4, 1.2];

  const north: DisplaySlot[] = northXs
    .filter((wx) => clearOfDoors('north', wx))
    .map((wx) => ({
      zone: 'north' as const,
      wx,
      wz: -2.41,
      floorY: northY,
      standWorld: vec3(Math.max(-2.18, Math.min(2.18, wx)), 0, -1.78),
      rotationY: 0,
      alongZAxis: false,
    }));

  const west: DisplaySlot[] = sideZs
    .filter((wz) => clearOfDoors('west', wz))
    .map((wz) => ({
      zone: 'west' as const,
      wx: -2.81,
      wz,
      floorY: sideY,
      standWorld: vec3(-2.18, 0, Math.max(-1.78, Math.min(1.78, wz))),
      rotationY: Math.PI * 0.5,
      alongZAxis: true,
    }));

  const east: DisplaySlot[] = sideZs
    .filter((wz) => clearOfDoors('east', wz))
    .map((wz) => ({
      zone: 'east' as const,
      wx: 2.81,
      wz,
      floorY: sideY,
      standWorld: vec3(2.18, 0, Math.max(-1.78, Math.min(1.78, wz))),
      rotationY: -Math.PI * 0.5,
      alongZAxis: true,
    }));

  const south: DisplaySlot[] = southXs
    .filter((wx) => clearOfDoors('south', wx))
    .map((wx) => ({
      zone: wx < 0 ? ('southWest' as const) : ('southEast' as const),
      wx,
      wz: 2.41,
      floorY: sideY,
      standWorld: vec3(Math.max(-2.18, Math.min(2.18, wx)), 0, 1.82),
      rotationY: Math.PI,
      alongZAxis: false,
    }));

  const centerOut = (list: readonly DisplaySlot[]): DisplaySlot[] => {
    const copy = [...list];
    copy.sort((a, b) => {
      const da = a.zone === 'west' || a.zone === 'east' ? Math.abs(a.wz) : Math.abs(a.wx);
      const db = b.zone === 'west' || b.zone === 'east' ? Math.abs(b.wz) : Math.abs(b.wx);
      return da - db;
    });
    return copy;
  };

  let perimeter: DisplaySlot[];
  if (touchCount <= 9) {
    const n = centerOut(north);
    const w = centerOut(west);
    const e = centerOut(east);
    const out: DisplaySlot[] = [];
    const maxLen = Math.max(n.length, w.length, e.length);
    for (let i = 0; i < maxLen; i += 1) {
      const ni = n[i];
      const wi = w[i];
      const ei = e[i];
      if (ni !== undefined) out.push(ni);
      if (wi !== undefined) out.push(wi);
      if (ei !== undefined) out.push(ei);
    }
    out.push(...south);
    perimeter = out;
  } else {
    perimeter = [...north, ...west, ...east, ...south];
  }

  if (touchCount <= perimeter.length) {
    return perimeter;
  }

  const islandNorth: DisplaySlot[] = islandXs.map((wx) => ({
    zone: 'islandNorth',
    wx,
    wz: -0.35,
    floorY: sideY,
    standWorld: vec3(wx, 0, -0.92),
    rotationY: 0,
    alongZAxis: false,
  }));
  const islandSouth: DisplaySlot[] = islandXs.map((wx) => ({
    zone: 'islandSouth',
    wx,
    wz: 0.55,
    floorY: sideY,
    standWorld: vec3(wx, 0, 1.12),
    rotationY: 0,
    alongZAxis: false,
  }));

  return [...perimeter, ...islandNorth, ...islandSouth];
}

function resolveSpotWorld(
  raw: Vec3,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
): Vec3 {
  const minX = bounds.minX + 0.45;
  const maxX = bounds.maxX - 0.45;
  const minZ = bounds.minZ + 0.45;
  const maxZ = bounds.maxZ - 0.45;
  const clamped = vec3(
    Math.max(minX, Math.min(maxX, raw.x)),
    0,
    Math.max(minZ, Math.min(maxZ, raw.z)),
  );
  if (!pointBlocked(clamped.x, clamped.z, bounds, obstacles, AVATAR_RADIUS)) {
    return clamped;
  }
  return snapPointToWalkable(clamped, bounds, obstacles, 2.5) ?? vec3(0, 0, 0.35);
}

function isReachableStandPoint(
  pt: Vec3,
  spawn: Vec3,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
): boolean {
  return (
    !pointBlocked(pt.x, pt.z, bounds, obstacles, AVATAR_RADIUS) &&
    findPath(spawn, pt, bounds, obstacles).reachable
  );
}

function resolveReachableStandPoint(
  target: Vec3,
  spawn: Vec3,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
): Vec3 {
  const clamped = vec3(
    Math.max(bounds.minX + AVATAR_RADIUS, Math.min(bounds.maxX - AVATAR_RADIUS, target.x)),
    0,
    Math.max(bounds.minZ + AVATAR_RADIUS, Math.min(bounds.maxZ - AVATAR_RADIUS, target.z)),
  );
  if (isReachableStandPoint(clamped, spawn, bounds, obstacles)) {
    return clamped;
  }
  for (let r = 0.15; r <= 2.5; r += 0.15) {
    for (let a = 0; a < 24; a += 1) {
      const ang = (a / 24) * Math.PI * 2;
      const candidate = vec3(clamped.x + Math.cos(ang) * r, 0, clamped.z + Math.sin(ang) * r);
      if (isReachableStandPoint(candidate, spawn, bounds, obstacles)) {
        return candidate;
      }
    }
  }
  return snapPointToWalkable(clamped, bounds, obstacles, 2.5) ?? spawn;
}

function overlapsAnyObstacle(
  minX: number,
  maxX: number,
  minZ: number,
  maxZ: number,
  obstacles: readonly SceneObstacle[],
  margin = 0,
): boolean {
  for (const ob of obstacles) {
    if (ob.surfaceGroup !== undefined) continue;
    if (
      minX <= ob.maxX + margin &&
      maxX >= ob.minX - margin &&
      minZ <= ob.maxZ + margin &&
      maxZ >= ob.minZ - margin
    ) {
      return true;
    }
  }
  return false;
}

function blocksAnyDoorway(
  minX: number,
  maxX: number,
  minZ: number,
  maxZ: number,
  doorways: readonly SceneDoorway[],
): boolean {
  for (const d of doorways) {
    for (const pt of [d.walkTo, d.arrival]) {
      if (
        pt.x >= minX - AVATAR_RADIUS &&
        pt.x <= maxX + AVATAR_RADIUS &&
        pt.z >= minZ - AVATAR_RADIUS &&
        pt.z <= maxZ + AVATAR_RADIUS
      ) {
        return true;
      }
    }
  }
  return false;
}

function findUnoccupiedFloorSpot(
  bw: number,
  bd: number,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
  doorways: readonly SceneDoorway[],
): { readonly fx: number; readonly fz: number } {
  const hw = bw * 0.5;
  const hd = bd * 0.5;
  const minCx = bounds.minX + hw + 0.3;
  const maxCx = bounds.maxX - hw - 0.3;
  const minCz = bounds.minZ + hd + 0.3;
  const maxCz = bounds.maxZ - hd - 0.3;

  for (const margin of [0.55, 0.2, 0.04]) {
    for (let cz = -1.4; cz <= 1.6; cz += 0.25) {
      for (let cx = -2.2; cx <= 2.2; cx += 0.25) {
        if (cx < minCx || cx > maxCx || cz < minCz || cz > maxCz) continue;
        const minX = cx - hw;
        const maxX = cx + hw;
        const minZ = cz - hd;
        const maxZ = cz + hd;
        if (
          !overlapsAnyObstacle(minX, maxX, minZ, maxZ, obstacles, margin) &&
          !blocksAnyDoorway(minX, maxX, minZ, maxZ, doorways)
        ) {
          return { fx: cx, fz: cz };
        }
      }
    }
  }

  return { fx: 0, fz: 0 };
}

interface TouchEntry {
  readonly index: number;
  readonly ta: TownTouchArea;
  readonly modelId: string | null;
  readonly spec: ModelPlacementSpec | null;
}

interface SupportFixtureSegment {
  readonly id: string;
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
  readonly height: number;
}

/**
 * Deterministic, non-overlapping 3D room converter ported from `generic_3d_room_spec.dart`.
 * Honors `ta.propId` per request #1524 before falling back to `resolveItemModelId` and
 * easel display placeholders, grounds vehicles/chairs/floor furniture at realistic scale,
 * and emits visible architectural support fixtures beneath every surface prop.
 */
export function convertGenericTownRoom(layout: TownRoomLayout): TownSceneDescriptor {
  if (isRetiredTownRoom(layout.id) || isRetiredTownBuilding(layout.buildingId)) {
    throw new Error(`Cannot convert retired fort room "${layout.id}" (building "${layout.buildingId}").`);
  }

  const kind = classifyGenericShellKind(layout);
  const outdoorKind = kind === 'outdoor' ? namedOutdoorKind(layout.id) ?? 'plaza' : undefined;
  const floorSpace = canonicalFloorSpace(layout.sizeW, layout.sizeH, HALF_W, HALF_D);
  const walkBounds: WalkBounds = { minX: -HALF_W, maxX: HALF_W, minZ: -HALF_D, maxZ: HALF_D };
  const doorwayResult = buildGenericDoorways(layout.doorways, kind === 'outdoor');
  const fixtureStyle = getFixtureStyle(layout, kind);

  const floorEntries: TouchEntry[] = [];
  const surfaceEntries: TouchEntry[] = [];
  for (let i = 0; i < layout.touchAreas.length; i += 1) {
    const ta = layout.touchAreas[i];
    if (ta === undefined) continue;
    const modelId = resolveItemModelId(ta.itemId, ta.propId);
    if (modelId !== null) {
      const spec = getPlacementSpec(modelId, ta.itemId);
      const entry: TouchEntry = { index: i, ta, modelId, spec };
      if (spec.placement === 'floor') {
        floorEntries.push(entry);
      } else {
        surfaceEntries.push(entry);
      }
    } else {
      surfaceEntries.push({ index: i, ta, modelId: null, spec: null });
    }
  }

  const slots = selectDisplaySlots(
    surfaceEntries.length,
    fixtureStyle.northY,
    fixtureStyle.sideY,
    doorwayResult.centersByEdge,
  );

  const surfaceProps: ScenePropPlacement[] = [];
  const occupiedZones = new Set<SlotZone>();
  const placedSurfaceCoords: Array<{ readonly zone: SlotZone; readonly wx: number; readonly wz: number }> = [];

  for (let i = 0; i < surfaceEntries.length && i < slots.length; i += 1) {
    const entry = surfaceEntries[i];
    const slot = slots[i];
    if (entry === undefined || slot === undefined) continue;
    const { ta, modelId, spec } = entry;
    occupiedZones.add(slot.zone);
    placedSurfaceCoords.push({ zone: slot.zone, wx: slot.wx, wz: slot.wz });

    if (modelId !== null && spec !== null) {
      const [rawW, bh, rawD] = spec.footprint;
      const bw = slot.alongZAxis ? rawD : rawW;
      const bd = slot.alongZAxis ? rawW : rawD;
      const bounds = box3FromCenter(slot.wx, slot.floorY, slot.wz, bw, bh, bd);
      surfaceProps.push({
        id: ta.id,
        touchAreaId: ta.id,
        itemId: ta.itemId,
        modelId,
        displayKind: 'glb',
        position: vec3(slot.wx, slot.floorY, slot.wz),
        rotationY: slot.rotationY,
        ...(spec.targetHeight !== undefined ? { targetHeight: spec.targetHeight } : {}),
        ...(spec.targetMaxDim !== undefined ? { targetMaxDim: spec.targetMaxDim } : {}),
        surfaceGroup: `generic_${slot.zone}`,
        bounds3d: bounds,
        hitBox: bounds,
        walkTo: slot.standWorld,
        faceTarget: vec3(slot.wx, slot.floorY + bh * 0.5, slot.wz),
        interactive: true,
      });
    } else {
      const hitHalfX = slot.alongZAxis ? 0.14 : 0.16;
      const hitHalfZ = slot.alongZAxis ? 0.16 : 0.14;
      const bounds = box3(
        slot.wx - hitHalfX,
        slot.floorY,
        slot.wz - hitHalfZ,
        slot.wx + hitHalfX,
        slot.floorY + 0.34,
        slot.wz + hitHalfZ,
      );
      surfaceProps.push({
        id: ta.id,
        touchAreaId: ta.id,
        itemId: ta.itemId,
        modelId: null,
        displayKind: 'easel',
        position: vec3(slot.wx, slot.floorY, slot.wz),
        rotationY: slot.rotationY,
        surfaceGroup: `generic_${slot.zone}`,
        bounds3d: bounds,
        hitBox: bounds,
        walkTo: slot.standWorld,
        faceTarget: vec3(slot.wx, slot.floorY + 0.16, slot.wz),
        interactive: true,
      });
    }
  }

  const hasCoordInSpan = (
    zones: readonly SlotZone[],
    axis: 'x' | 'z',
    lo: number,
    hi: number,
  ): boolean =>
    placedSurfaceCoords.some(
      (c) =>
        zones.includes(c.zone) &&
        (axis === 'x' ? c.wx >= lo - 1e-6 && c.wx <= hi + 1e-6 : c.wz >= lo - 1e-6 && c.wz <= hi + 1e-6),
    );

  const northWanted = occupiedZones.has('north');
  const northSegments = northWanted
    ? splitInterval(-2.72, 2.72, doorwayResult.centersByEdge['north'] ?? []).filter(
        (seg) =>
          (kind === 'shop' && occupiedZones.has('north')) ||
          hasCoordInSpan(['north'], 'x', seg[0], seg[1]),
      )
    : [];
  const westSegments = occupiedZones.has('west')
    ? splitInterval(-2.02, 2.02, doorwayResult.centersByEdge['west'] ?? []).filter((seg) =>
        hasCoordInSpan(['west'], 'z', seg[0], seg[1]),
      )
    : [];
  const eastSegments = occupiedZones.has('east')
    ? splitInterval(-2.02, 2.02, doorwayResult.centersByEdge['east'] ?? []).filter((seg) =>
        hasCoordInSpan(['east'], 'z', seg[0], seg[1]),
      )
    : [];
  const southCenters = doorwayResult.centersByEdge['south'] ?? [];
  const southFlankSegments = [
    ...(occupiedZones.has('southWest')
      ? splitInterval(-2.72, -0.98, southCenters).filter((seg) =>
          hasCoordInSpan(['southWest'], 'x', seg[0], seg[1]),
        )
      : []),
    ...(occupiedZones.has('southEast')
      ? splitInterval(0.98, 2.72, southCenters).filter((seg) =>
          hasCoordInSpan(['southEast'], 'x', seg[0], seg[1]),
        )
      : []),
  ];

  const supportFixtures: SupportFixtureSegment[] = [
    ...northSegments.map((seg, idx) => ({
      id: `generic_north_${fixtureStyle.northNoun}_${String(idx)}`,
      minX: seg[0],
      maxX: seg[1],
      minZ: -2.72,
      maxZ: -2.1,
      height: fixtureStyle.northY,
    })),
    ...westSegments.map((seg, idx) => ({
      id: `generic_west_${fixtureStyle.sideNoun}_${String(idx)}`,
      minX: -3.12,
      maxX: -2.5,
      minZ: seg[0],
      maxZ: seg[1],
      height: fixtureStyle.sideY,
    })),
    ...eastSegments.map((seg, idx) => ({
      id: `generic_east_${fixtureStyle.sideNoun}_${String(idx)}`,
      minX: 2.5,
      maxX: 3.12,
      minZ: seg[0],
      maxZ: seg[1],
      height: fixtureStyle.sideY,
    })),
    ...southFlankSegments.map((seg, idx) => ({
      id: `generic_south_${fixtureStyle.southNoun}_${String(idx)}`,
      minX: seg[0],
      maxX: seg[1],
      minZ: 2.1,
      maxZ: 2.72,
      height: fixtureStyle.sideY,
    })),
    ...(occupiedZones.has('islandNorth') && hasCoordInSpan(['islandNorth'], 'x', -1.52, 1.52)
      ? [
          {
            id: `generic_island_north_${fixtureStyle.islandNoun}`,
            minX: -1.52,
            maxX: 1.52,
            minZ: -0.59,
            maxZ: -0.11,
            height: fixtureStyle.sideY,
          },
        ]
      : []),
    ...(occupiedZones.has('islandSouth') && hasCoordInSpan(['islandSouth'], 'x', -1.52, 1.52)
      ? [
          {
            id: `generic_island_south_${fixtureStyle.islandNoun}`,
            minX: -1.52,
            maxX: 1.52,
            minZ: 0.31,
            maxZ: 0.79,
            height: fixtureStyle.sideY,
          },
        ]
      : []),
  ];

  const obstacles: SceneObstacle[] = supportFixtures.map((fix) => ({
    id: fix.id,
    minX: fix.minX,
    maxX: fix.maxX,
    minZ: fix.minZ,
    maxZ: fix.maxZ,
  }));

  const supportProps: ScenePropPlacement[] = supportFixtures.map((fix) => {
    const cx = (fix.minX + fix.maxX) * 0.5;
    const cz = (fix.minZ + fix.maxZ) * 0.5;
    const box = box3(fix.minX, 0, fix.minZ, fix.maxX, fix.height, fix.maxZ);
    return {
      id: fix.id,
      touchAreaId: null,
      itemId: null,
      modelId: null,
      displayKind: 'architecture',
      position: vec3(cx, 0, cz),
      rotationY: 0,
      bounds3d: box,
      hitBox: box,
      walkTo: null,
      faceTarget: vec3(cx, fix.height * 0.5, cz),
      interactive: false,
    };
  });

  // Place floor-standing props (vehicles, chairs, racks, etc.) in clear central bay slots
  const sortedFloorEntries = [...floorEntries].sort((a, b) => {
    const aSpec = a.spec ?? DEFAULT_SURFACE_PLACEMENT_SPEC;
    const bSpec = b.spec ?? DEFAULT_SURFACE_PLACEMENT_SPEC;
    const areaDiff = bSpec.footprint[0] * bSpec.footprint[2] - aSpec.footprint[0] * aSpec.footprint[2];
    return Math.abs(areaDiff) > 1e-6 ? areaDiff : a.index - b.index;
  });

  const hasIslands = occupiedZones.has('islandNorth') || occupiedZones.has('islandSouth');
  interface PendingFloorItem {
    readonly entry: TouchEntry;
    readonly fx: number;
    readonly fz: number;
    readonly rotationY: number;
    readonly bw: number;
    readonly bh: number;
    readonly bd: number;
    readonly obstacle: SceneObstacle;
  }
  const pendingFloorItems: PendingFloorItem[] = [];

  for (let i = 0; i < sortedFloorEntries.length; i += 1) {
    const entry = sortedFloorEntries[i];
    if (entry === undefined || entry.modelId === null || entry.spec === null) continue;
    const [w, bh, d] = entry.spec.footprint;
    let fx: number;
    let fz: number;
    let rotationY: number;

    if (!hasIslands && sortedFloorEntries.length === 1) {
      if (entry.modelId === 'prop_bistro_chair' || entry.modelId === 'prop_office_chair') {
        fx = 0.15;
        fz = -0.82;
        rotationY = Math.PI;
      } else {
        fx = 0;
        fz = -0.35;
        rotationY = 0;
      }
    } else if (!hasIslands && sortedFloorEntries.length === 2) {
      if (i === 0) {
        fx = -0.68;
        fz = -0.15;
        rotationY = 0;
      } else {
        fx = 1.18;
        fz = -0.15;
        rotationY = 0;
      }
    } else if (!hasIslands && i < 4) {
      if (i === 0) {
        fx = -0.68;
        fz = -0.78;
        rotationY = 0;
      } else if (i === 1) {
        fx = -0.65;
        fz = 1.06;
        rotationY = 0;
      } else if (i === 2) {
        fx = 1.36;
        fz = -0.58;
        rotationY = w > d ? Math.PI * 0.5 : 0;
      } else {
        fx = 1.36;
        fz = 1.02;
        rotationY = w > d ? Math.PI * 0.5 : 0;
      }
    } else {
      rotationY = w > d ? Math.PI * 0.5 : 0;
      const rotatedAlongZ = Math.abs(Math.sin(rotationY)) > 0.5;
      const candW = rotatedAlongZ ? d : w;
      const candD = rotatedAlongZ ? w : d;
      const spot = findUnoccupiedFloorSpot(candW, candD, walkBounds, obstacles, doorwayResult.specs);
      fx = spot.fx;
      fz = spot.fz;
    }

    const rotatedAlongZ = Math.abs(Math.sin(rotationY)) > 0.5;
    const bw = rotatedAlongZ ? d : w;
    const bd = rotatedAlongZ ? w : d;
    let minX = fx - bw * 0.5;
    let maxX = fx + bw * 0.5;
    let minZ = fz - bd * 0.5;
    let maxZ = fz + bd * 0.5;

    if (
      overlapsAnyObstacle(minX, maxX, minZ, maxZ, obstacles, 0.02) ||
      blocksAnyDoorway(minX, maxX, minZ, maxZ, doorwayResult.specs)
    ) {
      const fallbackSpot = findUnoccupiedFloorSpot(bw, bd, walkBounds, obstacles, doorwayResult.specs);
      fx = fallbackSpot.fx;
      fz = fallbackSpot.fz;
      minX = fx - bw * 0.5;
      maxX = fx + bw * 0.5;
      minZ = fz - bd * 0.5;
      maxZ = fz + bd * 0.5;
    }

    const floorObstacle: SceneObstacle = {
      id: `generic_floor_${entry.ta.id}`,
      minX,
      maxX,
      minZ,
      maxZ,
    };
    obstacles.push(floorObstacle);
    pendingFloorItems.push({
      entry,
      fx,
      fz,
      rotationY,
      bw,
      bh,
      bd,
      obstacle: floorObstacle,
    });
  }

  // Finalize spots and spawn AFTER all obstacles (support fixtures + floor items) exist
  const spotsList: SceneSpot[] = [];
  for (const [id, pt] of Object.entries(layout.spots)) {
    const raw = layoutPointToWorld(floorSpace, pt);
    const resolved = resolveSpotWorld(raw, walkBounds, obstacles);
    spotsList.push({
      id,
      position: resolved,
      layoutPoint: worldPointToLayout(floorSpace, resolved),
    });
  }
  if (!Object.hasOwn(layout.spots, 'spawn')) {
    const fallbackRaw = layoutPointToWorld(floorSpace, {
      x: layout.sizeW * 0.5,
      y: layout.sizeH * 0.85,
    });
    const resolved = resolveSpotWorld(fallbackRaw, walkBounds, obstacles);
    spotsList.push({
      id: 'spawn',
      position: resolved,
      layoutPoint: worldPointToLayout(floorSpace, resolved),
    });
  }

  const spots = makeSpotsRecord(spotsList);
  const spawn = spots['spawn']?.position ?? vec3(0, 0, 1.5);

  // Validate surface props' walkTo against final obstacles + A* reachability from spawn
  const validatedSurfaceProps = surfaceProps.map((prop) => {
    const target = prop.walkTo;
    if (target === null) return prop;
    const validWalkTo = resolveReachableStandPoint(target, spawn, walkBounds, obstacles);
    return validWalkTo === target ? prop : { ...prop, walkTo: validWalkTo };
  });

  // Compute each floor item's walkTo after spawn and all obstacles are finalized
  const floorProps: ScenePropPlacement[] = pendingFloorItems.map((item) => {
    const { entry, fx, fz, rotationY, bw, bh, bd, obstacle } = item;
    const ta = entry.ta;
    const spec = entry.spec ?? DEFAULT_SURFACE_PLACEMENT_SPEC;
    const standOffset = AVATAR_RADIUS + 0.14;
    const candidates: readonly Vec3[] = [
      vec3(fx, 0, obstacle.maxZ + standOffset),
      vec3(obstacle.maxX + standOffset, 0, fz),
      vec3(obstacle.minX - standOffset, 0, fz),
      vec3(fx, 0, obstacle.minZ - standOffset),
    ];

    let chosenWalkTo: Vec3 | null = null;
    for (const cand of candidates) {
      if (isReachableStandPoint(cand, spawn, walkBounds, obstacles)) {
        chosenWalkTo = cand;
        break;
      }
    }
    if (chosenWalkTo === null) {
      chosenWalkTo = resolveReachableStandPoint(candidates[0] ?? vec3(fx, 0, fz), spawn, walkBounds, obstacles);
    }

    const bounds = box3FromCenter(fx, 0, fz, bw, bh, bd);
    return {
      id: ta.id,
      touchAreaId: ta.id,
      itemId: ta.itemId,
      modelId: entry.modelId,
      displayKind: 'glb',
      position: vec3(fx, 0, fz),
      rotationY,
      ...(spec.targetHeight !== undefined ? { targetHeight: spec.targetHeight } : {}),
      ...(spec.targetMaxDim !== undefined ? { targetMaxDim: spec.targetMaxDim } : {}),
      bounds3d: bounds,
      hitBox: bounds,
      walkTo: chosenWalkTo,
      faceTarget: vec3(fx, bh * 0.5, fz),
      interactive: true,
    };
  });

  const props: ScenePropPlacement[] = [...validatedSurfaceProps, ...floorProps, ...supportProps];

  return {
    schemaVersion: 1,
    id: layout.id,
    buildingId: layout.buildingId,
    level: layout.level,
    sourceKind: 'generic_3d',
    floorSpace,
    shell: buildGenericShell(kind, outdoorKind),
    spawn,
    walkBounds,
    elevationZones: [],
    spots,
    obstacles,
    doorways: doorwayResult.specs,
    props,
    npcs: [],
    signAnchors: layout.signAnchors.map((sa) =>
      makeSignAnchor(sa.id, sa.textKey, vec3(0, 2.5, -HALF_D + 0.1), {
        x: sa.x,
        y: sa.y,
        w: sa.w,
        h: sa.h,
      }),
    ),
    dynamicOverlays: layout.dynamicOverlays.map((ov) =>
      makeOverlayBinding(
        ov.id,
        ov.kind,
        ov.stateFlag,
        vec3(((ov.x / layout.sizeW) - 0.5) * HALF_W * 2, 1.5, ((ov.y / layout.sizeH) - 0.5) * HALF_D * 2),
      ),
    ),
    camera: {
      position: vec3(0, 6.2, 8.2),
      target: vec3(0, 0.5, -0.2),
      fov: 45,
      supportsCornerTurn: true,
    },
    guardrails: MOBILE_SCENE_GUARDRAILS,
    estimatedArchitectureTriangles: 2200 + supportFixtures.length * 24,
    estimatedArchitectureDrawCalls: 9 + supportFixtures.length,
  };
}
