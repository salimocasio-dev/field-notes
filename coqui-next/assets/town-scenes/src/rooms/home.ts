import type { TownRoomLayout } from '@coqui/contracts';
import {
  box3,
  layoutPointToWorld,
  makeOverlayBinding,
  makeSignAnchor,
  makeSpotsRecord,
  vec3,
} from '../helpers.ts';
import { MOBILE_SCENE_GUARDRAILS } from '../model-catalog.ts';
import type {
  FloorSpaceMapping,
  SceneDoorway,
  SceneNpcAnchor,
  SceneObstacle,
  ScenePropPlacement,
  SceneShell,
  SceneSpot,
  TownSceneDescriptor,
  Vec3,
  WalkBounds,
} from '../types.ts';
import { archProp, glbProp } from './family-house-shared.ts';

const HOME_LIVING_FLOOR_SPACE: FloorSpaceMapping = {
  minLx: 20,
  maxLx: 196,
  minLy: 194,
  maxLy: 364,
  minWx: -3.05,
  maxWx: 3.05,
  minWz: -2.65,
  maxWz: 2.65,
};

const HOME_KITCHEN_FLOOR_SPACE: FloorSpaceMapping = {
  minLx: 22,
  maxLx: 194,
  minLy: 196,
  maxLy: 360,
  minWx: -3.0,
  maxWx: 3.0,
  minWz: -2.6,
  maxWz: 2.6,
};

const HOME_DOORSTEP_FLOOR_SPACE: FloorSpaceMapping = {
  minLx: 22,
  maxLx: 190,
  minLy: 216,
  maxLy: 362,
  minWx: -3.15,
  maxWx: 3.15,
  minWz: -2.75,
  maxWz: 2.75,
};

function buildSpotsFromLayout(
  layout: TownRoomLayout | undefined,
  floorSpace: FloorSpaceMapping,
  defaults: Readonly<Record<string, Vec3>>,
): Readonly<Record<string, SceneSpot>> {
  const spots: SceneSpot[] = [];
  const seen = new Set<string>();
  for (const [id, pos] of Object.entries(defaults)) {
    seen.add(id);
    const lp = layout?.spots[id];
    spots.push({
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
      if (seen.has(id)) continue;
      spots.push({
        id,
        position: layoutPointToWorld(floorSpace, pt),
        layoutPoint: pt,
      });
    }
  }
  return makeSpotsRecord(spots);
}

function buildHomeSceneEnvelope(
  id: string,
  layout: TownRoomLayout | undefined,
  floorSpace: FloorSpaceMapping,
  shell: SceneShell,
  spawn: Vec3,
  walkBounds: WalkBounds,
  extraSpots: Readonly<Record<string, Vec3>>,
  obstacles: readonly SceneObstacle[],
  doorways: readonly SceneDoorway[],
  props: readonly ScenePropPlacement[],
  npcs: readonly SceneNpcAnchor[],
  estimatedArchitectureTriangles: number,
  estimatedArchitectureDrawCalls: number,
): TownSceneDescriptor {
  const spots = buildSpotsFromLayout(layout, floorSpace, { spawn, ...extraSpots });
  const signAnchors = (layout?.signAnchors ?? []).map((sa) =>
    makeSignAnchor(sa.id, sa.textKey, vec3(0, 2.55, -shell.halfD + 0.1), {
      x: sa.x,
      y: sa.y,
      w: sa.w,
      h: sa.h,
    }),
  );
  const dynamicOverlays = (layout?.dynamicOverlays ?? []).map((ov) =>
    makeOverlayBinding(
      ov.id,
      ov.kind,
      ov.stateFlag,
      vec3(
        ((ov.x / (layout?.sizeW ?? 216)) - 0.5) * shell.halfW * 2,
        1.2,
        ((ov.y / (layout?.sizeH ?? 384)) - 0.5) * shell.halfD * 2,
      ),
    ),
  );

  return {
    schemaVersion: 1,
    id,
    buildingId: layout?.buildingId ?? 'home',
    level: layout?.level ?? 'a1',
    sourceKind: 'authored_3d',
    floorSpace,
    shell,
    spawn,
    walkBounds,
    elevationZones: [],
    spots,
    obstacles,
    doorways,
    props,
    npcs,
    signAnchors,
    dynamicOverlays,
    camera: {
      position: vec3(0, 5.8, 7.6),
      target: vec3(0, 0.5, -0.2),
      fov: 45,
      supportsCornerTurn: true,
    },
    guardrails: MOBILE_SCENE_GUARDRAILS,
    estimatedArchitectureTriangles,
    estimatedArchitectureDrawCalls,
  };
}

export function buildHomeLivingScene(layout?: TownRoomLayout): TownSceneDescriptor {
  const spawn = layoutPointToWorld(HOME_LIVING_FLOOR_SPACE, layout?.spots['spawn'] ?? { x: 108, y: 290 });

  return buildHomeSceneEnvelope(
    'home_living',
    layout,
    HOME_LIVING_FLOOR_SPACE,
    {
      kind: 'home',
      halfW: 3.05,
      halfD: 2.65,
      wallHeight: 2.65,
      floorMaterial: 'home_wood_floor',
      wallMaterial: 'interior_plaster',
      trimMaterial: 'mahogany',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'warm_interior_day',
      hasWestWall: true,
      hasEastWall: true,
      hasNorthWall: true,
      windows: [
        {
          id: 'home_living_window',
          wall: 'north',
          position: vec3(0, 1.65, -2.6),
          width: 1.04,
          height: 1.12,
          touchAreaId: 'ta_living_window',
        },
      ],
    },
    spawn,
    { minX: -3.05, maxX: 3.05, minZ: -2.65, maxZ: 2.65 },
    {
      sofa: vec3(-1.45, 0, -1.25),
      bed: vec3(1.15, 0, -1.25),
      table: vec3(0.6, 0, 0.45),
      fan: vec3(1.65, 0, 1.35),
      door_kitchen: vec3(-2.55, 0, 0.75),
      door_out: vec3(0, 0, 2.26),
    },
    [
      { id: 'prop_sofa', minX: -2.42, maxX: -0.68, minZ: -2.52, maxZ: -1.68 },
      { id: 'prop_bed', minX: 0.48, maxX: 2.18, minZ: -2.52, maxZ: -1.64 },
      { id: 'prop_dining_table', minX: -0.6, maxX: 0.52, minZ: -0.95, maxZ: -0.05 },
      { id: 'prop_bistro_chair', minX: 0.68, maxX: 1.24, minZ: -0.78, maxZ: -0.22 },
      { id: 'prop_fan', minX: 2.02, maxX: 2.74, minZ: 1.55, maxZ: 2.25 },
      { id: 'prop_moving_box', minX: -2.78, maxX: -2.08, minZ: 1.55, maxZ: 2.25 },
    ],
    [
      {
        id: 'door_to_kitchen',
        targetKind: 'room',
        targetRoomId: 'home_kitchen',
        direction: 'west',
        labelKey: 'sign_home_kitchen',
        position: vec3(-2.95, 0, 0.75),
        rotationY: Math.PI * 0.5,
        walkTo: vec3(-2.55, 0, 0.75),
        arrival: vec3(-2.35, 0, 0.75),
        hitBox: box3(-3.14, 0, 0.17, -2.92, 2.15, 1.33),
      },
      {
        id: 'door_to_doorstep',
        targetKind: 'room',
        targetRoomId: 'home_doorstep',
        direction: 'south',
        labelKey: 'sign_home_doorstep',
        position: vec3(0, 0, 2.58),
        rotationY: 0,
        walkTo: vec3(0, 0, 2.26),
        arrival: vec3(0, 0, 2.05),
        hitBox: box3(-0.62, 0, 2.34, 0.62, 2.15, 2.66),
        isFrontThreshold: true,
        touchAreaId: 'ta_living_door',
        itemId: 'item_door',
      },
    ],
    [
      glbProp({
        id: 'ta_living_sofa',
        touchAreaId: 'ta_living_sofa',
        itemId: 'item_sofa',
        modelId: 'prop_sofa',
        position: vec3(-1.55, 0, -2.1),
        targetMaxDim: 1.8,
        size: [1.74, 0.9, 0.84],
        walkTo: vec3(-1.45, 0, -1.25),
      }),
      glbProp({
        id: 'ta_living_bed',
        touchAreaId: 'ta_living_bed',
        itemId: 'item_bed',
        modelId: 'prop_bed',
        position: vec3(1.33, 0, -2.08),
        rotationY: Math.PI,
        targetMaxDim: 1.75,
        size: [1.7, 0.9, 0.88],
        walkTo: vec3(1.15, 0, -1.25),
      }),
      archProp({
        id: 'ta_living_window',
        touchAreaId: 'ta_living_window',
        itemId: 'item_window',
        position: vec3(0, 1.65, -2.6),
        surfaceGroup: 'home_living_north_wall',
        hitBox: box3(-0.52, 1.12, -2.72, 0.52, 2.24, -2.52),
        walkTo: vec3(-0.1, 0, -1.5),
      }),
      glbProp({
        id: 'ta_living_table',
        touchAreaId: 'ta_living_table',
        itemId: 'item_table',
        modelId: 'prop_dining_table',
        position: vec3(-0.04, 0, -0.5),
        targetMaxDim: 1.0,
        size: [1.12, 0.5, 0.9],
        walkTo: vec3(0, 0, 0.35),
      }),
      glbProp({
        id: 'ta_living_chair',
        touchAreaId: 'ta_living_chair',
        itemId: 'item_chair',
        modelId: 'prop_bistro_chair',
        position: vec3(0.96, 0, -0.5),
        rotationY: Math.PI,
        targetHeight: 0.76,
        size: [0.56, 0.76, 0.56],
        walkTo: vec3(1.56, 0, -0.5),
      }),
      glbProp({
        id: 'ta_living_lamp',
        touchAreaId: 'ta_living_lamp',
        itemId: 'item_lamp',
        modelId: 'prop_desk_lamp',
        position: vec3(-0.2, 0.5, -0.66),
        targetHeight: 0.38,
        surfaceGroup: 'home_living_table',
        size: [0.22, 0.38, 0.22],
        walkTo: vec3(-0.2, 0, 0.35),
      }),
      glbProp({
        id: 'ta_living_key',
        touchAreaId: 'ta_living_key',
        itemId: 'item_key',
        modelId: 'prop_keys',
        position: vec3(0.16, 0.5, -0.44),
        targetMaxDim: 0.2,
        surfaceGroup: 'home_living_table',
        size: [0.18, 0.12, 0.18],
        walkTo: vec3(0.16, 0, 0.35),
      }),
      glbProp({
        id: 'ta_living_fan',
        touchAreaId: 'ta_living_fan',
        itemId: 'item_fan',
        modelId: 'prop_fan',
        position: vec3(2.38, 0, 1.9),
        targetHeight: 0.92,
        size: [0.72, 0.92, 0.7],
        walkTo: vec3(1.65, 0, 1.35),
      }),
      glbProp({
        id: 'decor_moving_box',
        touchAreaId: null,
        itemId: null,
        modelId: 'prop_moving_box',
        position: vec3(-2.42, 0, 1.9),
        targetHeight: 0.65,
        size: [0.7, 0.65, 0.7],
        walkTo: null,
      }),
    ],
    [],
    2200,
    9,
  );
}

export function buildHomeKitchenScene(layout?: TownRoomLayout): TownSceneDescriptor {
  const spawn = layoutPointToWorld(HOME_KITCHEN_FLOOR_SPACE, layout?.spots['spawn'] ?? { x: 108, y: 310 });

  return buildHomeSceneEnvelope(
    'home_kitchen',
    layout,
    HOME_KITCHEN_FLOOR_SPACE,
    {
      kind: 'home',
      halfW: 3.0,
      halfD: 2.6,
      wallHeight: 2.65,
      floorMaterial: 'home_kitchen_tile',
      wallMaterial: 'interior_plaster',
      trimMaterial: 'mahogany',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'warm_interior_day',
      hasWestWall: true,
      hasEastWall: true,
      hasNorthWall: true,
    },
    spawn,
    { minX: -3.0, maxX: 3.0, minZ: -2.6, maxZ: 2.6 },
    {
      fridge: vec3(-1.55, 0, -1.35),
      stove: vec3(-0.27, 0, -1.35),
      sink: vec3(0.85, 0, -1.35),
      trash: vec3(1.75, 0, 1.2),
      door_living: vec3(0, 0, 2.22),
    },
    [
      { id: 'prop_fridge', minX: -2.62, maxX: -1.82, minZ: -2.56, maxZ: -1.68 },
      { id: 'counter_l', minX: -1.74, maxX: -0.78, minZ: -2.58, maxZ: -1.68 },
      { id: 'prop_stove', minX: -0.7, maxX: 0.16, minZ: -2.58, maxZ: -1.68 },
      { id: 'counter_r', minX: 0.24, maxX: 2.66, minZ: -2.58, maxZ: -1.68 },
      { id: 'prop_trash_bin', minX: 2.18, maxX: 2.82, minZ: 1.05, maxZ: 1.65 },
    ],
    [
      {
        id: 'door_to_living',
        targetKind: 'room',
        targetRoomId: 'home_living',
        direction: 'south',
        labelKey: 'sign_home',
        position: vec3(0, 0, 2.55),
        rotationY: 0,
        walkTo: vec3(0, 0, 2.22),
        arrival: vec3(0, 0, 1.95),
        hitBox: box3(-0.62, 0, 2.32, 0.62, 2.15, 2.62),
        isFrontThreshold: true,
      },
    ],
    [
      glbProp({
        id: 'ta_kitchen_fridge',
        touchAreaId: 'ta_kitchen_fridge',
        itemId: 'item_fridge',
        modelId: 'prop_fridge',
        position: vec3(-2.22, 0, -2.12),
        targetHeight: 1.75,
        size: [0.8, 1.75, 0.88],
        walkTo: vec3(-1.55, 0, -1.35),
      }),
      glbProp({
        id: 'ta_kitchen_bread',
        touchAreaId: 'ta_kitchen_bread',
        itemId: 'item_bread',
        modelId: 'prop_bread',
        position: vec3(-1.5, 0.9, -2.14),
        targetMaxDim: 0.3,
        surfaceGroup: 'home_counter_l',
        size: [0.28, 0.14, 0.2],
        walkTo: vec3(-1.48, 0, -1.35),
      }),
      glbProp({
        id: 'ta_kitchen_coffee',
        touchAreaId: 'ta_kitchen_coffee',
        itemId: 'item_coffee',
        modelId: 'prop_coffee_bag',
        position: vec3(-0.98, 0.9, -2.14),
        targetHeight: 0.28,
        surfaceGroup: 'home_counter_l',
        size: [0.2, 0.28, 0.18],
        walkTo: vec3(-0.98, 0, -1.35),
      }),
      glbProp({
        id: 'ta_kitchen_stove',
        touchAreaId: 'ta_kitchen_stove',
        itemId: 'item_stove',
        modelId: 'prop_stove',
        position: vec3(-0.27, 0, -2.13),
        targetHeight: 0.92,
        size: [0.86, 0.92, 0.9],
        walkTo: vec3(-0.27, 0, -1.35),
      }),
      glbProp({
        id: 'decor_cooking_pot',
        touchAreaId: null,
        itemId: 'item_pot',
        modelId: 'prop_cooking_pot',
        position: vec3(-0.27, 0.92, -2.18),
        targetMaxDim: 0.3,
        surfaceGroup: 'home_stove',
        size: [0.28, 0.22, 0.28],
        walkTo: null,
      }),
      archProp({
        id: 'ta_kitchen_sink',
        touchAreaId: 'ta_kitchen_sink',
        itemId: 'item_kitchen_sink',
        position: vec3(0.7, 0.9, -2.14),
        surfaceGroup: 'home_counter_r',
        hitBox: box3(0.38, 0.86, -2.4, 1.02, 1.24, -1.88),
        walkTo: vec3(0.7, 0, -1.35),
      }),
      archProp({
        id: 'ta_kitchen_drawer',
        touchAreaId: 'ta_kitchen_drawer',
        itemId: 'item_drawer',
        position: vec3(2.31, 0.44, -1.75),
        surfaceGroup: 'home_counter_r_front',
        hitBox: box3(2.0, 0.16, -1.86, 2.62, 0.72, -1.62),
        walkTo: vec3(2.31, 0, -1.35),
      }),
      glbProp({
        id: 'ta_kitchen_water',
        touchAreaId: 'ta_kitchen_water',
        itemId: 'item_water',
        modelId: 'prop_water_bottle',
        position: vec3(1.4, 0.88, -2.22),
        targetHeight: 0.26,
        surfaceGroup: 'home_counter_r',
        size: [0.16, 0.26, 0.16],
        walkTo: vec3(1.4, 0, -1.35),
      }),
      glbProp({
        id: 'ta_kitchen_trash',
        touchAreaId: 'ta_kitchen_trash',
        itemId: 'item_trash_can',
        modelId: 'prop_trash_bin',
        position: vec3(2.5, 0, 1.35),
        targetHeight: 0.54,
        size: [0.64, 0.54, 0.6],
        walkTo: vec3(1.75, 0, 1.2),
      }),
    ],
    [],
    2200,
    9,
  );
}

export function buildHomeDoorstepScene(layout?: TownRoomLayout): TownSceneDescriptor {
  const spawn = layoutPointToWorld(HOME_DOORSTEP_FLOOR_SPACE, layout?.spots['spawn'] ?? { x: 108, y: 250 });

  return buildHomeSceneEnvelope(
    'home_doorstep',
    layout,
    HOME_DOORSTEP_FLOOR_SPACE,
    {
      kind: 'outdoor',
      outdoorKind: 'plaza',
      halfW: 3.15,
      halfD: 2.75,
      wallHeight: 2.65,
      floorMaterial: 'sidewalk_stone',
      wallMaterial: 'ochre_stucco',
      trimMaterial: 'white_plaster',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'old_san_juan_day',
      hasNorthWall: true,
    },
    spawn,
    { minX: -3.15, maxX: 3.15, minZ: -2.75, maxZ: 2.75 },
    {
      duena: vec3(-0.9, 0, -1.8),
      vecino: vec3(1.95, 0, -0.95),
      vecina: vec3(1.45, 0, -0.45),
      balcony: vec3(0, 0, -1.6),
      mailbox: vec3(-1.8, 0, 1.85),
      carport: vec3(-0.55, 0, 0.25),
    },
    [
      { id: 'carport_pillar_nw', minX: -3.04, maxX: -2.6, minZ: -2.48, maxZ: -2.02 },
      { id: 'carport_car', minX: -2.74, maxX: -0.96, minZ: -0.74, maxZ: 1.04 },
      { id: 'doorstep_stairs', minX: 0.45, maxX: 1.65, minZ: -2.68, maxZ: -1.75 },
      { id: 'entry_ledge', minX: 1.76, maxX: 2.98, minZ: -2.68, maxZ: -1.88 },
      { id: 'doorstep_mailbox', minX: -2.84, maxX: -2.16, minZ: 1.56, maxZ: 2.14 },
    ],
    [
      {
        id: 'door_to_living',
        targetKind: 'room',
        targetRoomId: 'home_living',
        direction: 'north',
        labelKey: 'sign_home',
        position: vec3(1.05, 0, -2.62),
        rotationY: 0,
        walkTo: vec3(1.05, 0, -1.42),
        arrival: vec3(1.05, 0, -1.42),
        hitBox: box3(0.62, 0.42, -2.76, 1.48, 2.04, -2.42),
        touchAreaId: 'ta_doorstep_hallway',
        itemId: 'item_hallway',
      },
      {
        id: 'exit_to_town_map',
        targetKind: 'townMap',
        targetRoomId: null,
        direction: 'exit',
        labelKey: null,
        position: vec3(0, 0, 2.58),
        rotationY: 0,
        walkTo: vec3(0, 0, 2.4),
        arrival: vec3(0, 0, 2.2),
        hitBox: box3(-0.92, 0, 2.38, 0.92, 0.28, 2.76),
        isFrontThreshold: true,
      },
    ],
    [
      archProp({
        id: 'ta_doorstep_balcony',
        touchAreaId: 'ta_doorstep_balcony',
        itemId: 'item_balcony',
        position: vec3(0.95, 2.42, -2.48),
        surfaceGroup: 'doorstep_upper_facade',
        hitBox: box3(-0.65, 2.12, -2.74, 2.55, 2.75, -2.24),
        walkTo: vec3(0, 0, -1.6),
      }),
      archProp({
        id: 'ta_doorstep_carport',
        touchAreaId: 'ta_doorstep_carport',
        itemId: 'item_carport',
        position: vec3(-2.2, 1.2, -1.96),
        surfaceGroup: 'doorstep_carport_roof',
        hitBox: box3(-3.05, 0.4, -2.48, -1.35, 2.14, -1.52),
        walkTo: vec3(-1.4, 0, -1.25),
      }),
      glbProp({
        id: 'ta_doorstep_car',
        touchAreaId: 'ta_doorstep_car',
        itemId: 'item_car',
        modelId: 'veh_car_sedan',
        position: vec3(-1.85, 0, 0.15),
        targetMaxDim: 1.78,
        size: [1.58, 1.24, 1.66],
        walkTo: vec3(-0.55, 0, 0.25),
      }),
      archProp({
        id: 'ta_doorstep_stairs',
        touchAreaId: 'ta_doorstep_stairs',
        itemId: 'item_stairs',
        position: vec3(1.05, 0.19, -2.05),
        hitBox: box3(0.48, 0, -2.28, 1.62, 0.38, -1.8),
        walkTo: vec3(1.05, 0, -1.42),
      }),
      glbProp({
        id: 'ta_doorstep_bill',
        touchAreaId: 'ta_doorstep_bill',
        itemId: 'item_utility_bill',
        modelId: 'prop_bills_mail',
        position: vec3(1.94, 0.72, -2.3),
        targetMaxDim: 0.28,
        surfaceGroup: 'entry_ledge',
        size: [0.22, 0.16, 0.22],
        walkTo: vec3(1.94, 0, -1.52),
      }),
      glbProp({
        id: 'ta_doorstep_phone',
        touchAreaId: 'ta_doorstep_phone',
        itemId: 'item_cell_phone',
        modelId: 'prop_phone',
        position: vec3(2.38, 0.72, -2.3),
        targetMaxDim: 0.24,
        surfaceGroup: 'entry_ledge',
        size: [0.18, 0.14, 0.18],
        walkTo: vec3(2.38, 0, -1.52),
      }),
      glbProp({
        id: 'ta_doorstep_key',
        touchAreaId: 'ta_doorstep_key',
        itemId: 'item_key',
        modelId: 'prop_keys',
        position: vec3(2.82, 0.72, -2.3),
        targetMaxDim: 0.22,
        surfaceGroup: 'entry_ledge',
        size: [0.18, 0.12, 0.18],
        walkTo: vec3(2.82, 0, -1.52),
      }),
    ],
    [],
    2400,
    10,
  );
}

export const HOME_ROOM_IDS = ['home_living', 'home_kitchen', 'home_doorstep'] as const;

export function buildHomeRoomScene(
  roomId: string,
  layout?: TownRoomLayout,
): TownSceneDescriptor | null {
  switch (roomId) {
    case 'home_living':
      return buildHomeLivingScene(layout);
    case 'home_kitchen':
      return buildHomeKitchenScene(layout);
    case 'home_doorstep':
      return buildHomeDoorstepScene(layout);
    default:
      return null;
  }
}
