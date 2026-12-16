import type { TownDoorwayDirection, TownRoomDoorway, TownRoomLayout } from '@coqui/contracts';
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
import { AVATAR_RADIUS, pointBlocked, snapPointToWalkable } from '../pathfinding.ts';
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
  surfaceY: number,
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
      wz: -2.38,
      floorY: surfaceY,
      standWorld: vec3(Math.max(-2.18, Math.min(2.18, wx)), 0, -1.78),
      rotationY: 0,
      alongZAxis: false,
    }));

  const west: DisplaySlot[] = sideZs
    .filter((wz) => clearOfDoors('west', wz))
    .map((wz) => ({
      zone: 'west' as const,
      wx: -2.8,
      wz,
      floorY: surfaceY,
      standWorld: vec3(-2.18, 0, Math.max(-1.78, Math.min(1.78, wz))),
      rotationY: Math.PI * 0.5,
      alongZAxis: true,
    }));

  const east: DisplaySlot[] = sideZs
    .filter((wz) => clearOfDoors('east', wz))
    .map((wz) => ({
      zone: 'east' as const,
      wx: 2.8,
      wz,
      floorY: surfaceY,
      standWorld: vec3(2.18, 0, Math.max(-1.78, Math.min(1.78, wz))),
      rotationY: -Math.PI * 0.5,
      alongZAxis: true,
    }));

  const south: DisplaySlot[] = southXs
    .filter((wx) => clearOfDoors('south', wx))
    .map((wx) => ({
      zone: wx < 0 ? ('southWest' as const) : ('southEast' as const),
      wx,
      wz: 2.38,
      floorY: surfaceY,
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
    floorY: surfaceY,
    standWorld: vec3(wx, 0, -0.82),
    rotationY: 0,
    alongZAxis: false,
  }));
  const islandSouth: DisplaySlot[] = islandXs.map((wx) => ({
    zone: 'islandSouth',
    wx,
    wz: 0.55,
    floorY: surfaceY,
    standWorld: vec3(wx, 0, 1.02),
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

/**
 * Deterministic, non-overlapping 3D room converter ported from `generic_3d_room_spec.dart`.
 * Honors `ta.propId` per request #1524 before falling back to `resolveItemModelId` and
 * easel display placeholders, and rejects retired fort rooms.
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

  const surfaceY = kind === 'outdoor' ? 0.42 : 0.72;
  const slots = selectDisplaySlots(
    layout.touchAreas.length,
    surfaceY,
    doorwayResult.centersByEdge,
  );

  const props: ScenePropPlacement[] = [];
  const occupiedZones = new Set<SlotZone>();

  for (let i = 0; i < layout.touchAreas.length && i < slots.length; i += 1) {
    const ta = layout.touchAreas[i];
    const slot = slots[i];
    if (ta === undefined || slot === undefined) continue;
    occupiedZones.add(slot.zone);

    const modelId = resolveItemModelId(ta.itemId, ta.propId);
    if (modelId !== null) {
      const bounds = box3FromCenter(slot.wx, slot.floorY, slot.wz, 0.32, 0.36, 0.32);
      props.push({
        id: ta.id,
        touchAreaId: ta.id,
        itemId: ta.itemId,
        modelId,
        displayKind: 'glb',
        position: vec3(slot.wx, slot.floorY, slot.wz),
        rotationY: slot.rotationY,
        targetMaxDim: 0.36,
        surfaceGroup: `generic_${slot.zone}`,
        bounds3d: bounds,
        hitBox: bounds,
        walkTo: slot.standWorld,
        faceTarget: vec3(slot.wx, slot.floorY + 0.16, slot.wz),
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
      props.push({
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

  const northWanted = kind === 'shop' || occupiedZones.has('north');
  const northSegments = northWanted
    ? splitInterval(-2.72, 2.72, doorwayResult.centersByEdge['north'] ?? [])
    : [];
  const westSegments = occupiedZones.has('west')
    ? splitInterval(-2.02, 2.02, doorwayResult.centersByEdge['west'] ?? [])
    : [];
  const eastSegments = occupiedZones.has('east')
    ? splitInterval(-2.02, 2.02, doorwayResult.centersByEdge['east'] ?? [])
    : [];
  const southCenters = doorwayResult.centersByEdge['south'] ?? [];
  const southFlankSegments = [
    ...(occupiedZones.has('southWest') ? splitInterval(-2.72, -0.98, southCenters) : []),
    ...(occupiedZones.has('southEast') ? splitInterval(0.98, 2.72, southCenters) : []),
  ];

  const obstacles: SceneObstacle[] = [
    ...northSegments.map((seg, idx) => ({
      id: `generic_north_${String(idx)}`,
      minX: seg[0],
      maxX: seg[1],
      minZ: -2.72,
      maxZ: -2.1,
    })),
    ...westSegments.map((seg, idx) => ({
      id: `generic_west_${String(idx)}`,
      minX: -3.12,
      maxX: -2.5,
      minZ: seg[0],
      maxZ: seg[1],
    })),
    ...eastSegments.map((seg, idx) => ({
      id: `generic_east_${String(idx)}`,
      minX: 2.5,
      maxX: 3.12,
      minZ: seg[0],
      maxZ: seg[1],
    })),
    ...southFlankSegments.map((seg, idx) => ({
      id: `generic_south_${String(idx)}`,
      minX: seg[0],
      maxX: seg[1],
      minZ: 2.1,
      maxZ: 2.72,
    })),
    ...(occupiedZones.has('islandNorth')
      ? [{ id: 'generic_island_north', minX: -1.52, maxX: 1.52, minZ: -0.53, maxZ: -0.17 }]
      : []),
    ...(occupiedZones.has('islandSouth')
      ? [{ id: 'generic_island_south', minX: -1.52, maxX: 1.52, minZ: 0.37, maxZ: 0.73 }]
      : []),
  ];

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
    estimatedArchitectureTriangles: 2200,
    estimatedArchitectureDrawCalls: 9,
  };
}
