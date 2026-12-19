import type { TownStageSnapshot } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import {
  type AnimalPropController,
  createAnimalPropController,
  hasSkinnedMesh,
  isAnimatedAnimalGltf,
  resolveAnimalKind,
} from './animal-motion.ts';
import { prepareMeshForBvh } from './bvh-raycast.ts';
import type { FrontGeometry } from './family-house/front-geometry.ts';
import { buildFamilyHouseScene } from './family-house/index.ts';
import {
  createContactShadowMaterial,
  createFloorWallAoMaterial,
  createMaterialForPreset,
  createSunPatchMaterial,
  type DisposableRegistry,
} from './materials.ts';
import type { CutawayWallSide } from './occlusion.ts';
import { resolveBeaconColors } from './palette.ts';
import { layoutPointToWorld } from './raycast.ts';
import { buildProceduralPropVisual, mergeUniformParts } from './sculpts.ts';
import {
  getUserData,
  HITBOX_LAYER,
  isMesh,
  isSkinnedMesh,
  type StageElevationZone,
  type StageSceneDescriptor,
  type StageSceneDoorway,
  type StageSceneNpcAnchor,
  type StageScenePropPlacement,
  type StageSceneShell,
  type StageSceneWindowSpec,
  type StageVec3,
  type StageWorldBox3,
  type ThreeTownStagePaletteOverrides,
} from './types.ts';

export interface BuiltDoorwayEntry {
  readonly spec: StageSceneDoorway;
  readonly wallSide: CutawayWallSide;
  readonly isLowProfileThreshold: boolean;
  readonly group: THREE.Group;
  readonly visualGroup: THREE.Group;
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
  readonly animal: AnimalPropController | null;
  resolvedTargetId: string;
}

export interface BuildSceneOptions {
  readonly shadowsEnabled?: boolean | undefined;
  readonly texturesBaseUrl?: string | null | undefined;
  readonly anisotropy?: number | undefined;
}

export interface BuiltScene {
  readonly descriptor: StageSceneDescriptor;
  readonly group: THREE.Group;
  readonly cutawayWalls: readonly { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[];
  readonly doorwayWallVisuals: readonly {
    readonly side: CutawayWallSide;
    readonly object: THREE.Object3D;
  }[];
  readonly wallAttachedVisuals: readonly {
    readonly side: CutawayWallSide;
    readonly object: THREE.Object3D;
  }[];
  readonly occludableProps: readonly THREE.Object3D[];
  readonly doorways: readonly BuiltDoorwayEntry[];
  readonly doorwaysById: ReadonlyMap<string, BuiltDoorwayEntry>;
  readonly props: readonly BuiltPropEntry[];
  readonly propsById: ReadonlyMap<string, BuiltPropEntry>;
  readonly animals: readonly AnimalPropController[];
  getFloorY(x: number, z: number): number;
  readonly update?: (dt: number, elapsed: number, reducedMotion: boolean) => void;
  readonly frontGeometry?: FrontGeometry;
  readonly shutterProxies?: readonly THREE.Mesh[];
  readonly setShuttersOpen?: (open: boolean) => void;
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
  proxy.visible = true;
  proxy.layers.set(HITBOX_LAYER);
  proxy.castShadow = false;
  proxy.receiveShadow = false;
  prepareMeshForBvh(proxy, { registry });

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
    if (isMesh(child)) {
      child.castShadow = false;
      child.receiveShadow = false;
    }
  });
}

function configureInteractiveVisualGroup(
  obj: THREE.Object3D,
  target: { readonly kind: 'item' | 'doorway'; readonly id: string },
  priority: number,
  interactive: boolean,
  registry: DisposableRegistry,
  shadowsEnabled = false,
): void {
  obj.traverse((child) => {
    if (!isMesh(child)) return;
    child.castShadow = shadowsEnabled;
    child.receiveShadow = shadowsEnabled;
    prepareMeshForBvh(child, { registry });
    if (interactive && !isSkinnedMesh(child)) {
      child.layers.enable(HITBOX_LAYER);
      const ud = getUserData(child);
      ud['stageTarget'] = target;
      ud['hitPriority'] = priority;
      ud['hitDisabled'] = false;
    } else {
      getUserData(child)['hitDisabled'] = true;
    }
  });
}

function addGeometryBucket(
  buckets: Map<THREE.Material, THREE.BufferGeometry[]>,
  material: THREE.Material,
  geometry: THREE.BufferGeometry,
): void {
  let list = buckets.get(material);
  if (!list) {
    list = [];
    buckets.set(material, list);
  }
  list.push(geometry);
}

function flushGeometryBuckets(
  targetGroup: THREE.Group,
  buckets: Map<THREE.Material, THREE.BufferGeometry[]>,
  registry: DisposableRegistry,
): void {
  for (const [material, geos] of buckets) {
    if (geos.length === 0) continue;
    const merged = registry.trackGeometry(mergeUniformParts(geos));
    targetGroup.add(new THREE.Mesh(merged, material));
  }
}

function appendWindowParts(
  buckets: Map<THREE.Material, THREE.BufferGeometry[]>,
  win: StageSceneWindowSpec,
  trimMat: THREE.Material,
  glassMat: THREE.Material,
  shutterMat: THREE.Material,
): void {
  const rotY = win.wall === 'west' || win.wall === 'east' ? Math.PI / 2 : 0;
  const place = (geo: THREE.BufferGeometry, lx: number, ly: number, lz: number): THREE.BufferGeometry => {
    geo.translate(lx, ly, lz);
    if (rotY !== 0) geo.rotateY(rotY);
    geo.translate(win.position.x, win.position.y, win.position.z);
    return geo;
  };

  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(win.width + 0.16, 0.08, 0.18), 0, win.height * 0.5 + 0.03, 0),
  );
  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(win.width + 0.24, 0.07, 0.24), 0, -win.height * 0.5 - 0.035, 0.04),
  );
  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(0.08, win.height + 0.08, 0.18), -win.width * 0.5 - 0.03, 0, 0),
  );
  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(0.08, win.height + 0.08, 0.18), win.width * 0.5 + 0.03, 0, 0),
  );
  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(0.035, win.height, 0.04), 0, 0, 0.09),
  );
  addGeometryBucket(
    buckets,
    trimMat,
    place(new THREE.BoxGeometry(win.width, 0.035, 0.04), 0, 0, 0.09),
  );
  addGeometryBucket(
    buckets,
    glassMat,
    place(new THREE.BoxGeometry(win.width, win.height, 0.04), 0, 0, 0.065),
  );
  if (win.hasShutters) {
    const sw = win.width * 0.28;
    addGeometryBucket(
      buckets,
      shutterMat,
      place(new THREE.BoxGeometry(sw, win.height, 0.06), -win.width * 0.64, 0, 0.085),
    );
    addGeometryBucket(
      buckets,
      shutterMat,
      place(new THREE.BoxGeometry(sw, win.height, 0.06), win.width * 0.64, 0, 0.085),
    );
  }
}

function buildCutawayWall(
  side: CutawayWallSide,
  halfW: number,
  halfD: number,
  wallHeight: number,
  wallMat: THREE.Material,
  zocaloMat: THREE.Material | null,
  windows: readonly StageSceneWindowSpec[],
  trimMat: THREE.Material,
  glassMat: THREE.Material,
  shutterMat: THREE.Material,
  floorWallAoMat: THREE.Material,
  registry: DisposableRegistry,
): THREE.Group {
  const wallGroup = new THREE.Group();
  wallGroup.name = `wall_${side}`;
  const thickness = 0.14;
  const isNorthOrSouth = side === 'north' || side === 'south';
  const span = isNorthOrSouth ? halfW * 2 + thickness : halfD * 2 + thickness;
  const wallX = side === 'east' ? halfW : side === 'west' ? -halfW : 0;
  const wallZ = side === 'south' ? halfD : side === 'north' ? -halfD : 0;

  const buckets = new Map<THREE.Material, THREE.BufferGeometry[]>();

  const mainGeo = new THREE.BoxGeometry(
    isNorthOrSouth ? span : thickness,
    wallHeight,
    isNorthOrSouth ? thickness : span,
  );
  mainGeo.translate(wallX, wallHeight * 0.5, wallZ);
  addGeometryBucket(buckets, wallMat, mainGeo);

  const crownGeo = new THREE.BoxGeometry(
    isNorthOrSouth ? span + 0.04 : thickness + 0.05,
    0.06,
    isNorthOrSouth ? thickness + 0.05 : span + 0.04,
  );
  crownGeo.translate(wallX, wallHeight + 0.03, wallZ);
  addGeometryBucket(buckets, trimMat, crownGeo);

  if (zocaloMat) {
    const zocaloH = Math.min(0.62, wallHeight * 0.28);
    const zocaloGeo = new THREE.BoxGeometry(
      isNorthOrSouth ? span + 0.01 : thickness + 0.02,
      zocaloH,
      isNorthOrSouth ? thickness + 0.02 : span + 0.01,
    );
    zocaloGeo.translate(wallX, zocaloH * 0.5, wallZ);
    addGeometryBucket(buckets, zocaloMat, zocaloGeo);

    const zocaloCapGeo = new THREE.BoxGeometry(
      isNorthOrSouth ? span + 0.03 : thickness + 0.04,
      0.05,
      isNorthOrSouth ? thickness + 0.04 : span + 0.03,
    );
    zocaloCapGeo.translate(wallX, zocaloH + 0.025, wallZ);
    addGeometryBucket(buckets, trimMat, zocaloCapGeo);
  } else {
    const baseboardGeo = new THREE.BoxGeometry(
      isNorthOrSouth ? span + 0.02 : thickness + 0.03,
      0.08,
      isNorthOrSouth ? thickness + 0.03 : span + 0.02,
    );
    baseboardGeo.translate(wallX, 0.04, wallZ);
    addGeometryBucket(buckets, trimMat, baseboardGeo);
  }

  for (const win of windows) {
    if (win.wall === side) {
      appendWindowParts(buckets, win, trimMat, glassMat, shutterMat);
    }
  }

  flushGeometryBuckets(wallGroup, buckets, registry);

  const aoDepth = 0.36;
  const aoGeo = registry.trackGeometry(new THREE.PlaneGeometry(span, aoDepth));
  aoGeo.rotateX(-Math.PI / 2);
  const aoMesh = new THREE.Mesh(aoGeo, floorWallAoMat);
  aoMesh.name = `wall_ao_${side}`;
  if (side === 'north') {
    aoMesh.position.set(0, 0.008, -halfD + thickness * 0.5 + aoDepth * 0.5);
  } else if (side === 'south') {
    aoGeo.rotateY(Math.PI);
    aoMesh.position.set(0, 0.008, halfD - thickness * 0.5 - aoDepth * 0.5);
  } else if (side === 'west') {
    aoGeo.rotateY(Math.PI / 2);
    aoMesh.position.set(-halfW + thickness * 0.5 + aoDepth * 0.5, 0.008, 0);
  } else {
    aoGeo.rotateY(-Math.PI / 2);
    aoMesh.position.set(halfW - thickness * 0.5 - aoDepth * 0.5, 0.008, 0);
  }
  wallGroup.add(aoMesh);

  disableShadowsAndHit(wallGroup);
  return wallGroup;
}

function resolveDoorwayWallSide(
  spec: StageSceneDoorway,
  halfW: number,
  halfD: number,
): CutawayWallSide {
  if (
    spec.direction === 'north' ||
    spec.direction === 'south' ||
    spec.direction === 'east' ||
    spec.direction === 'west'
  ) {
    return spec.direction;
  }
  if (spec.position.z >= halfD * 0.5) {
    return 'south';
  }
  const distances: ReadonlyArray<{ readonly side: CutawayWallSide; readonly dist: number }> = [
    { side: 'south', dist: Math.abs(halfD - spec.position.z) },
    { side: 'north', dist: Math.abs(spec.position.z + halfD) },
    { side: 'east', dist: Math.abs(halfW - spec.position.x) },
    { side: 'west', dist: Math.abs(spec.position.x + halfW) },
  ];
  let best = distances[0];
  if (!best) return 'south';
  for (let i = 1; i < distances.length; i += 1) {
    const candidate = distances[i];
    if (candidate && candidate.dist < best.dist) {
      best = candidate;
    }
  }
  return best.side;
}

function createDoorwayProxy(spec: StageSceneDoorway, registry: DisposableRegistry): THREE.Mesh {
  // A room return mat is offset from its authored navigation box. Cover
  // both the strip and the full pulsing halo (0.56 m × 1.26 at peak).
  // Keep its authored height so angled rays to the player's feet pass above it.
  // The map exit retains its deliberately narrow street walk boundary.
  const box = spec.hitBox;
  const { x, y, z } = spec.position;
  const mat = spec.isFrontThreshold && spec.targetKind === 'room' && box.maxY - box.minY < 1;
  return createHitProxy(
    mat ? {
      minX: Math.min(box.minX, x - 0.76), maxX: Math.max(box.maxX, x + 0.76),
      minY: Math.min(box.minY, y), maxY: Math.min(box.maxY, y + 0.06),
      minZ: Math.min(box.minZ, z - 0.72), maxZ: Math.max(box.maxZ, z + 0.72),
    } : box,
    { kind: 'doorway', id: spec.id },
    2,
    registry,
  );
}

function buildDoorway(
  spec: StageSceneDoorway,
  wallSide: CutawayWallSide,
  isLowProfileThreshold: boolean,
  frameMat: THREE.Material,
  panelMat: THREE.Material,
  registry: DisposableRegistry,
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

  const panelPivot = new THREE.Group();
  const highlightEmissive = resolveBeaconColors().diamondEmissive;
  const doorPanelMat = registry.trackMaterial(
    panelMat instanceof THREE.MeshStandardMaterial
      ? panelMat.clone()
      : new THREE.MeshStandardMaterial({ roughness: 0.65 }),
  );
  if (doorPanelMat instanceof THREE.MeshStandardMaterial) {
    doorPanelMat.emissive.copy(highlightEmissive);
    doorPanelMat.emissiveIntensity = 0;
  }

  if (isLowProfileThreshold) {
    const stripGeo = new THREE.BoxGeometry(boxW, 0.04, Math.max(0.28, frameDepth));
    stripGeo.translate(0, 0.02, 0);
    const bollardOffsetX = boxW * 0.5 - 0.06;
    const leftBollard = new THREE.BoxGeometry(0.1, 0.28, 0.14);
    leftBollard.translate(-bollardOffsetX, 0.14, 0);
    const rightBollard = new THREE.BoxGeometry(0.1, 0.28, 0.14);
    rightBollard.translate(bollardOffsetX, 0.14, 0);
    const leftCap = new THREE.BoxGeometry(0.12, 0.04, 0.16);
    leftCap.translate(-bollardOffsetX, 0.3, 0);
    const rightCap = new THREE.BoxGeometry(0.12, 0.04, 0.16);
    rightCap.translate(bollardOffsetX, 0.3, 0);

    const frameMesh = new THREE.Mesh(
      registry.trackGeometry(
        mergeUniformParts([stripGeo, leftBollard, rightBollard, leftCap, rightCap]),
      ),
      frameMat,
    );
    visualGroup.add(frameMesh);

    panelPivot.position.set(0, 0, 0);
    const plateW = Math.max(0.45, boxW - 0.24);
    const plateMesh = new THREE.Mesh(
      registry.trackGeometry(new THREE.BoxGeometry(plateW, 0.03, 0.24)),
      doorPanelMat,
    );
    plateMesh.position.set(0, 0.035, 0);
    panelPivot.add(plateMesh);
    visualGroup.add(panelPivot);

    configureInteractiveVisualGroup(
      visualGroup,
      { kind: 'doorway', id: spec.id },
      2,
      true,
      registry,
    );
  } else {
    const lintelGeo = new THREE.BoxGeometry(boxW, 0.14, frameDepth);
    lintelGeo.translate(0, boxH - 0.07, 0);
    const leftJambGeo = new THREE.BoxGeometry(0.1, boxH, frameDepth);
    leftJambGeo.translate(-boxW * 0.5 + 0.05, boxH * 0.5, 0);
    const rightJambGeo = new THREE.BoxGeometry(0.1, boxH, frameDepth);
    rightJambGeo.translate(boxW * 0.5 - 0.05, boxH * 0.5, 0);

    const frameMesh = new THREE.Mesh(
      registry.trackGeometry(mergeUniformParts([lintelGeo, leftJambGeo, rightJambGeo])),
      frameMat,
    );
    visualGroup.add(frameMesh);

    panelPivot.position.set(-boxW * 0.5 + 0.1, 0, 0);

    const panelW = Math.max(0.45, boxW - 0.2);
    const panelMesh = new THREE.Mesh(
      registry.trackGeometry(new THREE.BoxGeometry(panelW, boxH - 0.14, 0.08)),
      doorPanelMat,
    );
    panelMesh.position.set(panelW * 0.5, (boxH - 0.14) * 0.5, 0);
    panelPivot.add(panelMesh);
    visualGroup.add(panelPivot);

    configureInteractiveVisualGroup(
      visualGroup,
      { kind: 'doorway', id: spec.id },
      2,
      true,
      registry,
    );
    visualGroup.traverse((obj) => {
      if (isMesh(obj)) {
        getUserData(obj)['occludable'] = true;
      }
    });
  }
  group.add(visualGroup);

  const hitProxy = createDoorwayProxy(spec, registry);
  group.add(hitProxy);

  return {
    spec,
    wallSide,
    isLowProfileThreshold,
    group,
    visualGroup,
    panelPivot,
    hitProxy,
    highlightMaterial: doorPanelMat instanceof THREE.MeshStandardMaterial ? doorPanelMat : null,
    open: false,
    highlighted: false,
  };
}

function propOverlapsNpcAnchor(
  bounds3d: StageWorldBox3,
  npcs: readonly StageSceneNpcAnchor[],
): boolean {
  const width = bounds3d.maxX - bounds3d.minX;
  const depth = bounds3d.maxZ - bounds3d.minZ;
  if (width > 1.2 || depth > 1.2) {
    return false;
  }
  const margin = 0.2;
  for (const npc of npcs) {
    if (
      npc.position.x >= bounds3d.minX - margin &&
      npc.position.x <= bounds3d.maxX + margin &&
      npc.position.z >= bounds3d.minZ - margin &&
      npc.position.z <= bounds3d.maxZ + margin
    ) {
      return true;
    }
  }
  return false;
}

const WALL_FIXTURE_KEYWORDS = [
  'window',
  'painting',
  'picture',
  'portrait',
  'mirror',
  'television',
  'balcony',
  'niche',
  'poster',
  'wall',
] as const;

function matchesShellWindow(
  spec: StageScenePropPlacement,
  shellWindows: readonly StageSceneWindowSpec[],
): boolean {
  if (spec.modelId !== null) return false;
  const key = (spec.itemId ?? spec.id).toLowerCase();
  const idKey = spec.id.toLowerCase();
  const fullKey = `${spec.id} ${spec.itemId ?? ''} ${spec.touchAreaId ?? ''}`.toLowerCase();
  const cx = (spec.bounds3d.minX + spec.bounds3d.maxX) * 0.5;
  const cy = (spec.bounds3d.minY + spec.bounds3d.maxY) * 0.5;
  const cz = (spec.bounds3d.minZ + spec.bounds3d.maxZ) * 0.5;

  for (const win of shellWindows) {
    if (
      win.touchAreaId !== undefined &&
      (win.touchAreaId === spec.touchAreaId || win.touchAreaId === spec.id) &&
      (spec.displayKind === 'architecture' || key.includes('window') || idKey.includes('window'))
    ) {
      return true;
    }
    if (
      fullKey.includes('window') &&
      Math.abs(cx - win.position.x) <= 0.35 &&
      Math.abs(cy - win.position.y) <= 0.35 &&
      Math.abs(cz - win.position.z) <= 0.35
    ) {
      return true;
    }
  }
  return false;
}

function isHitOnlyArchitecturalProp(
  spec: StageScenePropPlacement,
  shell: StageSceneShell,
  builtWallSides: ReadonlySet<CutawayWallSide>,
  npcs: readonly StageSceneNpcAnchor[],
): boolean {
  if (spec.modelId !== null) return false;
  if (matchesShellWindow(spec, shell.windows ?? [])) return true;
  if (propOverlapsNpcAnchor(spec.bounds3d, npcs)) return true;

  if (spec.displayKind === 'architecture' && (spec.touchAreaId !== null || spec.itemId !== null)) {
    const idKey = spec.id.toLowerCase();
    const idTokens = new Set(idKey.split(/[^a-z0-9]+/).filter(Boolean));
    const itemKey = (spec.itemId ?? '').toLowerCase();
    const itemTokens = new Set(itemKey.split(/[^a-z0-9]+/).filter(Boolean));
    const boxW = Math.max(0.04, spec.bounds3d.maxX - spec.bounds3d.minX);
    const boxH = Math.max(0.04, spec.bounds3d.maxY - spec.bounds3d.minY);

    if (
      builtWallSides.has('north') &&
      (idTokens.has('facade') ||
        itemTokens.has('facade') ||
        ((itemTokens.has('house') || idTokens.has('house')) && boxW >= 2.0 && boxH >= 1.8))
    ) {
      return true;
    }

    if (
      idKey.includes('room_space') ||
      itemKey.includes('room_space') ||
      (boxH <= 0.16 &&
        (idTokens.has('bedroom') ||
          idTokens.has('bathroom') ||
          itemTokens.has('bedroom') ||
          itemTokens.has('bathroom')))
    ) {
      return true;
    }

    if (idTokens.has('area')) {
      return true;
    }
  }

  return false;
}

function resolvePropWallSide(
  spec: StageScenePropPlacement,
  shell: StageSceneShell,
  builtWallSides: ReadonlySet<CutawayWallSide>,
): CutawayWallSide | null {
  const sg = (spec.surfaceGroup ?? '').toLowerCase();
  if (sg.includes('north_wall') || sg.includes('upper_facade') || sg.includes('back_wall')) {
    return builtWallSides.has('north') ? 'north' : null;
  }
  if (sg.includes('south_wall')) {
    return builtWallSides.has('south') ? 'south' : null;
  }
  if (sg.includes('west_wall')) {
    return builtWallSides.has('west') ? 'west' : null;
  }
  if (sg.includes('east_wall')) {
    return builtWallSides.has('east') ? 'east' : null;
  }
  if (sg.includes('wall')) {
    const candidates: ReadonlyArray<{ readonly side: CutawayWallSide; readonly dist: number }> = [
      { side: 'north', dist: Math.abs(spec.bounds3d.minZ - -shell.halfD) },
      { side: 'south', dist: Math.abs(spec.bounds3d.maxZ - shell.halfD) },
      { side: 'west', dist: Math.abs(spec.bounds3d.minX - -shell.halfW) },
      { side: 'east', dist: Math.abs(spec.bounds3d.maxX - shell.halfW) },
    ];
    let bestSide: CutawayWallSide | null = null;
    let bestDist = Infinity;
    for (const candidate of candidates) {
      if (!builtWallSides.has(candidate.side)) continue;
      if (candidate.dist <= 0.35 && candidate.dist < bestDist) {
        bestDist = candidate.dist;
        bestSide = candidate.side;
      }
    }
    return bestSide;
  }

  const key = (spec.itemId ?? spec.id).toLowerCase();
  const idKey = spec.id.toLowerCase();
  if ((idKey.includes('facade') || key.includes('facade')) && spec.position.z < 0 && builtWallSides.has('north')) {
    return 'north';
  }

  if (sg.length > 0) {
    return null;
  }

  if (spec.bounds3d.minY < 0.7) {
    return null;
  }
  if (!WALL_FIXTURE_KEYWORDS.some((kw) => key.includes(kw) || idKey.includes(kw))) {
    return null;
  }

  const dz = spec.bounds3d.maxZ - spec.bounds3d.minZ;
  const dx = spec.bounds3d.maxX - spec.bounds3d.minX;
  const flushCandidates: ReadonlyArray<{
    readonly side: CutawayWallSide;
    readonly dist: number;
    readonly depth: number;
  }> = [
    { side: 'north', dist: Math.abs(spec.bounds3d.minZ - -shell.halfD), depth: dz },
    { side: 'south', dist: Math.abs(spec.bounds3d.maxZ - shell.halfD), depth: dz },
    { side: 'west', dist: Math.abs(spec.bounds3d.minX - -shell.halfW), depth: dx },
    { side: 'east', dist: Math.abs(spec.bounds3d.maxX - shell.halfW), depth: dx },
  ];
  let bestSide: CutawayWallSide | null = null;
  let bestDist = Infinity;
  for (const candidate of flushCandidates) {
    if (!builtWallSides.has(candidate.side)) continue;
    if (candidate.dist <= 0.22 && candidate.depth <= 0.35 && candidate.dist < bestDist) {
      bestDist = candidate.dist;
      bestSide = candidate.side;
    }
  }
  return bestSide;
}

function buildPropEntry(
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
  shadowsEnabled = false,
  forcedHitOnly = false,
): {
  entry: BuiltPropEntry;
  isOccludable: boolean;
  isHitOnly: boolean;
  wallAttachment: { readonly side: CutawayWallSide; readonly object: THREE.Object3D } | null;
} {
  const group = new THREE.Group();
  group.name = `prop_${spec.id}`;
  const targetId = spec.itemId ?? spec.touchAreaId ?? spec.id;

  const boxH = Math.max(0.04, spec.bounds3d.maxY - spec.bounds3d.minY);
  const wallSide = resolvePropWallSide(spec, shell, builtWallSides);
  let isOccludable = wallSide === null && boxH >= 1.15;
  let isHitOnly = false;
  let wallAttachment: { readonly side: CutawayWallSide; readonly object: THREE.Object3D } | null = null;

  const gltf = !forcedHitOnly && spec.modelId ? modelLookup(spec.modelId) : null;
  let animatedSetup: {
    readonly kind: NonNullable<ReturnType<typeof resolveAnimalKind>>;
    readonly clonedScene: THREE.Object3D;
    readonly visualGroup: THREE.Group;
    readonly scale: number;
    readonly animations: readonly THREE.AnimationClip[];
  } | null = null;

  if (gltf) {
    const visualGroup = new THREE.Group();
    const skinned = hasSkinnedMesh(gltf.scene);
    const clone = skinned ? SkeletonUtils.clone(gltf.scene) : gltf.scene.clone(true);
    clone.traverse((obj) => {
      if (isSkinnedMesh(obj)) {
        obj.frustumCulled = false;
      }
      if (!isMesh(obj)) return;
      obj.castShadow = shadowsEnabled;
      obj.receiveShadow = shadowsEnabled;
      if (isOccludable) {
        const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
        const clonedMats = mats.map((m) => {
          const clonedMat = m.clone();
          getUserData(clonedMat)['isSharedGlbAsset'] = false;
          return registry.trackMaterial(clonedMat);
        });
        obj.material = Array.isArray(obj.material) ? clonedMats : (clonedMats[0] ?? obj.material);
      }
    });
    registry.trackObjectTree(clone);

    clone.updateMatrixWorld(true);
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
    configureInteractiveVisualGroup(
      visualGroup,
      { kind: 'item', id: targetId },
      3,
      spec.interactive,
      registry,
      shadowsEnabled,
    );
    group.add(visualGroup);
    if (wallSide !== null) {
      isOccludable = false;
      wallAttachment = { side: wallSide, object: visualGroup };
    }

    const animalKind = resolveAnimalKind(spec.modelId);
    if (animalKind !== null && isAnimatedAnimalGltf(spec.modelId, gltf)) {
      const footRadius = Math.max(
        spec.bounds3d.maxX - spec.bounds3d.minX,
        spec.bounds3d.maxZ - spec.bounds3d.minZ,
      ) * 0.48;
      const animalShadowGeo = registry.trackGeometry(
        new THREE.CircleGeometry(Math.max(0.14, Math.min(0.32, footRadius)), 14),
      );
      animalShadowGeo.rotateX(-Math.PI / 2);
      const animalShadowMesh = new THREE.Mesh(
        animalShadowGeo,
        createContactShadowMaterial(registry, 0.46, -1),
      );
      animalShadowMesh.position.set(0, 0.009, 0);
      animalShadowMesh.castShadow = false;
      animalShadowMesh.receiveShadow = false;
      getUserData(animalShadowMesh)['hitDisabled'] = true;
      visualGroup.add(animalShadowMesh);

      animatedSetup = {
        kind: animalKind,
        clonedScene: clone,
        visualGroup,
        scale,
        animations: gltf.animations,
      };
    }
  } else if (forcedHitOnly || isHitOnlyArchitecturalProp(spec, shell, builtWallSides, npcs)) {
    // Keep only the Layer-1 hitbox proxy for hit-only architectural zones,
    // shell-backed facades/windows, and NPC-spot props.
    isOccludable = false;
    isHitOnly = true;
  } else {
    const visualGroup = buildProceduralPropVisual(
      spec,
      isOccludable,
      registry,
      paletteOverrides,
      shell,
    );
    configureInteractiveVisualGroup(
      visualGroup,
      { kind: 'item', id: targetId },
      3,
      spec.interactive,
      registry,
      shadowsEnabled,
    );
    group.add(visualGroup);
    if (wallSide !== null) {
      isOccludable = false;
      wallAttachment = { side: wallSide, object: visualGroup };
    }
  }

  const hitProxy = createHitProxy(
    spec.hitBox,
    { kind: 'item', id: targetId },
    3,
    registry,
  );
  // The room vocabulary marker spans a patch of floor, not a solid
  // object behind the player. Keep it tappable on exposed floor only.
  if (spec.id.endsWith('_room_space')) getUserData(hitProxy)['floorMarker'] = true;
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

  const animal = animatedSetup
    ? createAnimalPropController({
        spec,
        kind: animatedSetup.kind,
        clonedScene: animatedSetup.clonedScene,
        visualGroup: animatedSetup.visualGroup,
        propGroup: group,
        hitProxy,
        scale: animatedSetup.scale,
        animations: animatedSetup.animations,
        descriptor,
        getFloorY,
        instanceIndex: animalInstanceIndex,
      })
    : null;

  return {
    entry: {
      spec,
      group,
      hitProxy,
      basePosition: new THREE.Vector3(0, 0, 0),
      beaconPos,
      floorY,
      animal,
      resolvedTargetId: targetId,
    },
    isOccludable,
    isHitOnly,
    wallAttachment,
  };
}

function shouldCastPropContactShadow(
  spec: StageScenePropPlacement,
  floorY: number,
  isHitOnly: boolean,
  wallAttachment: { readonly side: CutawayWallSide; readonly object: THREE.Object3D } | null,
  animal: AnimalPropController | null,
): boolean {
  if (isHitOnly || wallAttachment !== null || animal !== null) return false;
  if (Math.abs(spec.bounds3d.minY - floorY) > 0.06) return false;
  const w = spec.bounds3d.maxX - spec.bounds3d.minX;
  const d = spec.bounds3d.maxZ - spec.bounds3d.minZ;
  if (w < 0.25 || d < 0.25) return false;
  const key = `${spec.id} ${spec.itemId ?? ''}`.toLowerCase();
  if (key.includes('rug') || key.includes('room_space') || key.includes('ball')) {
    return false;
  }
  return true;
}

export function buildSceneFromDescriptor(
  descriptor: StageSceneDescriptor,
  modelLookup: (modelId: string) => GLTF | null,
  registry: DisposableRegistry,
  paletteOverrides?: ThreeTownStagePaletteOverrides,
  options?: BuildSceneOptions,
): BuiltScene {
  const familyHouseScene = buildFamilyHouseScene(
    descriptor,
    modelLookup,
    registry,
    paletteOverrides,
    options,
    {
      createDoorwayProxy,
      buildFloorYFn,
      configureInteractiveVisualGroup,
      resolveDoorwayWallSide,
      buildPropEntry,
      shouldCastPropContactShadow,
    },
  );
  if (familyHouseScene) {
    return familyHouseScene;
  }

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

  // Batch static floor, plinth, and elevation accents by material
  const floorBuckets = new Map<THREE.Material, THREE.BufferGeometry[]>();
  const floorW = shell.halfW * 2;
  const floorD = shell.halfD * 2;

  const plinthGeo = new THREE.BoxGeometry(floorW + 0.24, 0.24, floorD + 0.24);
  plinthGeo.translate(0, -0.14, 0);
  addGeometryBucket(floorBuckets, plinthMat, plinthGeo);

  const floorGeo = new THREE.BoxGeometry(floorW, 0.04, floorD);
  floorGeo.translate(0, -0.02, 0);
  addGeometryBucket(floorBuckets, floorMat, floorGeo);

  if (shell.floorAccentMaterial && descriptor.elevationZones.length > 0) {
    const accentMat = createMaterialForPreset(shell.floorAccentMaterial, registry, paletteOverrides);
    for (const zone of descriptor.elevationZones) {
      const zw = Math.max(0.2, zone.maxX - zone.minX);
      const zd = Math.max(0.2, zone.maxZ - zone.minZ);
      const zoneGeo = new THREE.BoxGeometry(zw, Math.max(0.04, zone.y), zd);
      zoneGeo.translate(
        (zone.minX + zone.maxX) * 0.5,
        zone.y * 0.5,
        (zone.minZ + zone.maxZ) * 0.5,
      );
      addGeometryBucket(floorBuckets, accentMat, zoneGeo);

      const curbGeo = new THREE.BoxGeometry(zw + 0.04, 0.05, 0.08);
      curbGeo.translate((zone.minX + zone.maxX) * 0.5, zone.y - 0.02, zone.maxZ + 0.02);
      addGeometryBucket(floorBuckets, trimMat, curbGeo);
    }
  }

  const floorGroup = new THREE.Group();
  flushGeometryBuckets(floorGroup, floorBuckets, registry);
  disableShadowsAndHit(floorGroup);
  group.add(floorGroup);

  // Cutaway perimeter walls (with attached windows merged per material inside each wall)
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

  const shellWindows = shell.windows ?? [];
  const floorWallAoMat = createFloorWallAoMaterial(registry);
  for (const entry of sides) {
    if (!entry.enabled) continue;
    const wall = buildCutawayWall(
      entry.side,
      shell.halfW,
      shell.halfD,
      shell.wallHeight,
      wallMat,
      zocaloMat,
      shellWindows,
      trimMat,
      glassMat,
      shutterMat,
      floorWallAoMat,
      registry,
    );
    group.add(wall);
    cutawayWalls.push({ side: entry.side, object: wall });
  }

  // Fallback for windows referencing a wall side that was omitted
  const strayBuckets = new Map<THREE.Material, THREE.BufferGeometry[]>();
  const builtSides = new Set(cutawayWalls.map((w) => w.side));
  for (const win of shellWindows) {
    if (!builtSides.has(win.wall)) {
      appendWindowParts(strayBuckets, win, trimMat, glassMat, shutterMat);
    }
  }
  if (strayBuckets.size > 0) {
    const strayGroup = new THREE.Group();
    flushGeometryBuckets(strayGroup, strayBuckets, registry);
    disableShadowsAndHit(strayGroup);
    group.add(strayGroup);
  }

  // Doorways
  const doorways: BuiltDoorwayEntry[] = [];
  const doorwaysById = new Map<string, BuiltDoorwayEntry>();
  const doorwayWallVisuals: { side: CutawayWallSide; object: THREE.Object3D }[] = [];
  for (const doorwaySpec of descriptor.doorways) {
    const wallSide = resolveDoorwayWallSide(doorwaySpec, shell.halfW, shell.halfD);
    const isLowProfileThreshold = !builtSides.has(wallSide);
    const entry = buildDoorway(
      doorwaySpec,
      wallSide,
      isLowProfileThreshold,
      trimMat,
      shutterMat,
      registry,
    );
    doorways.push(entry);
    doorwaysById.set(doorwaySpec.id, entry);
    doorwayWallVisuals.push({ side: entry.wallSide, object: entry.visualGroup });
    group.add(entry.group);
  }

  // Props
  const props: BuiltPropEntry[] = [];
  const propsById = new Map<string, BuiltPropEntry>();
  const occludableProps: THREE.Object3D[] = [];
  const wallAttachedVisuals: { side: CutawayWallSide; object: THREE.Object3D }[] = [];
  const animals: AnimalPropController[] = [];
  const propShadowGeos: THREE.BufferGeometry[] = [];

  for (const propSpec of descriptor.props) {
    const { entry, isOccludable, isHitOnly, wallAttachment } = buildPropEntry(
      propSpec,
      descriptor,
      shell,
      builtSides,
      descriptor.npcs,
      modelLookup,
      getFloorY,
      registry,
      animals.length,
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
    if (wallAttachment) {
      wallAttachedVisuals.push(wallAttachment);
    }
    if (entry.animal) {
      animals.push(entry.animal);
    }
    if (shouldCastPropContactShadow(propSpec, entry.floorY, isHitOnly, wallAttachment, entry.animal)) {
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
    disableShadowsAndHit(shadowMesh);
    group.add(shadowMesh);
  }

  if (shell.kind !== 'outdoor' && shell.atmosphere === 'warm_interior_day' && shellWindows.length > 0) {
    const sunPatchGeos: THREE.BufferGeometry[] = [];
    for (const win of shellWindows) {
      if (win.wall !== 'north' && win.wall !== 'west') continue;
      const patchGeo = new THREE.PlaneGeometry(win.width * 1.15, 1.65);
      patchGeo.rotateX(-Math.PI / 2);
      if (win.wall === 'north') {
        patchGeo.translate(win.position.x, 0.009, win.position.z + 0.98);
      } else {
        patchGeo.rotateY(Math.PI / 2);
        patchGeo.translate(win.position.x + 0.98, 0.009, win.position.z);
      }
      sunPatchGeos.push(patchGeo);
    }
    if (sunPatchGeos.length > 0) {
      const mergedPatches = registry.trackGeometry(mergeUniformParts(sunPatchGeos));
      const patchMesh = new THREE.Mesh(mergedPatches, createSunPatchMaterial(registry));
      patchMesh.name = 'window_sun_patches';
      disableShadowsAndHit(patchMesh);
      group.add(patchMesh);
    }
  }

  return {
    descriptor,
    group,
    cutawayWalls,
    doorwayWallVisuals,
    wallAttachedVisuals,
    occludableProps,
    doorways,
    doorwaysById,
    props,
    propsById,
    animals,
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

  const props: StageScenePropPlacement[] = snapshot.items.filter((item) => !item.id.startsWith('guide:actor:')).map((item, index) => {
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
