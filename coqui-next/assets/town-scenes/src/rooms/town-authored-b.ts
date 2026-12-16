import type { TownRoomDoorway, TownRoomLayout, TownTouchArea } from '@coqui/contracts';
import {
  box3,
  box3FromCenter,
  canonicalFloorSpace,
  layoutPointToWorld,
  makeOverlayBinding,
  makeSignAnchor,
  makeSpotsRecord,
  vec3,
} from '../helpers.ts';
import { MOBILE_SCENE_GUARDRAILS, resolveItemModelId } from '../model-catalog.ts';
import type {
  SceneDoorway,
  SceneObstacle,
  ScenePropPlacement,
  SceneSpot,
  TownSceneDescriptor,
  Vec3,
} from '../types.ts';
import { archProp, glbProp } from './family-house-shared.ts';

const HALF_W = 3.2;
const HALF_D = 2.8;

const FALLBACK_SLOTS: ReadonlyArray<readonly [number, number]> = [
  [-1.35, -0.75],
  [0, -0.75],
  [1.35, -0.75],
  [-1.35, 0.25],
  [1.35, 0.25],
  [-1.35, 1.15],
  [1.35, 1.15],
];

interface ParkPlacement {
  readonly prop: ScenePropPlacement;
  readonly extraObstacle?: SceneObstacle;
}

function placementForParkTouchArea(
  ta: TownTouchArea,
  fallbackIndex: number,
): ParkPlacement {
  if (ta.propId !== null && ta.propId !== '') {
    const modelId = resolveItemModelId(ta.itemId, ta.propId);
    const slot = FALLBACK_SLOTS[fallbackIndex % FALLBACK_SLOTS.length] ?? [0, -0.75];
    if (modelId !== null) {
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId,
          position: vec3(slot[0], 0, slot[1]),
          targetMaxDim: 0.45,
          size: [0.4, 0.45, 0.4],
          walkTo: vec3(slot[0], 0, slot[1] + 0.55),
        }),
      };
    }
  }

  const itemId = ta.itemId ?? ta.id;
  switch (itemId) {
    case 'item_tree':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ext_tree_shade',
          position: vec3(-2.52, 0, -2.12),
          targetHeight: 2.15,
          size: [0.84, 2.15, 0.84],
          walkTo: vec3(-1.62, 0, -1.52),
        }),
      };
    case 'item_park_bench':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ext_park_bench',
          position: vec3(-2.44, 0, 0.64),
          targetMaxDim: 0.9,
          size: [0.88, 0.88, 0.72],
          walkTo: vec3(-1.62, 0, 0.64),
        }),
      };
    case 'item_park':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(-1.26, 0.72, -2.28),
          hitBox: box3(-1.52, 0, -2.54, -1.0, 1.45, -2.02),
          walkTo: vec3(-1.26, 0, -1.52),
        }),
        extraObstacle: { id: 'park_signpost', minX: -1.56, maxX: -0.96, minZ: -2.58, maxZ: -1.98 },
      };
    case 'item_dog':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ani_dog',
          position: vec3(-0.12, 0, -1.92),
          targetHeight: 0.56,
          size: [0.52, 0.56, 0.52],
          walkTo: vec3(-0.12, 0, -1.16),
        }),
        extraObstacle: { id: 'park_dog', minX: -0.42, maxX: 0.18, minZ: -2.22, maxZ: -1.62 },
      };
    case 'item_cat':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ani_cat',
          position: vec3(0.92, 0, -2.12),
          targetHeight: 0.38,
          size: [0.52, 0.38, 0.52],
          walkTo: vec3(0.92, 0, -1.36),
        }),
        extraObstacle: { id: 'park_cat', minX: 0.62, maxX: 1.22, minZ: -2.42, maxZ: -1.82 },
      };
    case 'item_man':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(-2.22, 0.68, -0.78),
          hitBox: box3(-2.48, 0, -1.04, -1.96, 1.35, -0.52),
          walkTo: vec3(-1.58, 0, -0.78),
        }),
        extraObstacle: { id: 'park_man', minX: -2.52, maxX: -1.92, minZ: -1.08, maxZ: -0.48 },
      };
    case 'item_woman':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(-0.08, 0.68, -0.08),
          hitBox: box3(-0.34, 0, -0.34, 0.18, 1.35, 0.18),
          walkTo: vec3(-0.08, 0, 0.56),
        }),
        extraObstacle: { id: 'park_woman', minX: -0.38, maxX: 0.22, minZ: -0.38, maxZ: 0.22 },
      };
    case 'item_sir_gentleman':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(1.28, 0.7, -0.08),
          hitBox: box3(1.02, 0, -0.34, 1.54, 1.4, 0.18),
          walkTo: vec3(0.6, 0, -0.08),
        }),
        extraObstacle: { id: 'park_sir', minX: 0.98, maxX: 1.58, minZ: -0.38, maxZ: 0.22 },
      };
    case 'item_madam_lady':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(-1.55, 0.69, 2.18),
          hitBox: box3(-1.81, 0, 1.92, -1.29, 1.38, 2.44),
          walkTo: vec3(-0.94, 0, 1.88),
        }),
        extraObstacle: { id: 'park_madam', minX: -1.85, maxX: -1.25, minZ: 1.88, maxZ: 2.48 },
      };
    case 'item_bird':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ani_bird_tropical',
          position: vec3(-2.34, 0.48, -1.22),
          targetMaxDim: 0.36,
          surfaceGroup: 'park_birdbath',
          size: [0.36, 0.36, 0.36],
          walkTo: vec3(-1.65, 0, -1.12),
        }),
        extraObstacle: { id: 'park_birdbath', minX: -2.62, maxX: -2.06, minZ: -1.5, maxZ: -0.94 },
      };
    case 'item_duck':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'ani_bird_tropical',
          position: vec3(-0.88, 0.04, -1.78),
          targetMaxDim: 0.36,
          surfaceGroup: 'park_pond',
          size: [0.36, 0.36, 0.36],
          walkTo: vec3(-0.45, 0, -0.88),
        }),
      };
    case 'item_fish_animal':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(0.88, 0.12, -1.78),
          surfaceGroup: 'park_pond',
          hitBox: box3(0.68, 0, -1.98, 1.08, 0.4, -1.58),
          walkTo: vec3(0.45, 0, -0.88),
        }),
      };
    case 'item_water':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(0, 0.25, -1.42),
          surfaceGroup: 'park_pond',
          hitBox: box3(-0.22, 0, -1.64, 0.22, 0.56, -1.2),
          walkTo: vec3(0, 0, -0.88),
        }),
      };
    case 'item_flower':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'prop_houseplant',
          position: vec3(2.4, 0, -1.22),
          targetHeight: 0.72,
          size: [0.6, 0.72, 0.56],
          walkTo: vec3(1.75, 0, -1.12),
        }),
        extraObstacle: { id: 'park_flower_bed', minX: 2.1, maxX: 2.74, minZ: -1.52, maxZ: -0.92 },
      };
    case 'item_ball':
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(-1.12, 0.24, 1.48),
          hitBox: box3(-1.34, 0, 1.26, -0.9, 0.48, 1.7),
          walkTo: vec3(-0.56, 0, 1.48),
        }),
        extraObstacle: { id: 'park_ball', minX: -1.38, maxX: -0.86, minZ: 1.24, maxZ: 1.72 },
      };
    case 'item_bread':
      return {
        prop: glbProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          modelId: 'prop_bread',
          position: vec3(1.45, 0.62, 1.44),
          targetMaxDim: 0.34,
          surfaceGroup: 'park_picnic_table',
          size: [0.34, 0.26, 0.28],
          walkTo: vec3(0.7, 0, 1.44),
        }),
        extraObstacle: { id: 'park_picnic_table', minX: 1.06, maxX: 1.84, minZ: 1.12, maxZ: 1.76 },
      };
    default: {
      const slot = FALLBACK_SLOTS[fallbackIndex % FALLBACK_SLOTS.length] ?? [0, -0.75];
      return {
        prop: archProp({
          id: ta.id,
          touchAreaId: ta.id,
          itemId: ta.itemId,
          displayKind: 'custom_sculpt',
          position: vec3(slot[0], 0.37, slot[1]),
          hitBox: box3FromCenter(slot[0], 0, slot[1], 0.48, 0.75, 0.48),
          walkTo: vec3(slot[0], 0, slot[1] + 0.55),
        }),
      };
    }
  }
}

function buildParkDoorways(
  isGrounds: boolean,
  layoutDoorways?: readonly TownRoomDoorway[],
): readonly SceneDoorway[] {
  if (layoutDoorways === undefined || layoutDoorways.length === 0) {
    return [
      {
        id: 'exit_to_town_map',
        targetKind: 'townMap',
        targetRoomId: null,
        direction: 'exit',
        labelKey: null,
        position: vec3(0, 0, 2.6),
        rotationY: 0,
        walkTo: vec3(0, 0, 2.34),
        arrival: vec3(0, 0, 2.2),
        hitBox: box3(-0.88, 0, 2.4, 0.88, 0.3, 2.8),
        isFrontThreshold: true,
      },
    ];
  }

  const hasNamedExit = layoutDoorways.some((d) => d.id === 'exit_to_town_map');
  const isPrimarySouthExit = (d: TownRoomDoorway): boolean =>
    hasNamedExit ? d.id === 'exit_to_town_map' : d.direction === 'exit';
  const hasPrimaryExit = layoutDoorways.some(isPrimarySouthExit);

  let eastCount = 0;
  let westCount = 0;
  let northCount = 0;
  let southExtraCount = 0;
  for (const d of layoutDoorways) {
    if (isPrimarySouthExit(d)) continue;
    if (d.direction === 'east') eastCount += 1;
    else if (d.direction === 'west') westCount += 1;
    else if (d.direction === 'north') northCount += 1;
    else southExtraCount += 1;
  }

  let eastIdx = 0;
  let westIdx = 0;
  let northIdx = 0;
  let southExtraIdx = 0;

  return layoutDoorways.map((d): SceneDoorway => {
    if (isPrimarySouthExit(d)) {
      return {
        id: d.id,
        targetKind: d.targetKind,
        targetRoomId: d.targetRoomId,
        direction: d.direction,
        labelKey: d.labelKey,
        position: vec3(0, 0, 2.6),
        rotationY: 0,
        walkTo: vec3(0, 0, 2.34),
        arrival: vec3(0, 0, 2.2),
        hitBox: box3(-0.88, 0, 2.4, 0.88, 0.3, 2.8),
        isFrontThreshold: true,
      };
    }

    if (d.direction === 'east') {
      const idx = eastIdx;
      eastIdx += 1;
      const cz = eastCount === 1 ? -0.35 : -0.55 + (0.4 * idx) / (eastCount - 1);
      return {
        id: d.id,
        targetKind: d.targetKind,
        targetRoomId: d.targetRoomId,
        direction: d.direction,
        labelKey: d.labelKey,
        position: vec3(HALF_W - 0.2, 0, cz),
        rotationY: -Math.PI * 0.5,
        walkTo: vec3(HALF_W - 0.62, 0, cz),
        arrival: vec3(HALF_W - 0.82, 0, cz),
        hitBox: box3(HALF_W - 0.5, 0, cz - 0.55, HALF_W, 0.44, cz + 0.55),
      };
    }

    if (d.direction === 'west') {
      const idx = westIdx;
      westIdx += 1;
      const westBaseZ = isGrounds ? -0.35 : -0.12;
      const cz =
        westCount === 1
          ? westBaseZ
          : isGrounds
            ? -0.55 + (0.4 * idx) / (westCount - 1)
            : -0.16 + (0.08 * idx) / (westCount - 1);
      return {
        id: d.id,
        targetKind: d.targetKind,
        targetRoomId: d.targetRoomId,
        direction: d.direction,
        labelKey: d.labelKey,
        position: vec3(-HALF_W + 0.2, 0, cz),
        rotationY: Math.PI * 0.5,
        walkTo: vec3(-HALF_W + 0.62, 0, cz),
        arrival: vec3(-HALF_W + 0.82, 0, cz),
        hitBox: box3(-HALF_W, 0, cz - 0.55, -HALF_W + 0.5, 0.44, cz + 0.55),
      };
    }

    if (d.direction === 'north') {
      const idx = northIdx;
      northIdx += 1;
      const cx = northCount === 1 ? 0 : -1.1 + (2.2 * idx) / (northCount - 1);
      return {
        id: d.id,
        targetKind: d.targetKind,
        targetRoomId: d.targetRoomId,
        direction: d.direction,
        labelKey: d.labelKey,
        position: vec3(cx, 0, -HALF_D + 0.2),
        rotationY: 0,
        walkTo: vec3(cx, 0, -HALF_D + 0.62),
        arrival: vec3(cx, 0, -HALF_D + 0.82),
        hitBox: box3(cx - 0.61, 0, -HALF_D, cx + 0.61, 0.44, -HALF_D + 0.5),
      };
    }

    const idx = southExtraIdx;
    southExtraIdx += 1;
    const cx =
      !hasPrimaryExit && southExtraCount === 1
        ? 0
        : southExtraCount === 1
          ? 1.35
          : hasPrimaryExit
            ? 1.1 + (0.65 * idx) / (southExtraCount - 1)
            : -0.45 + (1.8 * idx) / (southExtraCount - 1);
    return {
      id: d.id,
      targetKind: d.targetKind,
      targetRoomId: d.targetRoomId,
      direction: d.direction,
      labelKey: d.labelKey,
      position: vec3(cx, 0, 2.6),
      rotationY: 0,
      walkTo: vec3(cx, 0, 2.34),
      arrival: vec3(cx, 0, 2.2),
      hitBox: box3(cx - 0.61, 0, 2.4, cx + 0.61, 0.3, 2.8),
      isFrontThreshold: true,
    };
  });
}

export function buildParkScene(
  roomId: 'park_path' | 'park_grounds',
  layout?: TownRoomLayout,
): TownSceneDescriptor {
  const isGrounds = roomId === 'park_grounds';
  const sizeW = layout?.sizeW ?? 216;
  const sizeH = layout?.sizeH ?? 384;
  const floorSpace = canonicalFloorSpace(sizeW, sizeH, HALF_W, HALF_D, {
    minLx: 20,
    maxLx: 196,
    minLy: 194,
    maxLy: 362,
  });

  const spawn = vec3(0, 0, 1.95);
  const spotDefs: Record<string, Vec3> = {
    spawn,
    mama_spot: vec3(-0.72, 0, 1.98),
    ...(isGrounds
      ? { friend_m: vec3(-1.12, 0, -0.2), friend_f: vec3(1.12, 0, -0.2) }
      : { hermana: vec3(0.58, 0, 0.92), coqui_mascota: vec3(-1.05, 0, 0.52) }),
  };

  const spotsList: SceneSpot[] = [];
  const seenSpots = new Set<string>();
  for (const [id, pos] of Object.entries(spotDefs)) {
    seenSpots.add(id);
    const lp = layout?.spots[id];
    spotsList.push({
      id,
      position: pos,
      layoutPoint: lp ?? {
        x:
          floorSpace.minLx +
          ((pos.x - floorSpace.minWx) / (floorSpace.maxWx - floorSpace.minWx)) *
            (floorSpace.maxLx - floorSpace.minLx),
        y:
          floorSpace.minLy +
          ((pos.z - floorSpace.minWz) / (floorSpace.maxWz - floorSpace.minWz)) *
            (floorSpace.maxLy - floorSpace.minLy),
      },
    });
  }
  if (layout !== undefined) {
    for (const [id, pt] of Object.entries(layout.spots)) {
      if (seenSpots.has(id)) continue;
      spotsList.push({ id, position: layoutPointToWorld(floorSpace, pt), layoutPoint: pt });
    }
  }

  const obstacles: SceneObstacle[] = [
    { id: 'park_tree_nw', minX: -2.98, maxX: -2.06, minZ: -2.58, maxZ: -1.66 },
    { id: 'park_tree_ne', minX: 2.08, maxX: 2.98, minZ: -2.58, maxZ: -1.66 },
    { id: 'park_tree_sw', minX: -3.0, maxX: -2.16, minZ: 1.54, maxZ: 2.46 },
    {
      id: 'park_tree_se',
      minX: isGrounds ? 2.34 : 2.16,
      maxX: isGrounds ? 3.18 : 3.0,
      minZ: isGrounds ? 1.12 : 1.54,
      maxZ: isGrounds ? 1.96 : 2.46,
    },
    { id: 'park_lamp_post', minX: 1.54, maxX: 2.02, minZ: -2.62, maxZ: -2.14 },
    { id: 'park_bench_west', minX: -2.92, maxX: -2.04, minZ: 0.24, maxZ: 1.04 },
    { id: 'park_bench_east', minX: 2.08, maxX: 2.94, minZ: 0.24, maxZ: 1.04 },
    ...(isGrounds
      ? [
          { id: 'park_pond', minX: -1.18, maxX: 1.18, minZ: -2.48, maxZ: -1.18 },
          { id: 'npc_friend_m', minX: -1.34, maxX: -0.9, minZ: -0.82, maxZ: -0.48 },
          { id: 'npc_friend_f', minX: 0.9, maxX: 1.34, minZ: -0.82, maxZ: -0.48 },
        ]
      : [
          { id: 'npc_hermana', minX: 0.74, maxX: 1.16, minZ: 0.88, maxZ: 1.22 },
          { id: 'npc_coqui_mascota', minX: -1.16, maxX: -0.76, minZ: 0.46, maxZ: 0.78 },
        ]),
  ];

  const props: ScenePropPlacement[] = [];
  const touchAreas = layout?.touchAreas ?? [];
  let fallbackIndex = 0;
  for (const ta of touchAreas) {
    const placed = placementForParkTouchArea(ta, fallbackIndex);
    fallbackIndex += 1;
    props.push(placed.prop);
    if (placed.extraObstacle !== undefined) {
      obstacles.push(placed.extraObstacle);
    }
  }

  const doorways = buildParkDoorways(isGrounds, layout?.doorways);

  return {
    schemaVersion: 1,
    id: roomId,
    buildingId: layout?.buildingId ?? 'town_park',
    level: layout?.level ?? 'a1',
    sourceKind: 'authored_3d',
    floorSpace,
    shell: {
      kind: 'outdoor',
      outdoorKind: 'park',
      halfW: HALF_W,
      halfD: HALF_D,
      wallHeight: 2.65,
      floorMaterial: 'park_meadow_grass',
      floorAccentMaterial: 'sandstone_path',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'tropical_park_day',
    },
    spawn,
    walkBounds: { minX: -HALF_W, maxX: HALF_W, minZ: -HALF_D, maxZ: HALF_D },
    elevationZones: [],
    spots: makeSpotsRecord(spotsList),
    obstacles,
    doorways,
    props,
    npcs: [],
    signAnchors: (layout?.signAnchors ?? []).map((sa) =>
      makeSignAnchor(sa.id, sa.textKey, vec3(0, 2.4, -2.6), { x: sa.x, y: sa.y, w: sa.w, h: sa.h }),
    ),
    dynamicOverlays: (layout?.dynamicOverlays ?? []).map((ov) =>
      makeOverlayBinding(
        ov.id,
        ov.kind,
        ov.stateFlag,
        vec3(((ov.x / sizeW) - 0.5) * HALF_W * 2, 1.5, ((ov.y / sizeH) - 0.5) * HALF_D * 2),
      ),
    ),
    camera: {
      position: vec3(0, 6.2, 8.2),
      target: vec3(0, 0.5, -0.2),
      fov: 45,
      supportsCornerTurn: true,
    },
    guardrails: MOBILE_SCENE_GUARDRAILS,
    estimatedArchitectureTriangles: 2600,
    estimatedArchitectureDrawCalls: 9,
  };
}
