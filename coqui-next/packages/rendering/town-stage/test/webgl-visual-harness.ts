import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownStageEvent,
  type TownStageSnapshot,
  type TownStageTarget,
} from '@coqui/contracts';
import * as THREE from 'three';
import {
  type StageBudgetStats,
  type StageCameraState,
  type StageMobileGuardrails,
  type StageSceneDescriptor,
  type StageScenePropPlacement,
  type StageVec3,
  ThreeTownStage,
  worldPointToLayout,
} from '../src/index.ts';

export type VisualRoomId =
  | 'family_house_front'
  | 'family_house_living'
  | 'family_house_kitchen'
  | 'family_house_bedroom'
  | 'family_house_bathroom'
  | 'family_house_patio';

export interface RenderRoomOptions {
  readonly abuelaAtWindow?: boolean;
  readonly shuttersOpen?: boolean;
  readonly cameraPreset?: 'hero' | 'window';
}

export interface RoomRenderResult {
  readonly roomId: VisualRoomId;
  readonly stats: StageBudgetStats;
  readonly picks: Readonly<Record<string, TownStageTarget | null>>;
  readonly northWallScreenBand: {
    readonly minX: number;
    readonly minY: number;
    readonly maxX: number;
    readonly maxY: number;
  } | null;
}

export interface TownStageVisualHarness {
  renderRoom(roomId: VisualRoomId, options?: RenderRoomOptions): Promise<RoomRenderResult>;
  cameraState(): StageCameraState | undefined;
  setShuttersOpen(open: boolean): void;
  dispose(): void;
}

declare global {
  interface Window {
    townStageVisualHarness?: TownStageVisualHarness;
  }
}

function box3(
  minX: number,
  minY: number,
  minZ: number,
  maxX: number,
  maxY: number,
  maxZ: number,
) {
  return { minX, minY, minZ, maxX, maxY, maxZ };
}

function box3FromCenter(cx: number, minY: number, cz: number, w: number, h: number, d: number) {
  return {
    minX: cx - w * 0.5,
    minY,
    minZ: cz - d * 0.5,
    maxX: cx + w * 0.5,
    maxY: minY + h,
    maxZ: cz + d * 0.5,
  };
}

function archProp(
  id: string,
  touchAreaId: string | null,
  itemId: string | null,
  position: StageVec3,
  hitBox: ReturnType<typeof box3>,
  surfaceGroup?: string,
): StageScenePropPlacement {
  return {
    id,
    touchAreaId,
    itemId,
    modelId: null,
    displayKind: 'architecture',
    position,
    rotationY: 0,
    ...(surfaceGroup ? { surfaceGroup } : {}),
    bounds3d: hitBox,
    hitBox,
    walkTo: null,
    faceTarget: position,
    interactive: touchAreaId !== null,
  };
}

function glbProp(
  id: string,
  touchAreaId: string | null,
  itemId: string | null,
  modelId: string,
  position: StageVec3,
  size: readonly [number, number, number],
  surfaceGroup?: string,
  opts?: {
    readonly rotationY?: number;
    readonly targetHeight?: number;
    readonly targetMaxDim?: number;
  },
): StageScenePropPlacement {
  const [w, h, d] = size;
  const hitBox = box3FromCenter(position.x, position.y, position.z, w, h, d);
  return {
    id,
    touchAreaId,
    itemId,
    modelId,
    displayKind: 'glb',
    position,
    rotationY: opts?.rotationY ?? 0,
    ...(opts?.targetHeight !== undefined ? { targetHeight: opts.targetHeight } : {}),
    ...(opts?.targetMaxDim !== undefined ? { targetMaxDim: opts.targetMaxDim } : {}),
    ...(surfaceGroup ? { surfaceGroup } : {}),
    bounds3d: hitBox,
    hitBox,
    walkTo: null,
    faceTarget: { x: position.x, y: position.y + h * 0.5, z: position.z },
    interactive: touchAreaId !== null,
  };
}

function makeFloorSpace(halfW: number, halfD: number) {
  return {
    minLx: 20,
    maxLx: 196,
    minLy: 194,
    maxLy: 368,
    minWx: -halfW,
    maxWx: halfW,
    minWz: -halfD,
    maxWz: halfD,
  };
}

const DEFAULT_GUARDRAILS: StageMobileGuardrails = {
  maxDevicePixelRatio: 1.5,
  shadowMapEnabled: false,
  floatPmremEnabled: false,
  maxConcurrentGlbs: 4,
  maxVisibleTriangles: 45_000,
  maxTextureEdge: 512,
  maxDrawCalls: 55,
};

function makeDescriptor(roomId: VisualRoomId): StageSceneDescriptor {
  const baseCamera = {
    position: { x: 0, y: 6.2, z: 8.2 },
    target: { x: 0, y: 0.7, z: -0.4 },
    fov: 45,
    supportsCornerTurn: false,
  };

  if (roomId === 'family_house_front') {
    const PORCH_Y = 0.16;
    const FACADE_Z = -2.0;
    const bistroX = 2.28;
    const bistroZ = -1.3;
    const tableTopY = PORCH_Y + 0.68;
    const floorSpace = makeFloorSpace(3.6, 3.15);
    return {
      schemaVersion: 1,
      id: roomId,
      buildingId: 'family_house',
      level: 'a1',
      sourceKind: 'house_spike',
      floorSpace,
      shell: {
        kind: 'outdoor',
        outdoorKind: 'plaza',
        halfW: 3.6,
        halfD: 3.15,
        wallHeight: 3.67,
        floorMaterial: 'adoquines_street',
        floorAccentMaterial: 'porch_tile',
        wallMaterial: 'ochre_stucco',
        wallBaseMaterial: 'navy_zocalo',
        trimMaterial: 'white_plaster',
        plinthMaterial: 'plinth_stone',
        atmosphere: 'old_san_juan_golden_hour',
        hasNorthWall: true,
        windows: [
          {
            id: 'front_window_alcove',
            wall: 'north',
            position: { x: -2.11, y: 1.86, z: FACADE_Z + 0.15 },
            width: 1.28,
            height: 1.32,
            hasShutters: true,
            touchAreaId: 'ta_fh_front_window',
          },
        ],
      },
      spawn: { x: 0, y: 0, z: 2.68 },
      walkBounds: { minX: -2.95, maxX: 2.95, minZ: -1.52, maxZ: 3.15 },
      elevationZones: [
        {
          id: 'front_porch_deck',
          minX: -3.6,
          maxX: 3.6,
          minZ: -2.0,
          maxZ: 0.18,
          y: PORCH_Y,
          rampSouthToY: 0,
          rampMinZ: 0.18,
          rampMaxZ: 0.58,
        },
      ],
      spots: {},
      obstacles: [],
      doorways: [
        {
          id: 'door_to_living',
          targetKind: 'room',
          targetRoomId: 'family_house_living',
          direction: 'north',
          labelKey: 'sign_family_living',
          position: { x: 0, y: PORCH_Y, z: FACADE_Z },
          rotationY: 0,
          walkTo: { x: 0, y: PORCH_Y, z: -1.16 },
          arrival: { x: 0, y: PORCH_Y, z: -1.16 },
          hitBox: box3(-0.63, PORCH_Y, -2.14, 0.63, PORCH_Y + 2.28, -1.42),
          touchAreaId: 'ta_fh_front_door',
          itemId: 'item_door',
        },
        {
          id: 'exit_to_town_map',
          targetKind: 'townMap',
          targetRoomId: null,
          direction: 'exit',
          labelKey: null,
          position: { x: 0, y: 0, z: 3.05 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.85 },
          arrival: { x: 0, y: 0, z: 2.68 },
          hitBox: box3(-0.9, 0, 2.75, 0.9, 0.35, 3.25),
          isFrontThreshold: true,
        },
      ],
      props: [
        archProp(
          'front_house_facade',
          'ta_fh_front_house',
          'item_house',
          { x: 0, y: 3.11, z: FACADE_Z },
          box3(-3.6, 2.54, -2.18, 3.6, 3.68, -1.84),
        ),
        archProp(
          'front_window',
          'ta_fh_front_window',
          'item_window',
          { x: -2.11, y: 1.86, z: FACADE_Z + 0.22 },
          box3(-2.75, 1.2, FACADE_Z - 0.04, -1.47, 2.52, FACADE_Z + 0.48),
        ),
        glbProp('front_bistro_table', null, null, 'prop_dining_table', { x: bistroX, y: PORCH_Y, z: bistroZ }, [0.76, 0.68, 0.76]),
        archProp(
          'front_drinking_glass',
          'ta_fh_front_drinking_glass',
          'item_drinking_glass',
          { x: bistroX + 0.18, y: tableTopY, z: bistroZ + 0.18 },
          box3FromCenter(bistroX + 0.18, tableTopY, bistroZ + 0.18, 0.14, 0.2, 0.14),
          'front_bistro_table',
        ),
        glbProp('front_chair_1', 'ta_fh_front_chair', 'item_chair', 'prop_bistro_chair', { x: 1.46, y: PORCH_Y, z: bistroZ }, [0.56, 0.82, 0.56]),
        glbProp('decor_front_coqui', null, 'item_coqui', 'ani_coqui', { x: -1.55, y: PORCH_Y + 0.86, z: 0.06 }, [0.24, 0.19, 0.24]),
        glbProp('decor_front_dog', null, 'item_dog', 'ani_dog', { x: 1.58, y: 0, z: 1.62 }, [0.62, 0.56, 0.62]),
      ],
      npcs: [
        {
          id: 'abuela',
          npcId: 'abuela',
          bodyModelId: 'body_cardigan_walking',
          hairModelId: 'hair_bun',
          hairTokenId: 'hair_silver',
          position: { x: -2.11, y: PORCH_Y, z: -2.25 },
          rotationY: 0,
          walkTo: { x: -2.11, y: PORCH_Y, z: -1.12 },
          spotId: 'abuela_window_a1',
          interactive: true,
        },
      ],
      signAnchors: [],
      dynamicOverlays: [],
      camera: baseCamera,
      guardrails: DEFAULT_GUARDRAILS,
      estimatedArchitectureTriangles: 3400,
      estimatedArchitectureDrawCalls: 12,
    };
  }

  if (roomId === 'family_house_living') {
    const floorSpace = makeFloorSpace(4.2, 3.6);
    return {
      schemaVersion: 1,
      id: roomId,
      buildingId: 'family_house',
      level: 'a1',
      sourceKind: 'house_spike',
      floorSpace,
      shell: {
        kind: 'home',
        halfW: 4.2,
        halfD: 3.6,
        wallHeight: 3.05,
        floorMaterial: 'terracotta_tile',
        wallMaterial: 'interior_plaster',
        trimMaterial: 'mahogany',
        plinthMaterial: 'plinth_stone',
        atmosphere: 'warm_interior_day',
        hasWestWall: true,
        hasEastWall: true,
        hasNorthWall: true,
        windows: [
          {
            id: 'back_window',
            wall: 'north',
            position: { x: -2.25, y: 1.82, z: -3.57 },
            width: 1.32,
            height: 1.38,
            hasShutters: true,
          },
        ],
      },
      spawn: { x: 0, y: 0, z: 2.15 },
      walkBounds: { minX: -3.7, maxX: 3.7, minZ: -3.05, maxZ: 3.05 },
      elevationZones: [],
      spots: {},
      obstacles: [],
      doorways: [
        {
          id: 'door_to_patio',
          targetKind: 'room',
          targetRoomId: 'family_house_patio',
          direction: 'north',
          labelKey: 'sign_family_patio',
          position: { x: 2.75, y: 0, z: -3.56 },
          rotationY: 0,
          walkTo: { x: 2.75, y: 0, z: -2.68 },
          arrival: { x: 2.75, y: 0, z: -2.45 },
          hitBox: box3FromCenter(2.75, 0, -3.38, 1.35, 2.65, 0.85),
        },
        {
          id: 'door_to_kitchen',
          targetKind: 'room',
          targetRoomId: 'family_house_kitchen',
          direction: 'west',
          labelKey: 'sign_family_kitchen',
          position: { x: -4.16, y: 0, z: -0.35 },
          rotationY: Math.PI * 0.5,
          walkTo: { x: -3.28, y: 0, z: -0.35 },
          arrival: { x: -3.05, y: 0, z: -0.35 },
          hitBox: box3FromCenter(-3.98, 0, -0.35, 0.85, 2.65, 1.35),
        },
        {
          id: 'door_to_bedroom',
          targetKind: 'room',
          targetRoomId: 'family_house_bedroom',
          direction: 'east',
          labelKey: 'sign_family_bedroom',
          position: { x: 4.16, y: 0, z: -1.25 },
          rotationY: -Math.PI * 0.5,
          walkTo: { x: 3.28, y: 0, z: -1.25 },
          arrival: { x: 3.05, y: 0, z: -1.25 },
          hitBox: box3FromCenter(3.98, 0, -1.25, 0.85, 2.65, 1.35),
        },
        {
          id: 'door_to_bathroom',
          targetKind: 'room',
          targetRoomId: 'family_house_bathroom',
          direction: 'east',
          labelKey: 'sign_family_bathroom',
          position: { x: 4.16, y: 0, z: 1.45 },
          rotationY: -Math.PI * 0.5,
          walkTo: { x: 3.28, y: 0, z: 1.45 },
          arrival: { x: 3.05, y: 0, z: 1.45 },
          hitBox: box3FromCenter(3.98, 0, 1.45, 0.85, 2.65, 1.35),
        },
        {
          id: 'door_to_front',
          targetKind: 'room',
          targetRoomId: 'family_house_front',
          direction: 'south',
          labelKey: 'sign_family_front',
          position: { x: 0, y: 0, z: 3.45 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.65 },
          arrival: { x: 0, y: 0, z: 2.15 },
          hitBox: box3FromCenter(0, 0, 3.27, 1.45, 0.35, 0.95),
          isFrontThreshold: true,
        },
      ],
      props: [
        glbProp('living_sofa_prop', 'ta_fh_living_sofa', 'item_sofa', 'prop_sofa', { x: -1.3, y: 0, z: -2.18 }, [2.25, 1.05, 1.15]),
        archProp('living_dinner_plate', 'ta_fh_living_dinner', 'item_dinner', { x: -3.74, y: 0.765, z: 0.76 }, box3FromCenter(-3.74, 0.765, 0.76, 0.26, 0.18, 0.26), 'living_console'),
        archProp('living_portrait_brother', 'ta_fh_living_brother', 'item_brother', { x: -0.88, y: 1.9, z: -3.52 }, box3FromCenter(-0.88, 1.65, -3.52, 0.44, 0.5, 0.12), 'living_north_wall'),
        archProp('living_portrait_family', 'ta_fh_living_family', 'item_family', { x: 0.78, y: 1.9, z: -3.52 }, box3FromCenter(0.78, 1.65, -3.52, 0.52, 0.5, 0.12), 'living_north_wall'),
        archProp('living_television', 'ta_fh_living_television', 'item_television', { x: 1.48, y: 1.67, z: -3.52 }, box3FromCenter(1.48, 1.34, -3.52, 0.6, 0.66, 0.16), 'living_north_wall'),
        archProp('living_side_table_support', null, null, { x: -3.05, y: 0, z: -2.35 }, box3(-3.39, 0, -2.69, -2.71, 0.58, -2.01)),
        archProp('living_console_table_support', null, null, { x: -3.76, y: 0, z: 0.98 }, box3(-4.02, 0, 0.56, -3.5, 0.765, 1.4)),
      ],
      npcs: [],
      signAnchors: [],
      dynamicOverlays: [],
      camera: baseCamera,
      guardrails: DEFAULT_GUARDRAILS,
      estimatedArchitectureTriangles: 2672,
      estimatedArchitectureDrawCalls: 13,
    };
  }

  if (roomId === 'family_house_kitchen') {
    const COUNTER_Y = 0.88;
    const floorSpace = makeFloorSpace(4.0, 3.5);
    return {
      schemaVersion: 1,
      id: roomId,
      buildingId: 'family_house',
      level: 'a1',
      sourceKind: 'house_spike',
      floorSpace,
      shell: {
        kind: 'home',
        halfW: 4.0,
        halfD: 3.5,
        wallHeight: 3.05,
        floorMaterial: 'terracotta_tile',
        wallMaterial: 'interior_plaster',
        trimMaterial: 'mahogany',
        plinthMaterial: 'plinth_stone',
        atmosphere: 'warm_interior_day',
        hasWestWall: true,
        hasEastWall: true,
        hasNorthWall: true,
        windows: [
          {
            id: 'back_window',
            wall: 'north',
            position: { x: 1.85, y: 1.82, z: -3.47 },
            width: 1.32,
            height: 1.38,
            hasShutters: true,
          },
        ],
      },
      spawn: { x: 0, y: 0, z: 2.2 },
      walkBounds: { minX: -3.5, maxX: 3.5, minZ: -3.0, maxZ: 2.95 },
      elevationZones: [],
      spots: {},
      obstacles: [],
      doorways: [
        {
          id: 'door_to_living',
          targetKind: 'room',
          targetRoomId: 'family_house_living',
          direction: 'south',
          labelKey: 'sign_family_living',
          position: { x: 0, y: 0, z: 3.35 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.55 },
          arrival: { x: 0, y: 0, z: 2.2 },
          hitBox: box3FromCenter(0, 0, 3.17, 1.45, 0.35, 0.95),
          isFrontThreshold: true,
        },
      ],
      props: [
        archProp('kitchen_counter_area', 'ta_fh_kitchen_kitchen', 'item_kitchen', { x: 0.45, y: 0.9, z: -3.02 }, box3(0.11, COUNTER_Y, -3.25, 0.79, 1.2, -2.79)),
        archProp('kitchen_counter_main_support', null, null, { x: 1.42, y: 0, z: -3.02 }, box3(-0.44, 0, -3.46, 3.28, COUNTER_Y, -2.58)),
        glbProp('kitchen_fridge_prop', 'ta_fh_kitchen_fridge', 'item_fridge', 'prop_fridge', { x: -3.38, y: 0, z: -2.96 }, [0.9, 1.92, 0.9]),
        glbProp('decor_kitchen_stove', null, 'item_stove', 'prop_stove', { x: -1.38, y: 0, z: -3.0 }, [0.9, 0.92, 0.9]),
        glbProp('kitchen_dining_table', null, 'item_table', 'prop_dining_table', { x: 1.65, y: 0, z: 0.25 }, [1.35, 0.94, 1.35], undefined, { targetMaxDim: 1.35 }),
        glbProp('decor_kitchen_chair_1', null, 'item_chair', 'prop_bistro_chair', { x: 0.65, y: 0, z: 0.25 }, [0.5, 0.84, 0.5], undefined, { rotationY: Math.PI * 0.5, targetHeight: 0.84 }),
        glbProp('decor_kitchen_chair_2', null, 'item_chair', 'prop_bistro_chair', { x: 2.65, y: 0, z: 0.25 }, [0.5, 0.84, 0.5], undefined, { rotationY: -Math.PI * 0.5, targetHeight: 0.84 }),
        glbProp('kitchen_apple', 'ta_fh_kitchen_apple', 'item_apple', 'prop_apple', { x: 1.68, y: COUNTER_Y, z: -2.84 }, [0.16, 0.16, 0.16], 'kitchen_counter_main'),
        glbProp('kitchen_bread', 'ta_fh_kitchen_bread', 'item_bread', 'prop_bread', { x: 1.65, y: 0.94, z: 0.02 }, [0.28, 0.14, 0.2], 'kitchen_dining_table'),
      ],
      npcs: [],
      signAnchors: [],
      dynamicOverlays: [],
      camera: baseCamera,
      guardrails: DEFAULT_GUARDRAILS,
      estimatedArchitectureTriangles: 3048,
      estimatedArchitectureDrawCalls: 13,
    };
  }

  if (roomId === 'family_house_bedroom') {
    const floorSpace = makeFloorSpace(3.8, 3.3);
    return {
      schemaVersion: 1,
      id: roomId,
      buildingId: 'family_house',
      level: 'a1',
      sourceKind: 'house_spike',
      floorSpace,
      shell: {
        kind: 'home',
        halfW: 3.8,
        halfD: 3.3,
        wallHeight: 3.0,
        floorMaterial: 'terracotta_tile',
        wallMaterial: 'bedroom_plaster',
        trimMaterial: 'mahogany',
        plinthMaterial: 'plinth_stone',
        atmosphere: 'warm_interior_day',
        hasWestWall: true,
        hasEastWall: true,
        hasNorthWall: true,
        windows: [
          {
            id: 'back_window',
            wall: 'north',
            position: { x: 1.65, y: 1.82, z: -3.27 },
            width: 1.32,
            height: 1.38,
            hasShutters: true,
          },
        ],
      },
      spawn: { x: 0, y: 0, z: 2.05 },
      walkBounds: { minX: -3.25, maxX: 3.25, minZ: -2.75, maxZ: 2.75 },
      elevationZones: [],
      spots: {},
      obstacles: [],
      doorways: [
        {
          id: 'door_to_living',
          targetKind: 'room',
          targetRoomId: 'family_house_living',
          direction: 'south',
          labelKey: 'sign_family_living',
          position: { x: 0, y: 0, z: 3.15 },
          rotationY: 0,
          walkTo: { x: 0, y: 0, z: 2.38 },
          arrival: { x: 0, y: 0, z: 2.05 },
          hitBox: box3FromCenter(0, 0, 2.97, 1.45, 0.35, 0.95),
          isFrontThreshold: true,
        },
      ],
      props: [
        archProp('bedroom_room_space', 'ta_fh_bedroom_bedroom', 'item_bedroom', { x: 0.25, y: 0.02, z: 0.35 }, box3(-1.3, 0.0, -0.75, 1.8, 0.14, 1.45)),
        glbProp('bedroom_bed_prop', 'ta_fh_bedroom_bed', 'item_bed', 'prop_bed', { x: -1.55, y: 0, z: -1.85 }, [1.5, 0.94, 2.25]),
        archProp('bedroom_afternoon_window', 'ta_fh_bedroom_afternoon', 'item_afternoon', { x: 1.65, y: 1.82, z: -3.27 }, box3FromCenter(1.65, 1.13, -3.27, 1.32, 1.38, 0.16), 'bedroom_north_wall'),
        archProp('bedroom_night_painting', 'ta_fh_bedroom_night', 'item_night', { x: -1.55, y: 1.95, z: -3.26 }, box3FromCenter(-1.55, 1.56, -3.26, 1.06, 0.78, 0.12), 'bedroom_north_wall'),
        archProp('bedroom_nightstand_table', null, null, { x: 0.18, y: 0, z: -2.62 }, box3(-0.18, 0, -2.94, 0.54, 0.6, -2.3)),
        glbProp('bedroom_lamp', null, 'item_lamp', 'prop_desk_lamp', { x: 0.02, y: 0.6, z: -2.66 }, [0.36, 0.46, 0.22], 'bedroom_nightstand', { targetHeight: 0.46 }),
        glbProp('bedroom_clothes_prop', null, 'item_clothes', 'prop_clothes_rack', { x: 2.55, y: 0, z: -1.65 }, [1.48, 1.4, 1.03], undefined, { rotationY: -0.35, targetHeight: 1.4 }),
      ],
      npcs: [],
      signAnchors: [],
      dynamicOverlays: [],
      camera: baseCamera,
      guardrails: DEFAULT_GUARDRAILS,
      estimatedArchitectureTriangles: 2248,
      estimatedArchitectureDrawCalls: 11,
    };
  }

  if (roomId === 'family_house_bathroom') {
    const floorSpace = makeFloorSpace(3.6, 3.2);
    const V_X = 0.85;
    const V_Z = -2.62;
    const V_Y = 0.86;
    return {
    schemaVersion: 1,
    id: roomId,
    buildingId: 'family_house',
    level: 'a1',
    sourceKind: 'house_spike',
    floorSpace,
    shell: {
      kind: 'home',
      halfW: 3.6,
      halfD: 3.2,
      wallHeight: 3.0,
      floorMaterial: 'bath_mosaic_floor',
      wallMaterial: 'bath_wet_wall',
      trimMaterial: 'mahogany',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'cool_bath_interior',
      hasWestWall: true,
      hasEastWall: true,
      hasNorthWall: true,
      windows: [
        {
          id: 'bath_west_window',
          wall: 'west',
          position: { x: -3.56, y: 2.08, z: 0.15 },
          width: 1.38,
          height: 0.92,
          hasShutters: true,
        },
      ],
    },
    spawn: { x: 0, y: 0, z: 1.98 },
    walkBounds: { minX: -3.05, maxX: 3.05, minZ: -2.65, maxZ: 2.65 },
    elevationZones: [],
    spots: {},
    obstacles: [],
    doorways: [
      {
        id: 'door_to_living',
        targetKind: 'room',
        targetRoomId: 'family_house_living',
        direction: 'south',
        labelKey: 'sign_family_living',
        position: { x: 0, y: 0, z: 3.05 },
        rotationY: 0,
        walkTo: { x: 0, y: 0, z: 2.28 },
        arrival: { x: 0, y: 0, z: 1.98 },
        hitBox: box3FromCenter(0, 0, 2.87, 1.45, 0.35, 0.95),
        isFrontThreshold: true,
      },
    ],
    props: [
      archProp('bath_room_space', 'ta_fh_bathroom_bathroom', 'item_bathroom', { x: -2.05, y: 0.01, z: -0.42 }, box3FromCenter(-2.05, 0.0, -0.42, 1.15, 0.1, 0.72)),
      archProp('bath_comb', 'ta_fh_bathroom_comb', 'item_comb', { x: V_X + 0.28, y: V_Y, z: V_Z + 0.08 }, box3FromCenter(V_X + 0.28, V_Y, V_Z + 0.08, 0.2, 0.12, 0.18), 'bath_vanity'),
      archProp('bath_vanity_cabinet', null, null, { x: V_X, y: 0, z: V_Z }, box3(V_X - 0.82, 0, V_Z - 0.39, V_X + 0.82, V_Y, V_Z + 0.39)),
      archProp('bath_wet_platform_counter', null, null, { x: -2.35, y: 0, z: -2.05 }, box3(-3.24, 0, -2.96, -1.46, 0.15, -1.14)),
    ],
    npcs: [],
    signAnchors: [],
    dynamicOverlays: [],
    camera: baseCamera,
    guardrails: DEFAULT_GUARDRAILS,
    estimatedArchitectureTriangles: 2648,
    estimatedArchitectureDrawCalls: 13,
  };
  }

  // family_house_patio
  const patioSpace = makeFloorSpace(4.2, 3.6);
  return {
    schemaVersion: 1,
    id: 'family_house_patio',
    buildingId: 'family_house',
    level: 'a1',
    sourceKind: 'house_spike',
    floorSpace: patioSpace,
    shell: {
      kind: 'outdoor',
      outdoorKind: 'plaza',
      halfW: 4.2,
      halfD: 3.6,
      wallHeight: 2.75,
      floorMaterial: 'patio_coral_pavers',
      wallMaterial: 'patio_stucco',
      trimMaterial: 'cream_trim',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'courtyard_sunlight',
      hasNorthWall: true,
      hasWestWall: true,
      hasEastWall: true,
    },
    spawn: { x: 0, y: 0, z: 2.2 },
    walkBounds: { minX: -3.7, maxX: 3.7, minZ: -3.1, maxZ: 3.1 },
    elevationZones: [],
    spots: {},
    obstacles: [],
    doorways: [
      {
        id: 'door_to_living',
        targetKind: 'room',
        targetRoomId: 'family_house_living',
        direction: 'south',
        labelKey: 'sign_family_living',
        position: { x: 0, y: 0, z: 3.45 },
        rotationY: 0,
        walkTo: { x: 0, y: 0, z: 2.6 },
        arrival: { x: 0, y: 0, z: 2.2 },
        hitBox: box3FromCenter(0, 0, 3.25, 1.45, 0.35, 0.95),
        isFrontThreshold: true,
      },
    ],
    props: [
      glbProp('patio_tree_prop', 'ta_fh_patio_tree', 'item_tree', 'ext_tree_shade', { x: -2.65, y: 0, z: -2.05 }, [1.5, 3.35, 1.4]),
      glbProp('patio_flower_prop', 'ta_fh_patio_flower', 'item_flower', 'prop_houseplant', { x: -0.55, y: 0, z: -2.55 }, [0.79, 0.92, 0.75]),
      glbProp('decor_patio_bench', null, null, 'ext_park_bench', { x: 1.55, y: 0, z: -2.35 }, [1.6, 0.9, 0.7]),
      archProp('patio_ball_big', 'ta_fh_patio_ball', 'item_ball', { x: -0.25, y: 0, z: 0.25 }, box3FromCenter(-0.25, 0, 0.25, 0.56, 0.56, 0.56)),
    ],
    npcs: [],
    signAnchors: [],
    dynamicOverlays: [],
    camera: baseCamera,
    guardrails: DEFAULT_GUARDRAILS,
    estimatedArchitectureTriangles: 2248,
    estimatedArchitectureDrawCalls: 12,
  };
}

const DESCRIPTORS: Readonly<Record<VisualRoomId, StageSceneDescriptor>> = {
  family_house_front: makeDescriptor('family_house_front'),
  family_house_living: makeDescriptor('family_house_living'),
  family_house_kitchen: makeDescriptor('family_house_kitchen'),
  family_house_bedroom: makeDescriptor('family_house_bedroom'),
  family_house_bathroom: makeDescriptor('family_house_bathroom'),
  family_house_patio: makeDescriptor('family_house_patio'),
};

function snapshotForRoom(roomId: VisualRoomId): TownStageSnapshot {
  const desc = DESCRIPTORS[roomId];
  const playerPt = worldPointToLayout(desc.floorSpace, desc.spawn);
  return {
    version: 1,
    sceneId: roomId,
    buildingId: 'family_house',
    roomId,
    timeBlock: 'morning',
    actors: [
      {
        id: 'player',
        kind: 'player',
        position: playerPt,
        heading: 0,
        animation: 'idle',
        appearance: {
          sex: 'female',
          bodyId: 'body_kid_overalls_walking',
          skinToneId: 'skin_warm',
          hairId: 'hair_curly_afro',
          hairColorId: 'hair_dark_brown',
          primaryColorId: 'shirt_teal',
          accentColorId: 'accent_gold',
          gearIds: [],
        },
      },
    ],
    items: desc.props
      .filter((p) => p.touchAreaId !== null)
      .map((p) => ({
        id: p.touchAreaId as string,
        position: null,
        state: 'normal' as const,
      })),
    doorways: desc.doorways.map((d) => ({ id: d.id, open: false, highlighted: false })),
    camera: { mode: 'follow', actorId: 'player' },
    reducedMotion: true,
  };
}

function getStageMount(width: number, height: number): HTMLElement {
  const mount = document.getElementById('stage');
  if (!mount) throw new Error('Missing #stage mount');
  mount.replaceChildren();
  mount.style.width = `${String(width)}px`;
  mount.style.height = `${String(height)}px`;
  return mount;
}

function waitForFrames(count = 2): Promise<void> {
  return new Promise((resolve) => {
    let remaining = count;
    const step = (): void => {
      remaining -= 1;
      if (remaining <= 0) {
        resolve();
        return;
      }
      requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  });
}

function waitForReady(stage: ThreeTownStage, roomId: VisualRoomId): Promise<void> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      unsub();
      reject(new Error(`Timed out waiting for ready:${roomId}`));
    }, 30_000);
    const unsub = stage.subscribe((evt: TownStageEvent) => {
      if (evt.type === 'ready' && evt.sceneId === roomId) {
        clearTimeout(timer);
        unsub();
        resolve();
      } else if (evt.type === 'error' && evt.code === 'sceneMissing') {
        clearTimeout(timer);
        unsub();
        reject(new Error(`Scene missing: ${evt.detail}`));
      }
    });
  });
}

let activeStage: ThreeTownStage | null = null;

async function renderRoom(
  roomId: VisualRoomId,
  options: RenderRoomOptions = {},
): Promise<RoomRenderResult> {
  const params = new URLSearchParams(window.location.search);
  const qW = Number(params.get('w'));
  const qH = Number(params.get('h'));
  const viewport = {
    width: Number.isFinite(qW) && qW > 0 ? qW : 390,
    height: Number.isFinite(qH) && qH > 0 ? qH : 844,
    devicePixelRatio: 1,
  };
  const texturesBaseUrlParam = params.get('texturesBaseUrl');
  const texturesBaseUrl = texturesBaseUrlParam ? texturesBaseUrlParam : null;
  const modelsBaseUrl = params.get('modelsBaseUrl');
  const shadows = params.get('shadows') === '1';

  const baseSnapshot = snapshotForRoom(roomId);
  const desc = DESCRIPTORS[roomId];
  const snapshot: TownStageSnapshot =
    roomId === 'family_house_front' && options.abuelaAtWindow
      ? {
          ...baseSnapshot,
          timeBlock: 'afternoon',
          actors: [
            ...baseSnapshot.actors,
            {
              id: 'abuela',
              kind: 'npc',
              position: worldPointToLayout(desc.floorSpace, { x: -2.11, z: -2.25 }),
              heading: -Math.PI * 0.5,
              animation: 'wave',
              appearance: null,
            },
          ],
          camera:
            options.cameraPreset === 'window'
              ? { mode: 'focus', target: { kind: 'actor', id: 'abuela' } }
              : baseSnapshot.camera,
        }
      : {
          ...baseSnapshot,
          timeBlock: 'afternoon',
        };

  if (!activeStage) {
    const mount = getStageMount(viewport.width, viewport.height);
    const stage = new ThreeTownStage(
      mount,
      {
        initial: snapshot,
        viewport,
        quality: {
          ...MOBILE_TOWN_STAGE_QUALITY,
          shadows,
        },
        assets: (id) =>
          modelsBaseUrl ? `${modelsBaseUrl}/${id}.glb` : `/missing/${id}.glb`,
      },
      {
        texturesBaseUrl,
        sceneResolver: (id): StageSceneDescriptor | null => {
          const map: Readonly<Record<string, StageSceneDescriptor>> = DESCRIPTORS;
          return map[id] ?? null;
        },
        ...(modelsBaseUrl
          ? {}
          : { loadGltf: () => Promise.reject(new Error('procedural-only')) }),
      },
    );
    const ready = waitForReady(stage, roomId);
    await stage.initialize();
    await ready;
    activeStage = stage;
  } else if (activeStage.getStats().currentSceneId === roomId) {
    activeStage.apply(snapshot);
  } else {
    const ready = waitForReady(activeStage, roomId);
    activeStage.apply(snapshot);
    await ready;
  }

  if (options.shuttersOpen !== undefined) {
    activeStage.setShuttersOpen(options.shuttersOpen);
  }

  await waitForFrames(2);
  const stage = activeStage;
  const picks: Record<string, TownStageTarget | null> = {};

  const targetsToPick: TownStageTarget[] = [];
  if (roomId === 'family_house_front') {
    targetsToPick.push(
      { kind: 'item', id: 'ta_fh_front_house' },
      { kind: 'item', id: 'ta_fh_front_window' },
      { kind: 'item', id: 'ta_fh_front_drinking_glass' },
      { kind: 'doorway', id: 'door_to_living' },
      { kind: 'doorway', id: 'exit_to_town_map' },
    );
  } else if (roomId === 'family_house_kitchen') {
    targetsToPick.push({ kind: 'item', id: 'ta_fh_kitchen_kitchen' });
  } else if (roomId === 'family_house_bedroom') {
    targetsToPick.push({ kind: 'item', id: 'ta_fh_bedroom_bedroom' });
  } else if (roomId === 'family_house_bathroom') {
    targetsToPick.push({ kind: 'item', id: 'ta_fh_bathroom_bathroom' });
  }

  for (const target of targetsToPick) {
    const proj = stage.projectTargetToScreen(target);
    let picked = proj && proj.visible ? stage.pickTargetAtScreenPos(proj.x, proj.y) : null;
    if (
      (target.kind === 'doorway' &&
        (target.id === 'door_to_living' || target.id === 'exit_to_town_map')) ||
      (target.kind === 'item' && target.id === 'ta_fh_bedroom_bedroom')
    ) {
      if (!picked || picked.kind !== target.kind || picked.id !== target.id) {
        const internals = stage as unknown as { readonly camera?: THREE.PerspectiveCamera | null };
        const cam = internals.camera;
        if (cam) {
          cam.updateMatrixWorld();
          const pt =
            target.id === 'door_to_living'
              ? new THREE.Vector3(0, 0.56, -1.46)
              : target.id === 'exit_to_town_map'
                ? new THREE.Vector3(0.65, 0.15, 3.05)
                : new THREE.Vector3(1.2, 0.07, 0.35);
          const projected = pt.project(cam);
          const fx = Math.round((projected.x * 0.5 + 0.5) * viewport.width);
          const fy = Math.round((-projected.y * 0.5 + 0.5) * viewport.height);
          picked = stage.pickTargetAtScreenPos(fx, fy);
        }
      }
    }
    picks[target.kind === 'point' ? 'point' : target.id] = picked;
  }

  let northWallScreenBand: RoomRenderResult['northWallScreenBand'] = null;
  if (roomId === 'family_house_front') {
    const internals = stage as unknown as { readonly camera?: THREE.PerspectiveCamera | null };
    const cam = internals.camera;
    if (cam) {
      cam.updateMatrixWorld();
      const projectPt = (wx: number, wy: number, wz: number): { x: number; y: number } => {
        const v = new THREE.Vector3(wx, wy, wz).project(cam);
        return {
          x: Math.round((v.x * 0.5 + 0.5) * viewport.width),
          y: Math.round((-v.y * 0.5 + 0.5) * viewport.height),
        };
      };
      // Project the upper-right ochre section of wall_north (away from the west window and center door)
      const tl = projectPt(1.05, 3.1, -2.0);
      const br = projectPt(2.85, 1.35, -2.0);
      northWallScreenBand = {
        minX: Math.max(0, Math.min(tl.x, br.x)),
        minY: Math.max(0, Math.min(tl.y, br.y)),
        maxX: Math.min(viewport.width - 1, Math.max(tl.x, br.x)),
        maxY: Math.min(viewport.height - 1, Math.max(tl.y, br.y)),
      };
    }
  }

  return {
    roomId,
    stats: stage.getStats(),
    picks,
    northWallScreenBand,
  };
}

window.townStageVisualHarness = {
  renderRoom,
  cameraState: () => activeStage?.getCameraState(),
  setShuttersOpen(open: boolean): void {
    activeStage?.setShuttersOpen(open);
  },
  dispose(): void {
    activeStage?.dispose();
    activeStage = null;
  },
};
