import {
  TOWN_STAGE_CONTRACT_VERSION,
  type CharacterAppearance,
  type TownStageSnapshot,
  type TownStageViewport,
} from '@coqui/contracts';
import * as THREE from 'three';
import type {
  StageSceneDescriptor,
  ThreeTownStageRendererAdapter,
  ThreeTownStageRendererFactory,
} from '../src/index.ts';

export interface MockRendererStats {
  renderCount: number;
  lastDrawCalls: number;
  lastTriangles: number;
  readonly activeGeometries: Set<THREE.BufferGeometry>;
  readonly activeMaterials: Set<THREE.Material>;
  readonly activeTextures: Set<THREE.Texture>;
  readonly renderHistory: Array<{ readonly calls: number; readonly triangles: number }>;
  contextLost: boolean;
  forceContextLostCalled: boolean;
  lastAntialiasOption: boolean | null;
  disposed: boolean;
}

export interface MockRendererHandle {
  readonly createRenderer: ThreeTownStageRendererFactory;
  readonly stats: MockRendererStats;
  readonly getAdapter: () => ThreeTownStageRendererAdapter | null;
}

type DisposableGpuObject = THREE.BufferGeometry | THREE.Material | THREE.Texture;

function trackDisposable<T extends DisposableGpuObject>(
  item: T,
  activeSet: Set<T>,
  watchedSet: WeakSet<object>,
): void {
  activeSet.add(item);
  if (watchedSet.has(item)) return;
  watchedSet.add(item);
  (item as { addEventListener(type: 'dispose', listener: () => void): void }).addEventListener(
    'dispose',
    () => {
      activeSet.delete(item);
    },
  );
}

function collectSceneGpuObjects(
  root: THREE.Object3D,
  camera: THREE.Object3D | undefined,
  stats: MockRendererStats,
  watched: WeakSet<object>,
): { calls: number; triangles: number } {
  let calls = 0;
  let triangles = 0;

  const visit = (obj: THREE.Object3D, parentVisible: boolean): void => {
    const isVisible = parentVisible && obj.visible;
    if ('isMesh' in obj && (obj as { isMesh?: unknown }).isMesh === true) {
      const mesh = obj as THREE.Mesh;
      trackDisposable(mesh.geometry, stats.activeGeometries, watched);
      const mats = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
      for (const mat of mats) {
        trackDisposable(mat, stats.activeMaterials, watched);
        if (mat instanceof THREE.MeshStandardMaterial || mat instanceof THREE.MeshPhysicalMaterial) {
          for (const tex of [mat.map, mat.bumpMap, mat.roughnessMap, mat.normalMap, mat.emissiveMap]) {
            if (tex) trackDisposable(tex, stats.activeTextures, watched);
          }
        } else if (mat instanceof THREE.MeshBasicMaterial && mat.map) {
          trackDisposable(mat.map, stats.activeTextures, watched);
        }
      }

      const layerMatches = camera ? camera.layers.test(mesh.layers) : true;
      if (isVisible && layerMatches) {
        calls += 1;
        const idx = mesh.geometry.index;
        if (idx) {
          triangles += Math.floor(idx.count / 3);
        } else if (mesh.geometry.hasAttribute('position')) {
          const pos = mesh.geometry.getAttribute('position');
          triangles += Math.floor(pos.count / 3);
        }
      }
    }

    for (const child of obj.children) {
      visit(child, isVisible);
    }
  };

  visit(root, true);
  return { calls, triangles };
}

export function createMockRendererHandle(): MockRendererHandle {
  const watched = new WeakSet<object>();
  const stats: MockRendererStats = {
    renderCount: 0,
    lastDrawCalls: 0,
    lastTriangles: 0,
    activeGeometries: new Set(),
    activeMaterials: new Set(),
    activeTextures: new Set(),
    renderHistory: [],
    contextLost: false,
    forceContextLostCalled: false,
    lastAntialiasOption: null,
    disposed: false,
  };
  let currentAdapter: ThreeTownStageRendererAdapter | null = null;

  const createRenderer: ThreeTownStageRendererFactory = (canvas, options) => {
    let pixelRatio = 1;
    stats.lastAntialiasOption = options.antialias;
    const adapter: ThreeTownStageRendererAdapter = {
      domElement: canvas,
      shadowMap: { enabled: false },
      toneMapping: THREE.NoToneMapping,
      toneMappingExposure: 1,
      info: {
        get render() {
          return {
            calls: stats.lastDrawCalls,
            triangles: stats.lastTriangles,
          };
        },
        get memory() {
          return {
            geometries: stats.activeGeometries.size,
            textures: stats.activeTextures.size,
          };
        },
      },
      setPixelRatio(value: number): void {
        pixelRatio = value;
      },
      getPixelRatio(): number {
        return pixelRatio;
      },
      setSize(width: number, height: number): void {
        canvas.width = Math.max(1, Math.round(width * pixelRatio));
        canvas.height = Math.max(1, Math.round(height * pixelRatio));
      },
      getContext(): { isContextLost(): boolean } {
        return {
          isContextLost: () => stats.contextLost,
        };
      },
      forceContextLoss(): void {
        stats.forceContextLostCalled = true;
      },
      render(scene: THREE.Object3D, camera: THREE.Object3D): void {
        if (stats.contextLost || stats.disposed) return;
        scene.updateMatrixWorld();
        const measured = collectSceneGpuObjects(scene, camera, stats, watched);
        stats.renderCount += 1;
        stats.lastDrawCalls = measured.calls;
        stats.lastTriangles = measured.triangles;
        stats.renderHistory.push(measured);
      },
      dispose(): void {
        stats.disposed = true;
      },
    };
    currentAdapter = adapter;
    return adapter;
  };

  return {
    createRenderer,
    stats,
    getAdapter: () => currentAdapter,
  };
}

export const DEFAULT_APPEARANCE: CharacterAppearance = {
  sex: 'female',
  bodyId: 'body_kid_overalls_walking',
  skinToneId: 'skin_warm',
  hairId: 'hair_curly_afro',
  hairColorId: 'hair_dark_brown',
  primaryColorId: 'shirt_teal',
  accentColorId: 'accent_gold',
  gearIds: [],
};

export const DEFAULT_VIEWPORT: TownStageViewport = {
  width: 800,
  height: 600,
  devicePixelRatio: 2,
};

export function makeTestSnapshot(overrides: Partial<TownStageSnapshot> = {}): TownStageSnapshot {
  return {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: 'test_living',
    buildingId: 'family_house',
    roomId: 'living',
    timeBlock: 'morning',
    actors: [
      {
        id: 'player',
        kind: 'player',
        position: { x: 108, y: 281 },
        heading: 0,
        animation: 'idle',
        appearance: DEFAULT_APPEARANCE,
      },
      {
        id: 'mama',
        kind: 'npc',
        position: { x: 64, y: 240 },
        heading: 0,
        animation: 'idle',
        appearance: null,
      },
    ],
    items: [
      {
        id: 'sofa',
        position: null,
        state: 'normal',
      },
      {
        id: 'tall_pillar',
        position: null,
        state: 'highlighted',
      },
    ],
    doorways: [
      {
        id: 'door_to_kitchen',
        open: false,
        highlighted: false,
      },
    ],
    camera: { mode: 'follow', actorId: 'player' },
    reducedMotion: false,
    ...overrides,
  };
}

export function makeTestSceneDescriptor(
  sceneId = 'test_living',
  overrides: Partial<StageSceneDescriptor> = {},
): StageSceneDescriptor {
  const halfW = 3.5;
  const halfD = 3.0;
  return {
    schemaVersion: 1,
    id: sceneId,
    buildingId: 'family_house',
    level: 'a1',
    sourceKind: 'authored_3d',
    floorSpace: {
      minLx: 20,
      maxLx: 196,
      minLy: 194,
      maxLy: 368,
      minWx: -halfW,
      maxWx: halfW,
      minWz: -halfD,
      maxWz: halfD,
    },
    shell: {
      kind: 'home',
      halfW,
      halfD,
      wallHeight: 3.1,
      floorMaterial: 'terracotta_tile',
      wallMaterial: 'interior_plaster',
      wallBaseMaterial: 'navy_zocalo',
      trimMaterial: 'cream_trim',
      plinthMaterial: 'plinth_stone',
      atmosphere: 'warm_interior_day',
    },
    spawn: { x: 0, y: 0, z: 0 },
    walkBounds: { minX: -3.1, maxX: 3.1, minZ: -2.6, maxZ: 2.6 },
    elevationZones: [],
    spots: {},
    obstacles: [
      { id: 'obs_center_table', minX: -0.45, maxX: 0.45, minZ: -1.65, maxZ: -0.95 },
    ],
    doorways: [
      {
        id: 'door_to_kitchen',
        targetKind: 'room',
        targetRoomId: 'test_kitchen',
        direction: 'north',
        labelKey: null,
        position: { x: -1.6, y: 0, z: -halfD + 0.1 },
        rotationY: 0,
        walkTo: { x: -1.6, y: 0, z: -2.0 },
        arrival: { x: -1.6, y: 0, z: -2.0 },
        hitBox: {
          minX: -2.15,
          minY: 0,
          minZ: -halfD,
          maxX: -1.05,
          maxY: 2.1,
          maxZ: -halfD + 0.4,
        },
      },
    ],
    props: [
      {
        id: 'sofa',
        touchAreaId: 'sofa',
        itemId: 'sofa',
        modelId: null,
        displayKind: 'architecture',
        position: { x: 1.6, y: 0, z: -1.4 },
        rotationY: 0,
        bounds3d: {
          minX: 1.1,
          minY: 0,
          minZ: -1.8,
          maxX: 2.1,
          maxY: 0.78,
          maxZ: -1.0,
        },
        hitBox: {
          minX: 1.1,
          minY: 0,
          minZ: -1.8,
          maxX: 2.1,
          maxY: 0.85,
          maxZ: -1.0,
        },
        walkTo: { x: 1.6, y: 0, z: -0.4 },
        faceTarget: { x: 1.6, y: 0.45, z: -1.4 },
        interactive: true,
      },
      {
        id: 'tall_pillar',
        touchAreaId: 'tall_pillar',
        itemId: 'tall_pillar',
        modelId: null,
        displayKind: 'architecture',
        position: { x: 1.2, y: 0, z: 1.2 },
        rotationY: 0,
        bounds3d: {
          minX: 0.8,
          minY: 0,
          minZ: 0.8,
          maxX: 1.6,
          maxY: 2.2,
          maxZ: 1.6,
        },
        hitBox: {
          minX: 0.8,
          minY: 0,
          minZ: 0.8,
          maxX: 1.6,
          maxY: 2.2,
          maxZ: 1.6,
        },
        walkTo: { x: 0.3, y: 0, z: 1.2 },
        faceTarget: { x: 1.2, y: 1.0, z: 1.2 },
        interactive: true,
      },
    ],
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
    estimatedArchitectureTriangles: 200,
    estimatedArchitectureDrawCalls: 10,
    ...overrides,
  };
}

export async function flushMicrotasks(): Promise<void> {
  await Promise.resolve();
  await Promise.resolve();
}
