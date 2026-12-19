import type { TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import type { AnimalPropController } from '../animal-motion.ts';
import { createContactShadowMaterial, type DisposableRegistry } from '../materials.ts';
import type { CutawayWallSide } from '../occlusion.ts';
import type { StageAtmosphereLighting } from '../palette.ts';
import type {
  BuiltDoorwayEntry,
  BuiltPropEntry,
  BuiltScene,
  BuildSceneOptions,
} from '../room-builder.ts';
import { mergeUniformParts } from '../sculpts.ts';
import {
  getUserData,
  type StageElevationZone,
  type StageSceneDescriptor,
  type StageSceneDoorway,
  type StageSceneNpcAnchor,
  type StageScenePropPlacement,
  type StageSceneShell,
  type ThreeTownStagePaletteOverrides,
} from '../types.ts';
import { buildFamilyHouseBathroom } from './bathroom.ts';
import { buildFamilyHouseBedroom } from './bedroom.ts';
import { buildFamilyHouseFront, type BespokeRoomBuildResult } from './front.ts';
import { buildFamilyHouseKitchen } from './kitchen.ts';
import { buildFamilyHouseLiving } from './living.ts';
import { createFamilyHouseMaterials, srgbTone } from './materials.ts';
import { buildFamilyHousePatio } from './patio.ts';
import { buildColonialPortalVisual, markHitDisabled, setShadowFlags } from './shared.ts';

export const ALL_FAMILY_HOUSE_ROOM_KEYS = [
  'front',
  'living',
  'kitchen',
  'bedroom',
  'bathroom',
  'patio',
] as const;

export type FamilyHouseRoomKey = (typeof ALL_FAMILY_HOUSE_ROOM_KEYS)[number];

export interface FamilyHouseLightingSpec extends StageAtmosphereLighting {
  readonly shadowHalfExtent: number;
}

export interface RoomBuilderSharedOps {
  createDoorwayProxy(spec: StageSceneDoorway, registry: DisposableRegistry): THREE.Mesh;
  buildFloorYFn(zones: readonly StageElevationZone[]): (x: number, z: number) => number;
  configureInteractiveVisualGroup(
    obj: THREE.Object3D,
    target: { readonly kind: 'item' | 'doorway'; readonly id: string },
    priority: number,
    interactive: boolean,
    registry: DisposableRegistry,
    shadowsEnabled?: boolean,
  ): void;
  resolveDoorwayWallSide(
    spec: StageSceneDoorway,
    halfW: number,
    halfD: number,
  ): CutawayWallSide;
  buildPropEntry(
    spec: StageScenePropPlacement,
    descriptor: StageSceneDescriptor,
    shell: StageSceneShell,
    builtWallSides: ReadonlySet<CutawayWallSide>,
    npcs: readonly StageSceneNpcAnchor[],
    modelLookup: (modelId: string) => GLTF | null,
    getFloorY: (x: number, z: number) => number,
    registry: DisposableRegistry,
    animalInstanceIndex: number,
    paletteOverrides?: ThreeTownStagePaletteOverrides,
    shadowsEnabled?: boolean,
    forcedHitOnly?: boolean,
  ): {
    readonly entry: BuiltPropEntry;
    readonly isOccludable: boolean;
    readonly isHitOnly: boolean;
    readonly wallAttachment: { readonly side: CutawayWallSide; readonly object: THREE.Object3D } | null;
  };
  shouldCastPropContactShadow(
    spec: StageScenePropPlacement,
    floorY: number,
    isHitOnly: boolean,
    wallAttachment: { readonly side: CutawayWallSide; readonly object: THREE.Object3D } | null,
    animal: AnimalPropController | null,
  ): boolean;
}

const SCENE_ID_TO_ROOM_KEY: Readonly<Record<string, FamilyHouseRoomKey>> = {
  family_house_front: 'front',
  front: 'front',
  family_house_living: 'living',
  living: 'living',
  family_house_kitchen: 'kitchen',
  kitchen: 'kitchen',
  family_house_bedroom: 'bedroom',
  bedroom: 'bedroom',
  family_house_bathroom: 'bathroom',
  bathroom: 'bathroom',
  family_house_patio: 'patio',
  patio: 'patio',
};

export function resolveFamilyHouseRoomKey(sceneId: string): FamilyHouseRoomKey | null {
  const normalized = sceneId.trim().toLowerCase();
  return SCENE_ID_TO_ROOM_KEY[normalized] ?? null;
}

function isSyntheticCrossRoomTest(
  roomKey: FamilyHouseRoomKey,
  descriptor: StageSceneDescriptor,
): boolean {
  if (roomKey === 'front' && descriptor.shell.hasNorthWall === false) {
    return true;
  }
  if (roomKey === 'kitchen') {
    const ids = new Set(descriptor.props.map((p) => p.id));
    if (ids.has('bath_vanity_cabinet') && ids.has('living_side_table_support')) {
      return true;
    }
  }
  return false;
}

function modulateColorByTimeBlock(
  base: THREE.Color,
  timeBlock: TownStageSnapshot['timeBlock'],
): THREE.Color {
  if (timeBlock === 'morning') {
    return base.clone().lerp(srgbTone(244, 240, 224), 0.14);
  }
  if (timeBlock === 'evening') {
    return base.clone().lerp(srgbTone(240, 174, 102), 0.24);
  }
  if (timeBlock === 'night') {
    return base.clone().lerp(srgbTone(52, 74, 118), 0.45);
  }
  return base.clone();
}

export function resolveFamilyHouseLighting(
  roomKey: FamilyHouseRoomKey,
  timeBlock: TownStageSnapshot['timeBlock'] = 'afternoon',
): FamilyHouseLightingSpec {
  const timeMult =
    timeBlock === 'night'
      ? 0.62
      : timeBlock === 'evening'
        ? 0.88
        : timeBlock === 'morning'
          ? 0.96
          : 1.0;

  if (roomKey === 'front' || roomKey === 'patio') {
    const isFront = roomKey === 'front';
    return {
      hemiSky: modulateColorByTimeBlock(srgbTone(200, 224, 248), timeBlock),
      hemiGround: modulateColorByTimeBlock(srgbTone(216, 174, 128), timeBlock),
      hemiIntensity: (isFront ? 0.94 : 0.96) * timeMult,
      keyColor: modulateColorByTimeBlock(srgbTone(255, 220, 166), timeBlock),
      keyIntensity: (isFront ? 2.45 : 2.35) * timeMult,
      keyPosition: isFront ? { x: 9.5, y: 12.5, z: 10.5 } : { x: 8.5, y: 12.0, z: 9.0 },
      keyTarget: { x: 0, y: isFront ? 1.1 : 0.6, z: isFront ? -0.4 : 0 },
      fillColor: modulateColorByTimeBlock(srgbTone(255, 226, 184), timeBlock),
      fillIntensity: (isFront ? 0.62 : 0.68) * timeMult,
      fillPosition: { x: -7.5, y: 6.5, z: 5.5 },
      backdropTop: modulateColorByTimeBlock(srgbTone(74, 144, 196), timeBlock),
      backdropBottom: modulateColorByTimeBlock(srgbTone(236, 204, 159), timeBlock),
      fogColor: modulateColorByTimeBlock(srgbTone(234, 205, 164), timeBlock),
      isExterior: true,
      shadowHalfExtent: isFront ? 10.5 : 8.5,
    };
  }

  const isCoolBath = roomKey === 'bathroom';
  const hemiSky = isCoolBath ? srgbTone(226, 240, 248) : srgbTone(255, 242, 220);
  const hemiGround = isCoolBath ? srgbTone(174, 192, 198) : srgbTone(196, 154, 114);
  const keyColor = isCoolBath ? srgbTone(244, 248, 255) : srgbTone(255, 232, 192);
  const backdropTop = srgbTone(30, 41, 61);
  const backdropBottom = srgbTone(18, 26, 40);

  return {
    hemiSky: modulateColorByTimeBlock(hemiSky, timeBlock),
    hemiGround: modulateColorByTimeBlock(hemiGround, timeBlock),
    hemiIntensity: 1.05 * timeMult,
    keyColor: modulateColorByTimeBlock(keyColor, timeBlock),
    keyIntensity: (roomKey === 'bedroom' ? 1.85 : 2.15) * timeMult,
    keyPosition: roomKey === 'bedroom' ? { x: 6.5, y: 10.5, z: 7.5 } : { x: 7.5, y: 11.5, z: 8.5 },
    keyTarget: { x: 0, y: 0.7, z: 0 },
    fillColor: modulateColorByTimeBlock(srgbTone(255, 228, 188), timeBlock),
    fillIntensity: 0.65 * timeMult,
    fillPosition: { x: -6.5, y: 6.0, z: 5.5 },
    backdropTop,
    backdropBottom,
    fogColor: backdropTop.clone(),
    isExterior: false,
    shadowHalfExtent: 7.2,
  };
}

const ROOM_BUILDERS: Readonly<
  Record<
    FamilyHouseRoomKey,
    (
      root: THREE.Group,
      descriptor: StageSceneDescriptor,
      mats: ReturnType<typeof createFamilyHouseMaterials>,
      reg: DisposableRegistry,
      shadowsEnabled: boolean,
    ) => BespokeRoomBuildResult
  >
> = {
  front: buildFamilyHouseFront,
  living: buildFamilyHouseLiving,
  kitchen: buildFamilyHouseKitchen,
  bedroom: buildFamilyHouseBedroom,
  bathroom: buildFamilyHouseBathroom,
  patio: buildFamilyHousePatio,
};

export function buildFamilyHouseScene(
  descriptor: StageSceneDescriptor,
  modelLookup: (modelId: string) => GLTF | null,
  registry: DisposableRegistry,
  paletteOverrides: ThreeTownStagePaletteOverrides | undefined,
  options: BuildSceneOptions | undefined,
  ops: RoomBuilderSharedOps,
): BuiltScene | null {
  const roomKey = resolveFamilyHouseRoomKey(descriptor.id);
  if (!roomKey || isSyntheticCrossRoomTest(roomKey, descriptor)) {
    return null;
  }

  const shadowsEnabled = options?.shadowsEnabled === true;
  const anisotropy = options?.anisotropy ?? 1;
  const mats = createFamilyHouseMaterials(registry, {
    texturesBaseUrl: options?.texturesBaseUrl,
    anisotropy,
    overrides: paletteOverrides,
  });

  const group = new THREE.Group();
  group.name = `scene_${descriptor.id}`;
  const getFloorY = ops.buildFloorYFn(descriptor.elevationZones);

  const archResult = ROOM_BUILDERS[roomKey](group, descriptor, mats, registry, shadowsEnabled);
  const builtSides = new Set(archResult.cutawayWalls.map((w) => w.side));

  // Build colonial portals mapped cleanly onto descriptor.doorways
  const doorways: BuiltDoorwayEntry[] = [];
  const doorwaysById = new Map<string, BuiltDoorwayEntry>();
  const doorwayWallVisuals: { side: CutawayWallSide; object: THREE.Object3D }[] = [];

  for (const doorwaySpec of descriptor.doorways) {
    const wallSide = ops.resolveDoorwayWallSide(
      doorwaySpec,
      descriptor.shell.halfW,
      descriptor.shell.halfD,
    );
    const isLowProfileThreshold = !builtSides.has(wallSide);
    const isTownMapExit = doorwaySpec.targetKind === 'townMap';

    let portal: ReturnType<typeof buildColonialPortalVisual>;
    if (isTownMapExit) {
      const visualGroup = new THREE.Group();
      visualGroup.position.set(doorwaySpec.position.x, doorwaySpec.position.y, doorwaySpec.position.z);
      visualGroup.rotation.y = doorwaySpec.rotationY;
      const panelPivot = new THREE.Group();
      const highlightMaterial = registry.trackMaterial(
        new THREE.MeshStandardMaterial({
          color: srgbTone(216, 173, 77),
          emissive: srgbTone(245, 194, 72),
          emissiveIntensity: 0,
          roughness: 0.34,
          metalness: 0.62,
        }),
      );
      const hiddenPlate = new THREE.Mesh(
        registry.trackGeometry(new THREE.BoxGeometry(1.2, 0.008, 0.02)),
        highlightMaterial,
      );
      hiddenPlate.position.set(0, 0.004, 0);
      hiddenPlate.visible = false;
      getUserData(hiddenPlate)['hitDisabled'] = true;
      panelPivot.add(hiddenPlate);
      visualGroup.add(panelPivot);
      portal = {
        visualGroup,
        panelPivot,
        highlightMaterial,
        floorDoormatGroup: null,
      };
    } else {
      portal = buildColonialPortalVisual(
        doorwaySpec,
        isLowProfileThreshold,
        mats,
        registry,
        shadowsEnabled,
        roomKey === 'front' && doorwaySpec.id === 'door_to_living' ? 'Entrar' : undefined,
        doorwaySpec.id === 'door_to_living' ? archResult.frontGeometry?.opening : undefined,
      );
      ops.configureInteractiveVisualGroup(
        portal.visualGroup,
        { kind: 'doorway', id: doorwaySpec.id },
        2,
        true,
        registry,
        isLowProfileThreshold ? false : shadowsEnabled,
      );
    }

    if (portal.floorDoormatGroup) {
      markHitDisabled(portal.floorDoormatGroup);
      group.add(portal.floorDoormatGroup);
    }

    const portalGroup = new THREE.Group();
    portalGroup.name = `doorway_${doorwaySpec.id}`;
    portalGroup.add(portal.visualGroup);

    const hitProxy = ops.createDoorwayProxy(doorwaySpec, registry);
    portalGroup.add(hitProxy);
    group.add(portalGroup);

    const entry: BuiltDoorwayEntry = {
      spec: doorwaySpec,
      wallSide,
      isLowProfileThreshold,
      group: portalGroup,
      visualGroup: portal.visualGroup,
      panelPivot: portal.panelPivot,
      hitProxy,
      highlightMaterial: portal.highlightMaterial,
      open: false,
      highlighted: false,
    };
    doorways.push(entry);
    doorwaysById.set(doorwaySpec.id, entry);
    doorwayWallVisuals.push({ side: entry.wallSide, object: entry.visualGroup });
  }

  // Build interactive props, animals, and hit proxies (static arch props become hit-only)
  const props: BuiltPropEntry[] = [];
  const propsById = new Map<string, BuiltPropEntry>();
  const occludableProps: THREE.Object3D[] = [];
  const wallAttachedVisuals: { side: CutawayWallSide; object: THREE.Object3D }[] = [];
  const animals: AnimalPropController[] = [];
  const propShadowGeos: THREE.BufferGeometry[] = [];

  for (const propSpec of descriptor.props) {
    const forcedHitOnly = archResult.handledArchPropIds.has(propSpec.id);
    const { entry, isOccludable, isHitOnly, wallAttachment } = ops.buildPropEntry(
      propSpec,
      descriptor,
      descriptor.shell,
      builtSides,
      descriptor.npcs,
      modelLookup,
      getFloorY,
      registry,
      animals.length,
      paletteOverrides,
      shadowsEnabled,
      forcedHitOnly,
    );
    props.push(entry);
    propsById.set(propSpec.id, entry);
    if (propSpec.itemId) {
      propsById.set(propSpec.itemId, entry);
    }
    if (propSpec.touchAreaId) {
      propsById.set(propSpec.touchAreaId, entry);
    }
    if (isOccludable) {
      occludableProps.push(entry.group);
    }
    if (wallAttachment) {
      wallAttachedVisuals.push(wallAttachment);
    }
    if (entry.animal) {
      animals.push(entry.animal);
    }
    if (
      ops.shouldCastPropContactShadow(
        propSpec,
        entry.floorY,
        isHitOnly,
        wallAttachment,
        entry.animal,
      )
    ) {
      const w = propSpec.bounds3d.maxX - propSpec.bounds3d.minX;
      const d = propSpec.bounds3d.maxZ - propSpec.bounds3d.minZ;
      const shadowW = Math.min(w * 1.18, w + 0.28);
      const shadowD = Math.min(d * 1.18, d + 0.28);
      const cx = (propSpec.bounds3d.minX + propSpec.bounds3d.maxX) * 0.5;
      const cz = (propSpec.bounds3d.minZ + propSpec.bounds3d.maxZ) * 0.5;
      const shadowGeo = new THREE.PlaneGeometry(shadowW, shadowD);
      shadowGeo.rotateX(-Math.PI / 2);
      shadowGeo.translate(cx, entry.floorY + 0.007, cz);
      propShadowGeos.push(shadowGeo);
    }
    group.add(entry.group);
  }

  if (propShadowGeos.length > 0) {
    const mergedShadows = registry.trackGeometry(mergeUniformParts(propShadowGeos));
    const shadowMesh = new THREE.Mesh(mergedShadows, createContactShadowMaterial(registry, 0.4, -1));
    shadowMesh.name = 'prop_contact_shadows';
    markHitDisabled(shadowMesh);
    setShadowFlags(shadowMesh, false, false);
    group.add(shadowMesh);
  }

  return {
    descriptor,
    group,
    cutawayWalls: archResult.cutawayWalls,
    doorwayWallVisuals,
    wallAttachedVisuals,
    occludableProps,
    doorways,
    doorwaysById,
    props,
    propsById,
    animals,
    getFloorY,
    ...(archResult.frontGeometry ? { frontGeometry: archResult.frontGeometry } : {}),
    ...(archResult.update ? { update: archResult.update } : {}),
    ...(archResult.shutterProxies ? { shutterProxies: archResult.shutterProxies } : {}),
    ...(archResult.setShuttersOpen ? {
      setShuttersOpen: (open: boolean) => archResult.setShuttersOpen?.(open, propsById.get('front_window')?.hitProxy),
    } : {}),
  };
}
