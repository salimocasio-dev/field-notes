import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownStageEvent,
  type TownStageTarget,
} from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import {
  createTownStageFactory,
  type StageBudgetStats,
  type ThreeTownStage,
  type ThreeTownStageRendererAdapter,
} from '../src/index.ts';
import { makeTestSceneDescriptor, makeTestSnapshot } from './helpers.ts';

export interface RoomSwitchSample {
  readonly sceneId: string;
  readonly draws: number;
  readonly geometries: number;
  readonly textures: number;
}

export interface Scenario1Result {
  readonly initialStats: StageBudgetStats;
  readonly initialBackdropIsCanvasTexture: boolean;
  readonly initialPick: TownStageTarget | null;
  readonly contextLostCountAfterLoss: number;
  readonly isContextLostDuringLoss: boolean;
  readonly isContextLostAfterRestore: boolean;
  readonly restoredStats: StageBudgetStats;
  readonly restoredBackdropIsCanvasTexture: boolean;
  readonly restoredBackdropIsFreshInstance: boolean;
  readonly restoredPick: TownStageTarget | null;
  readonly switchSamples: readonly RoomSwitchSample[];
  readonly finalStats: StageBudgetStats;
  readonly finalRendererMemory: { readonly geometries: number; readonly textures: number };
}

export interface Scenario2Result {
  readonly initialGlbStats: StageBudgetStats;
  readonly contextLostCountAfterLoss1: number;
  readonly restoredStats: StageBudgetStats;
  readonly restoredPick: TownStageTarget | null;
  readonly revisitedGlbStats: StageBudgetStats;
  readonly revisitedGlbPick: TownStageTarget | null;
  readonly switchSamples: readonly RoomSwitchSample[];
  readonly contextLostCountAfterLoss2: number;
  readonly rendererDisposedCount: number;
  readonly finalStats: StageBudgetStats;
  readonly finalRendererMemory: { readonly geometries: number; readonly textures: number };
}

export interface TownStageRestoreHarness {
  runScenario1(): Promise<Scenario1Result>;
  runScenario2(): Promise<Scenario2Result>;
}

declare global {
  interface Window {
    townStageRestoreHarness?: TownStageRestoreHarness;
  }
}

interface StageInternals {
  readonly scene?: THREE.Scene | null;
  readonly renderer?: THREE.WebGLRenderer | null;
}

function getStageMount(width: number, height: number): HTMLElement {
  const mount = document.getElementById('stage');
  if (!mount) {
    throw new Error('Missing #stage mount element');
  }
  mount.replaceChildren();
  mount.style.width = `${String(width)}px`;
  mount.style.height = `${String(height)}px`;
  return mount;
}

function nextAnimationFrame(): Promise<void> {
  return new Promise((resolve) => {
    requestAnimationFrame(() => {
      resolve();
    });
  });
}

function nextMacrotask(): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, 0);
  });
}

async function waitForFrames(count = 2): Promise<void> {
  for (let i = 0; i < count; i += 1) {
    await nextAnimationFrame();
  }
}

function waitForStageEvent(
  stage: ThreeTownStage,
  predicate: (event: TownStageEvent) => boolean,
  label: string,
): Promise<TownStageEvent> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      unsub();
      reject(new Error(`Timed out waiting for stage event: ${label}`));
    }, 10_000);
    const unsub = stage.subscribe((evt) => {
      if (predicate(evt)) {
        clearTimeout(timer);
        unsub();
        resolve(evt);
      }
    });
  });
}

function getWebgl2LoseContext(mount: HTMLElement): {
  readonly gl: WebGL2RenderingContext;
  readonly ext: WEBGL_lose_context;
} {
  const canvas = mount.querySelector('canvas');
  if (!canvas) {
    throw new Error('Expected stage canvas element');
  }
  const gl = canvas.getContext('webgl2');
  if (!gl) {
    throw new Error('Expected WebGL2RenderingContext on stage canvas');
  }
  const ext = gl.getExtension('WEBGL_lose_context');
  if (!ext) {
    throw new Error('WEBGL_lose_context extension unavailable');
  }
  return { gl, ext };
}

function makeMinimalGltfDataUrl(): string {
  const gltfJson = {
    asset: { version: '2.0' },
    scene: 0,
    scenes: [{ nodes: [0] }],
    nodes: [{ name: 'Root' }],
  };
  return `data:model/gltf+json;charset=utf-8,${encodeURIComponent(JSON.stringify(gltfJson))}`;
}

function makeSkinnedGltf(withAnimalClips = false): GLTF {
  const root = new THREE.Group();
  const hips = new THREE.Bone();
  hips.name = 'Hips';
  const spine = new THREE.Bone();
  spine.name = 'Spine';
  spine.position.set(0, 0.35, 0);
  const head = new THREE.Bone();
  head.name = 'Head';
  head.position.set(0, 0.35, 0);
  hips.add(spine);
  spine.add(head);

  const geo = new THREE.BoxGeometry(0.42, 0.85, 0.32);
  geo.translate(0, 0.425, 0);
  const posAttr = geo.getAttribute('position');
  const vCount = posAttr.count;
  const skinIndices = new Uint16Array(vCount * 4);
  const skinWeights = new Float32Array(vCount * 4);
  for (let i = 0; i < vCount; i += 1) {
    skinIndices[i * 4] = 0;
    skinWeights[i * 4] = 1;
  }
  geo.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skinIndices, 4));
  geo.setAttribute('skinWeight', new THREE.Float32BufferAttribute(skinWeights, 4));

  const tex = new THREE.DataTexture(
    new Uint8Array([
      210, 175, 130, 255, 195, 160, 120, 255, 180, 145, 110, 255, 165, 135, 100, 255,
    ]),
    2,
    2,
    THREE.RGBAFormat,
  );
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;

  const mat = new THREE.MeshStandardMaterial({ map: tex });
  const mesh = new THREE.SkinnedMesh(geo, mat);
  const skeleton = new THREE.Skeleton([hips, spine, head]);
  mesh.bind(skeleton);
  root.add(hips, mesh);

  const animations: THREE.AnimationClip[] = [];
  if (withAnimalClips) {
    const q0 = new THREE.Quaternion();
    const q1 = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), 0.25);
    const makeClip = (name: string, duration: number): THREE.AnimationClip =>
      new THREE.AnimationClip(name, duration, [
        new THREE.QuaternionKeyframeTrack(
          'Spine.quaternion',
          [0, duration * 0.5, duration],
          [q0.x, q0.y, q0.z, q0.w, q1.x, q1.y, q1.z, q1.w, q0.x, q0.y, q0.z, q0.w],
        ),
      ]);
    animations.push(
      makeClip('idle', 2.0),
      makeClip('stand_up', 1.4),
      makeClip('stand', 1.8),
      makeClip('walk', 1.0),
      makeClip('sit_down', 1.6),
    );
  }

  return {
    scene: root,
    scenes: [root],
    animations,
    cameras: [],
    asset: { version: '2.0' },
    userData: {},
  } as unknown as GLTF;
}

function readSceneBackdrop(stage: ThreeTownStage): THREE.Texture | THREE.Color | null {
  const internals = stage as unknown as StageInternals;
  return internals.scene?.background ?? null;
}

function pickProjectedTarget(stage: ThreeTownStage, target: TownStageTarget): TownStageTarget | null {
  const proj = stage.projectTargetToScreen(target);
  if (!proj || !proj.visible) return null;
  return stage.pickTargetAtScreenPos(proj.x, proj.y);
}

async function runScenario1(): Promise<Scenario1Result> {
  const viewport = { width: 360, height: 800, devicePixelRatio: 2 };
  const mount = getStageMount(viewport.width, viewport.height);
  const minimalDataUrl = makeMinimalGltfDataUrl();

  const factory = createTownStageFactory({
    sceneResolver: (id) => makeTestSceneDescriptor(id),
  });

  const stage = await factory.create(mount, {
    initial: makeTestSnapshot({ sceneId: 'room_front', reducedMotion: false }),
    viewport,
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: () => minimalDataUrl,
  });

  await waitForStageEvent(stage, (e) => e.type === 'ready' && e.sceneId === 'room_front', 'init');
  await waitForFrames(2);

  const initialStats = stage.getStats();
  const initialBackdrop = readSceneBackdrop(stage);
  const initialPick = pickProjectedTarget(stage, { kind: 'item', id: 'sofa' });

  const { gl, ext } = getWebgl2LoseContext(mount);
  const lostPromise = waitForStageEvent(stage, (e) => e.type === 'contextLost', 'contextLost');
  ext.loseContext();
  await lostPromise;
  await nextMacrotask();

  const isContextLostDuringLoss = gl.isContextLost();
  const contextLostCountAfterLoss = stage.getStats().contextLostCount;

  const restoredPromise = waitForStageEvent(
    stage,
    (e) => e.type === 'contextRestored',
    'contextRestored',
  );
  ext.restoreContext();
  await restoredPromise;
  await waitForFrames(2);

  const isContextLostAfterRestore = gl.isContextLost();
  const restoredStats = stage.getStats();
  const restoredBackdrop = readSceneBackdrop(stage);
  const restoredPick = pickProjectedTarget(stage, { kind: 'item', id: 'sofa' });

  const switchSamples: RoomSwitchSample[] = [];
  for (const sceneId of ['room_b', 'room_front', 'room_b', 'room_front'] as const) {
    const readyPromise = waitForStageEvent(
      stage,
      (e) => e.type === 'ready' && e.sceneId === sceneId,
      `ready:${sceneId}`,
    );
    stage.apply(makeTestSnapshot({ sceneId, reducedMotion: false }));
    await readyPromise;
    await waitForFrames(1);
    const s = stage.getStats();
    switchSamples.push({
      sceneId,
      draws: s.draws,
      geometries: s.geometries,
      textures: s.textures,
    });
  }

  const internals = stage as unknown as StageInternals;
  const realRenderer = internals.renderer ?? null;
  stage.dispose();
  await waitForFrames(1);

  return {
    initialStats,
    initialBackdropIsCanvasTexture: initialBackdrop instanceof THREE.CanvasTexture,
    initialPick,
    contextLostCountAfterLoss,
    isContextLostDuringLoss,
    isContextLostAfterRestore,
    restoredStats,
    restoredBackdropIsCanvasTexture: restoredBackdrop instanceof THREE.CanvasTexture,
    restoredBackdropIsFreshInstance:
      restoredBackdrop instanceof THREE.CanvasTexture && restoredBackdrop !== initialBackdrop,
    restoredPick,
    switchSamples,
    finalStats: stage.getStats(),
    finalRendererMemory: {
      geometries: realRenderer?.info.memory.geometries ?? -1,
      textures: realRenderer?.info.memory.textures ?? -1,
    },
  };
}

async function runScenario2(): Promise<Scenario2Result> {
  const viewport = { width: 390, height: 844, devicePixelRatio: 2 };
  const mount = getStageMount(viewport.width, viewport.height);

  let rendererDisposedCount = 0;
  let capturedRenderer: THREE.WebGLRenderer | null = null;

  const factory = createTownStageFactory({
    createRenderer: (canvas, options): ThreeTownStageRendererAdapter => {
      const renderer = new THREE.WebGLRenderer({
        canvas,
        antialias: options.antialias,
        powerPreference: options.powerPreference,
        alpha: false,
      });
      capturedRenderer = renderer;
      return {
        domElement: renderer.domElement,
        shadowMap: renderer.shadowMap,
        get toneMapping() {
          return renderer.toneMapping;
        },
        set toneMapping(value: THREE.ToneMapping) {
          renderer.toneMapping = value;
        },
        get toneMappingExposure() {
          return renderer.toneMappingExposure;
        },
        set toneMappingExposure(value: number) {
          renderer.toneMappingExposure = value;
        },
        info: renderer.info,
        setPixelRatio(value: number): void {
          renderer.setPixelRatio(value);
        },
        getPixelRatio(): number {
          return renderer.getPixelRatio();
        },
        setSize(width: number, height: number, updateStyle?: boolean): void {
          renderer.setSize(width, height, updateStyle);
        },
        getContext(): WebGLRenderingContext | WebGL2RenderingContext {
          return renderer.getContext();
        },
        render(scene: THREE.Object3D, camera: THREE.Camera): void {
          renderer.render(scene, camera);
        },
        forceContextLoss(): void {
          renderer.forceContextLoss();
        },
        dispose(): void {
          rendererDisposedCount += 1;
          renderer.dispose();
        },
      };
    },
    sceneResolver: (id) => {
      const base = makeTestSceneDescriptor(id);
      if (id === 'room_glb') {
        return {
          ...base,
          props: [
            ...base.props,
            {
              id: 'glb_skinned_prop',
              touchAreaId: null,
              itemId: 'glb_skinned_prop',
              modelId: 'skinned_prop',
              displayKind: 'glb',
              position: { x: -1.5, y: 0, z: 1.5 },
              rotationY: 0,
              bounds3d: { minX: -1.8, minY: 0, minZ: 1.2, maxX: -1.2, maxY: 0.85, maxZ: 1.8 },
              hitBox: { minX: -1.8, minY: 0, minZ: 1.2, maxX: -1.2, maxY: 0.9, maxZ: 1.8 },
              walkTo: null,
              faceTarget: { x: -1.5, y: 0.4, z: 1.5 },
              interactive: true,
            },
            {
              id: 'decor_restore_cat',
              touchAreaId: null,
              itemId: 'item_cat',
              modelId: 'ani_cat',
              displayKind: 'glb',
              position: { x: 0.45, y: 0, z: 0.72 },
              rotationY: -0.5,
              targetHeight: 0.36,
              bounds3d: { minX: 0.18, minY: 0, minZ: 0.45, maxX: 0.72, maxY: 0.36, maxZ: 0.99 },
              hitBox: { minX: 0.18, minY: 0, minZ: 0.45, maxX: 0.72, maxY: 0.36, maxZ: 0.99 },
              walkTo: null,
              faceTarget: { x: 0.45, y: 0.18, z: 0.72 },
              interactive: false,
            },
          ],
        };
      }
      return base;
    },
    loadGltf: (url) => Promise.resolve(makeSkinnedGltf(url.includes('ani_cat'))),
  });

  const stage = await factory.create(mount, {
    initial: makeTestSnapshot({ sceneId: 'room_glb', reducedMotion: false }),
    viewport,
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => `/models/${id}.glb`,
  });

  await waitForStageEvent(stage, (e) => e.type === 'ready' && e.sceneId === 'room_glb', 'init-glb');
  await waitForFrames(2);
  const initialGlbStats = stage.getStats();

  // Switch to room_front (keeps room_glb's GLB cached in GlbAssetLoader)
  const roomFrontReady = waitForStageEvent(
    stage,
    (e) => e.type === 'ready' && e.sceneId === 'room_front',
    'ready:room_front',
  );
  stage.apply(makeTestSnapshot({ sceneId: 'room_front', reducedMotion: false }));
  await roomFrontReady;
  await waitForFrames(2);

  // First context loss & restore on room_front
  const { ext } = getWebgl2LoseContext(mount);
  const lost1 = waitForStageEvent(stage, (e) => e.type === 'contextLost', 'contextLost-1');
  ext.loseContext();
  await lost1;
  await nextMacrotask();
  const contextLostCountAfterLoss1 = stage.getStats().contextLostCount;

  const restored1 = waitForStageEvent(
    stage,
    (e) => e.type === 'contextRestored',
    'contextRestored-1',
  );
  ext.restoreContext();
  await restored1;
  await waitForFrames(2);

  const restoredStats = stage.getStats();
  const restoredPick = pickProjectedTarget(stage, { kind: 'item', id: 'sofa' });

  // Switch back to room_glb -> re-uploads cached GLB & recreates Skeleton.boneTexture on context #2
  const glbRevisitReady = waitForStageEvent(
    stage,
    (e) => e.type === 'ready' && e.sceneId === 'room_glb',
    'ready:room_glb-revisit',
  );
  stage.apply(makeTestSnapshot({ sceneId: 'room_glb', reducedMotion: false }));
  await glbRevisitReady;
  await waitForFrames(2);
  const revisitedGlbStats = stage.getStats();
  const revisitedGlbPick = pickProjectedTarget(stage, { kind: 'item', id: 'glb_skinned_prop' });

  // Switch room_front -> room_glb -> room_front verifying 0 leaks
  const switchSamples: RoomSwitchSample[] = [];
  for (const sceneId of ['room_front', 'room_glb', 'room_front'] as const) {
    const readyPromise = waitForStageEvent(
      stage,
      (e) => e.type === 'ready' && e.sceneId === sceneId,
      `switch:${sceneId}`,
    );
    stage.apply(makeTestSnapshot({ sceneId, reducedMotion: false }));
    await readyPromise;
    await waitForFrames(1);
    const s = stage.getStats();
    switchSamples.push({
      sceneId,
      draws: s.draws,
      geometries: s.geometries,
      textures: s.textures,
    });
  }

  // Second loss / restore cycle
  const lost2 = waitForStageEvent(stage, (e) => e.type === 'contextLost', 'contextLost-2');
  ext.loseContext();
  await lost2;
  await nextMacrotask();
  const contextLostCountAfterLoss2 = stage.getStats().contextLostCount;

  const restored2 = waitForStageEvent(
    stage,
    (e) => e.type === 'contextRestored',
    'contextRestored-2',
  );
  ext.restoreContext();
  await restored2;
  await waitForFrames(2);

  stage.dispose();
  await waitForFrames(1);

  const mem = (capturedRenderer as THREE.WebGLRenderer | null)?.info.memory;
  return {
    initialGlbStats,
    contextLostCountAfterLoss1,
    restoredStats,
    restoredPick,
    revisitedGlbStats,
    revisitedGlbPick,
    switchSamples,
    contextLostCountAfterLoss2,
    rendererDisposedCount,
    finalStats: stage.getStats(),
    finalRendererMemory: {
      geometries: mem?.geometries ?? -1,
      textures: mem?.textures ?? -1,
    },
  };
}

window.townStageRestoreHarness = {
  runScenario1,
  runScenario2,
};
