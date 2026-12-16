import type { TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { createMaterialForPreset, type DisposableRegistry } from './materials.ts';
import type { CutawayWallSide } from './occlusion.ts';
import { resolveMaterialColor } from './palette.ts';
import { layoutPointToWorld } from './raycast.ts';
import {
  getUserData,
  type StageElevationZone,
  type StageSceneDescriptor,
  type StageSceneDoorway,
  type StageScenePropPlacement,
  type StageVec3,
  type StageWorldBox3,
  type ThreeTownStagePaletteOverrides,
} from './types.ts';

export interface BuiltDoorwayEntry {
  readonly spec: StageSceneDoorway;
  readonly group: THREE.Group;
  readonly panelPivot: THREE.Group;
  readonly hitProxy: THREE.Mesh;
  readonly highlightMaterial: THREE.MeshStandardMaterial | null;
  open: boolean;
  highlighted: boolean;
}

export interface BuiltPropEntry {
  readonly spec: StageScenePropPlacement;
  readonly group: THREE.Group;
  readonly hitProxy: THREE.Mesh;
  readonly basePosition: THREE.Vector3;
  readonly beaconPos: StageVec3;
  readonly floorY: number;
  resolvedTargetId: string;
}

export interface BuiltScene {
  readonly descriptor: StageSceneDescriptor;
  readonly group: THREE.Group;
  readonly cutawayWalls: readonly { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[];
  readonly occludableProps: readonly THREE.Object3D[];
  readonly doorways: readonly BuiltDoorwayEntry[];
  readonly doorwaysById: ReadonlyMap<string, BuiltDoorwayEntry>;
  readonly props: readonly BuiltPropEntry[];
  readonly propsById: ReadonlyMap<string, BuiltPropEntry>;
  getFloorY(x: number, z: number): number;
}

function createHitProxy(
  box: StageWorldBox3,
  target: { readonly kind: 'item' | 'doorway'; readonly id: string },
  priority: number,
  registry: DisposableRegistry,
): THREE.Mesh {
  const width = Math.max(0.18, box.maxX - box.minX);
  const height = Math.max(0.18, box.maxY - box.minY);
  const depth = Math.max(0.18, box.maxZ - box.minZ);
  const cx = (box.minX + box.maxX) * 0.5;
  const cy = (box.minY + box.maxY) * 0.5;
  const cz = (box.minZ + box.maxZ) * 0.5;

  const geo = registry.trackGeometry(new THREE.BoxGeometry(width, height, depth));
  const mat = registry.trackMaterial(
    new THREE.MeshBasicMaterial({
      transparent: true,
      opacity: 0,
      depthWrite: false,
    }),
  );
  const proxy = new THREE.Mesh(geo, mat);
  proxy.position.set(cx, cy, cz);
  proxy.visible = false;
  proxy.castShadow = false;
  proxy.receiveShadow = false;

  const ud = getUserData(proxy);
  ud['stageTarget'] = target;
  ud['hitPriority'] = priority;
  ud['isHitProxy'] = true;
  return proxy;
}

function buildFloorYFn(zones: readonly StageElevationZone[]): (x: number, z: number) => number {
  if (zones.length === 0) {
    return () => 0;
  }
  return (x: number, z: number): number => {
    for (const zone of zones) {
      if (x < zone.minX || x > zone.maxX) continue;
      if (z >= zone.minZ && z <= zone.maxZ) {
        return zone.y;
      }
      if (
        zone.rampSouthToY !== undefined &&
        zone.rampMinZ !== undefined &&
        zone.rampMaxZ !== undefined &&
        z >= zone.rampMinZ &&
        z <= zone.rampMaxZ
      ) {
        const span = Math.max(1e-6, zone.rampMaxZ - zone.rampMinZ);
        const t = Math.max(0, Math.min(1, (z - zone.rampMinZ) / span));
        return zone.y + (zone.rampSouthToY - zone.y) * t;
      }
    }
    return 0;
  };
}

function disableShadowsAndHit(obj: THREE.Object3D): void {
  obj.traverse((child) => {
    getUserData(child)['hitDisabled'] = true;
    if (child instanceof THREE.Mesh) {
      child.castShadow = false;
      child.receiveShadow = false;
    }
  });
}

function buildCutawayWall(
  side: CutawayWallSide,
  halfW: number,
  halfD: number,
  wallHeight: number,
  wallMat: THREE.Material,
  zocaloMat: THREE.Material | null,
  registry: DisposableRegistry,
): THREE.Group {
  const wallGroup = new THREE.Group();
  wallGroup.name = `wall_${side}`;
  const thickness = 0.14;
  const isNorthOrSouth = side === 'north' || side === 'south';
  const span = isNorthOrSouth ? halfW * 2 + thickness : halfD * 2 + thickness;

  const mainGeo = registry.trackGeometry(
    new THREE.BoxGeometry(
      isNorthOrSouth ? span : thickness,
      wallHeight,
      isNorthOrSouth ? thickness : span,
    ),
  );
  const mainMesh = new THREE.Mesh(mainGeo, wallMat);
  mainMesh.position.set(
    side === 'east' ? halfW : side === 'west' ? -halfW : 0,
    wallHeight * 0.5,
    side === 'south' ? halfD : side === 'north' ? -halfD : 0,
  );
  wallGroup.add(mainMesh);

  if (zocaloMat) {
    const zocaloH = Math.min(0.62, wallHeight * 0.28);
    const zocaloGeo = registry.trackGeometry(
      new THREE.BoxGeometry(
        isNorthOrSouth ? span + 0.01 : thickness + 0.02,
        zocaloH,
        isNorthOrSouth ? thickness + 0.02 : span + 0.01,
      ),
    );
    const zocaloMesh = new THREE.Mesh(zocaloGeo, zocaloMat);
    zocaloMesh.position.set(
      mainMesh.position.x,
      zocaloH * 0.5,
      mainMesh.position.z,
    );
    wallGroup.add(zocaloMesh);
  }

  disableShadowsAndHit(wallGroup);
  return wallGroup;
}

function buildDoorway(
  spec: StageSceneDoorway,
  frameMat: THREE.Material,
  panelMat: THREE.Material,
  registry: DisposableRegistry,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
): BuiltDoorwayEntry {
  const group = new THREE.Group();
  group.name = `doorway_${spec.id}`;

  const boxW = Math.max(0.75, spec.hitBox.maxX - spec.hitBox.minX);
  const boxH = Math.max(1.8, spec.hitBox.maxY - spec.hitBox.minY);
  const boxD = Math.max(0.16, spec.hitBox.maxZ - spec.hitBox.minZ);
  const frameDepth = Math.min(0.24, boxD);

  const visualGroup = new THREE.Group();
  visualGroup.position.set(spec.position.x, spec.position.y, spec.position.z);
  visualGroup.rotation.y = spec.rotationY;

  const lintel = new THREE.Mesh(
    registry.trackGeometry(new THREE.BoxGeometry(boxW, 0.14, frameDepth)),
    frameMat,
  );
  lintel.position.set(0, boxH - 0.07, 0);
  visualGroup.add(lintel);

  const jambGeo = registry.trackGeometry(new THREE.BoxGeometry(0.1, boxH, frameDepth));
  const leftJamb = new THREE.Mesh(jambGeo, frameMat);
  leftJamb.position.set(-boxW * 0.5 + 0.05, boxH * 0.5, 0);
  visualGroup.add(leftJamb);

  const rightJamb = new THREE.Mesh(jambGeo, frameMat);
  rightJamb.position.set(boxW * 0.5 - 0.05, boxH * 0.5, 0);
  visualGroup.add(rightJamb);

  const panelPivot = new THREE.Group();
  panelPivot.position.set(-boxW * 0.5 + 0.1, 0, 0);

  const highlightColor = resolveMaterialColor('window_glow', paletteOverrides);
  const doorPanelMat = registry.trackMaterial(
    panelMat instanceof THREE.MeshStandardMaterial
      ? panelMat.clone()
      : new THREE.MeshStandardMaterial({ color: highlightColor, roughness: 0.65 }),
  );

  const panelW = Math.max(0.45, boxW - 0.2);
  const panelMesh = new THREE.Mesh(
    registry.trackGeometry(new THREE.BoxGeometry(panelW, boxH - 0.14, 0.08)),
    doorPanelMat,
  );
  panelMesh.position.set(panelW * 0.5, (boxH - 0.14) * 0.5, 0);
  panelPivot.add(panelMesh);
  visualGroup.add(panelPivot);

  disableShadowsAndHit(visualGroup);
  group.add(visualGroup);

  const hitProxy = createHitProxy(
    spec.hitBox,
    { kind: 'doorway', id: spec.id },
    2,
    registry,
  );
  group.add(hitProxy);

  return {
    spec,
    group,
    panelPivot,
    hitProxy,
    highlightMaterial: doorPanelMat instanceof THREE.MeshStandardMaterial ? doorPanelMat : null,
    open: false,
    highlighted: false,
  };
}

function buildPropEntry(
  spec: StageScenePropPlacement,
  modelLookup: (modelId: string) => GLTF | null,
  getFloorY: (x: number, z: number) => number,
  registry: DisposableRegistry,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
): { entry: BuiltPropEntry; isOccludable: boolean } {
  const group = new THREE.Group();
  group.name = `prop_${spec.id}`;
  const targetId = spec.itemId ?? spec.touchAreaId ?? spec.id;

  const boxW = Math.max(0.18, spec.bounds3d.maxX - spec.bounds3d.minX);
  const boxH = Math.max(0.18, spec.bounds3d.maxY - spec.bounds3d.minY);
  const boxD = Math.max(0.18, spec.bounds3d.maxZ - spec.bounds3d.minZ);
  const isOccludable = boxH >= 1.15;

  const visualGroup = new THREE.Group();
  const gltf = spec.modelId ? modelLookup(spec.modelId) : null;

  if (gltf) {
    const clone = gltf.scene.clone(true);
    clone.traverse((obj) => {
      if (!(obj instanceof THREE.Mesh)) return;
      obj.castShadow = false;
      obj.receiveShadow = false;
      if (isOccludable && obj.material instanceof THREE.Material) {
        const clonedMat = obj.material.clone();
        getUserData(clonedMat)['isSharedGlbAsset'] = false;
        obj.material = registry.trackMaterial(clonedMat);
      }
    });
    registry.trackObjectTree(clone);

    const rawBox = new THREE.Box3().setFromObject(clone);
    const rawSize = new THREE.Vector3();
    const rawCenter = new THREE.Vector3();
    rawBox.getSize(rawSize);
    rawBox.getCenter(rawCenter);

    let scale = 1;
    if (spec.targetHeight !== undefined && rawSize.y > 0.001) {
      scale = spec.targetHeight / rawSize.y;
    } else if (spec.targetMaxDim !== undefined) {
      const maxDim = Math.max(rawSize.x, rawSize.y, rawSize.z, 0.001);
      scale = spec.targetMaxDim / maxDim;
    } else if (rawSize.y > 0.001) {
      scale = boxH / rawSize.y;
    }

    clone.scale.setScalar(scale);
    clone.position.set(
      -rawCenter.x * scale,
      -rawBox.min.y * scale,
      -rawCenter.z * scale,
    );
    visualGroup.add(clone);
    visualGroup.position.set(spec.position.x, spec.bounds3d.minY, spec.position.z);
    visualGroup.rotation.y = spec.rotationY;
  } else {
    const baseMat = createMaterialForPreset(
      spec.displayKind === 'architecture' ? 'cream_trim' : 'mahogany',
      registry,
      paletteOverrides,
    );
    const propMat = isOccludable ? registry.trackMaterial(baseMat.clone()) : baseMat;
    const mesh = new THREE.Mesh(
      registry.trackGeometry(new THREE.BoxGeometry(boxW, boxH, boxD)),
      propMat,
    );
    mesh.position.set(
      (spec.bounds3d.minX + spec.bounds3d.maxX) * 0.5,
      spec.bounds3d.minY + boxH * 0.5,
      (spec.bounds3d.minZ + spec.bounds3d.maxZ) * 0.5,
    );
    mesh.rotation.y = spec.rotationY;
    visualGroup.add(mesh);
  }

  disableShadowsAndHit(visualGroup);
  group.add(visualGroup);

  const hitProxy = createHitProxy(
    spec.hitBox,
    { kind: 'item', id: targetId },
    3,
    registry,
  );
  if (!spec.interactive) {
    getUserData(hitProxy)['hitDisabled'] = true;
  }
  group.add(hitProxy);

  const floorY = getFloorY(spec.position.x, spec.position.z);
  const beaconPos: StageVec3 = spec.beaconPos ?? {
    x: (spec.hitBox.minX + spec.hitBox.maxX) * 0.5,
    y: spec.hitBox.maxY + 0.35,
    z: (spec.hitBox.minZ + spec.hitBox.maxZ) * 0.5,
  };

  return {
    entry: {
      spec,
      group,
      hitProxy,
      basePosition: new THREE.Vector3(0, 0, 0),
      beaconPos,
      floorY,
      resolvedTargetId: targetId,
    },
    isOccludable,
  };
}

export function buildSceneFromDescriptor(
  descriptor: StageSceneDescriptor,
  modelLookup: (modelId: string) => GLTF | null,
  registry: DisposableRegistry,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
): BuiltScene {
  const group = new THREE.Group();
  group.name = `scene_${descriptor.id}`;
  const getFloorY = buildFloorYFn(descriptor.elevationZones);

  const { shell } = descriptor;
  const floorMat = createMaterialForPreset(shell.floorMaterial, registry, paletteOverrides);
  const plinthMat = createMaterialForPreset(shell.plinthMaterial, registry, paletteOverrides);
  const wallMat = createMaterialForPreset(
    shell.wallMaterial ?? 'interior_plaster',
    registry,
    paletteOverrides,
  );
  const zocaloMat = shell.wallBaseMaterial
    ? createMaterialForPreset(shell.wallBaseMaterial, registry, paletteOverrides)
    : null;
  const trimMat = createMaterialForPreset(
    shell.trimMaterial ?? 'cream_trim',
    registry,
    paletteOverrides,
  );
  const shutterMat = createMaterialForPreset('mahogany_shuttered', registry, paletteOverrides);
  const glassMat = createMaterialForPreset('warm_amber_glass', registry, paletteOverrides);

  // Plinth & Floor
  const floorW = shell.halfW * 2;
  const floorD = shell.halfD * 2;
  const plinth = new THREE.Mesh(
    registry.trackGeometry(new THREE.BoxGeometry(floorW + 0.24, 0.24, floorD + 0.24)),
    plinthMat,
  );
  plinth.position.set(0, -0.14, 0);
  disableShadowsAndHit(plinth);
  group.add(plinth);

  const floor = new THREE.Mesh(
    registry.trackGeometry(new THREE.BoxGeometry(floorW, 0.04, floorD)),
    floorMat,
  );
  floor.position.set(0, -0.02, 0);
  disableShadowsAndHit(floor);
  group.add(floor);

  if (shell.floorAccentMaterial && descriptor.elevationZones.length > 0) {
    const accentMat = createMaterialForPreset(shell.floorAccentMaterial, registry, paletteOverrides);
    for (const zone of descriptor.elevationZones) {
      const zw = Math.max(0.2, zone.maxX - zone.minX);
      const zd = Math.max(0.2, zone.maxZ - zone.minZ);
      const zoneMesh = new THREE.Mesh(
        registry.trackGeometry(new THREE.BoxGeometry(zw, Math.max(0.04, zone.y), zd)),
        accentMat,
      );
      zoneMesh.position.set(
        (zone.minX + zone.maxX) * 0.5,
        zone.y * 0.5,
        (zone.minZ + zone.maxZ) * 0.5,
      );
      disableShadowsAndHit(zoneMesh);
      group.add(zoneMesh);
    }
  }

  // Cutaway perimeter walls
  const cutawayWalls: { side: CutawayWallSide; object: THREE.Object3D }[] = [];
  const isOutdoor = shell.kind === 'outdoor';
  const showNorth = shell.hasNorthWall ?? !isOutdoor;
  const showWest = shell.hasWestWall ?? !isOutdoor;
  const showEast = shell.hasEastWall ?? !isOutdoor;
  const showSouth = !isOutdoor;

  const sides: readonly { readonly side: CutawayWallSide; readonly enabled: boolean }[] = [
    { side: 'north', enabled: showNorth },
    { side: 'south', enabled: showSouth },
    { side: 'east', enabled: showEast },
    { side: 'west', enabled: showWest },
  ];

  for (const entry of sides) {
    if (!entry.enabled) continue;
    const wall = buildCutawayWall(
      entry.side,
      shell.halfW,
      shell.halfD,
      shell.wallHeight,
      wallMat,
      zocaloMat,
      registry,
    );
    group.add(wall);
    cutawayWalls.push({ side: entry.side, object: wall });
  }

  // Windows attached to their wall groups when present
  for (const win of shell.windows ?? []) {
    const winGroup = new THREE.Group();
    const frame = new THREE.Mesh(
      registry.trackGeometry(new THREE.BoxGeometry(win.width + 0.12, win.height + 0.12, 0.16)),
      trimMat,
    );
    winGroup.add(frame);
    const pane = new THREE.Mesh(
      registry.trackGeometry(new THREE.BoxGeometry(win.width, win.height, 0.08)),
      glassMat,
    );
    winGroup.add(pane);
    if (win.hasShutters) {
      const shutterGeo = registry.trackGeometry(
        new THREE.BoxGeometry(win.width * 0.28, win.height, 0.06),
      );
      const leftShutter = new THREE.Mesh(shutterGeo, shutterMat);
      leftShutter.position.set(-win.width * 0.64, 0, 0.06);
      const rightShutter = new THREE.Mesh(shutterGeo, shutterMat);
      rightShutter.position.set(win.width * 0.64, 0, 0.06);
      winGroup.add(leftShutter, rightShutter);
    }
    winGroup.position.set(win.position.x, win.position.y, win.position.z);
    if (win.wall === 'west' || win.wall === 'east') {
      winGroup.rotation.y = Math.PI / 2;
    }
    disableShadowsAndHit(winGroup);

    const parentWall = cutawayWalls.find((w) => w.side === win.wall);
    if (parentWall) {
      parentWall.object.add(winGroup);
    } else {
      group.add(winGroup);
    }
  }

  // Doorways
  const doorways: BuiltDoorwayEntry[] = [];
  const doorwaysById = new Map<string, BuiltDoorwayEntry>();
  for (const doorwaySpec of descriptor.doorways) {
    const entry = buildDoorway(
      doorwaySpec,
      trimMat,
      shutterMat,
      registry,
      paletteOverrides,
    );
    doorways.push(entry);
    doorwaysById.set(doorwaySpec.id, entry);
    group.add(entry.group);
  }

  // Props
  const props: BuiltPropEntry[] = [];
  const propsById = new Map<string, BuiltPropEntry>();
  const occludableProps: THREE.Object3D[] = [];

  for (const propSpec of descriptor.props) {
    const { entry, isOccludable } = buildPropEntry(
      propSpec,
      modelLookup,
      getFloorY,
      registry,
      paletteOverrides,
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
    group.add(entry.group);
  }

  return {
    descriptor,
    group,
    cutawayWalls,
    occludableProps,
    doorways,
    doorwaysById,
    props,
    propsById,
    getFloorY,
  };
}

export function createFallbackSceneDescriptor(
  sceneId: string,
  snapshot: TownStageSnapshot,
): StageSceneDescriptor {
  const halfW = 3.5;
  const halfD = 3.0;
  const floorSpace = {
    minLx: 20,
    maxLx: 196,
    minLy: 194,
    maxLy: 368,
    minWx: -halfW,
    maxWx: halfW,
    minWz: -halfD,
    maxWz: halfD,
  };

  const doorways: StageSceneDoorway[] = snapshot.doorways.map((dw, index) => {
    const x = -1.6 + index * 1.6;
    const z = -halfD + 0.1;
    return {
      id: dw.id,
      targetKind: 'room',
      targetRoomId: null,
      direction: 'north',
      labelKey: null,
      position: { x, y: 0, z },
      rotationY: 0,
      walkTo: { x, y: 0, z: z + 0.7 },
      arrival: { x, y: 0, z: z + 0.7 },
      hitBox: {
        minX: x - 0.55,
        minY: 0,
        minZ: z - 0.15,
        maxX: x + 0.55,
        maxY: 2.1,
        maxZ: z + 0.25,
      },
    };
  });

  const props: StageScenePropPlacement[] = snapshot.items.map((item, index) => {
    const world = item.position
      ? layoutPointToWorld(floorSpace, item.position, 0)
      : { x: -1.5 + index * 1.2, y: 0, z: -0.5 };
    return {
      id: item.id,
      touchAreaId: item.id,
      itemId: item.id,
      modelId: null,
      displayKind: 'architecture',
      position: world,
      rotationY: 0,
      bounds3d: {
        minX: world.x - 0.35,
        minY: 0,
        minZ: world.z - 0.35,
        maxX: world.x + 0.35,
        maxY: 0.75,
        maxZ: world.z + 0.35,
      },
      hitBox: {
        minX: world.x - 0.4,
        minY: 0,
        minZ: world.z - 0.4,
        maxX: world.x + 0.4,
        maxY: 0.85,
        maxZ: world.z + 0.4,
      },
      walkTo: { x: world.x, y: 0, z: Math.min(halfD - 0.4, world.z + 0.7) },
      faceTarget: { x: world.x, y: 0.45, z: world.z },
      interactive: true,
    };
  });

  return {
    schemaVersion: 1,
    id: sceneId,
    buildingId: snapshot.buildingId,
    level: 'a1',
    sourceKind: 'generic_3d',
    floorSpace,
    shell: {
      kind: 'home',
      halfW,
      halfD,
      wallHeight: 3.1,
      floorMaterial: 'home_wood_floor',
      wallMaterial: 'interior_plaster',
      wallBaseMaterial: 'navy_zocalo',
      trimMaterial: 'cream_trim',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'warm_interior_day',
    },
    spawn: { x: 0, y: 0, z: 1.6 },
    walkBounds: { minX: -halfW + 0.3, maxX: halfW - 0.3, minZ: -halfD + 0.3, maxZ: halfD - 0.3 },
    elevationZones: [],
    spots: {},
    obstacles: [],
    doorways,
    props,
    npcs: [],
    signAnchors: [],
    dynamicOverlays: [],
    camera: {
      position: { x: 6.2, y: 5.5, z: 6.2 },
      target: { x: 0, y: 0.9, z: 0 },
      fov: 44,
      supportsCornerTurn: true,
    },
    guardrails: {
      maxDevicePixelRatio: 1.5,
      shadowMapEnabled: false,
      floatPmremEnabled: false,
      maxConcurrentGlbs: 6,
      maxVisibleTriangles: 50_000,
      maxTextureEdge: 512,
      maxDrawCalls: 60,
    },
    estimatedArchitectureTriangles: 240,
    estimatedArchitectureDrawCalls: 8,
  };
}
