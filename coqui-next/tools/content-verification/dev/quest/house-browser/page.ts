import * as THREE from 'three';
import { MeshoptDecoder } from 'three/examples/jsm/libs/meshopt_decoder.module.js';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { MOBILE_TOWN_STAGE_QUALITY, type TownStageSnapshot, type TownStageTarget } from '@coqui/contracts';
import type { TownSceneDescriptor } from '@coqui/town-scenes';
import { ThreeTownStage, type TownRoomCorner } from '@coqui/town-stage';

type Target = Extract<TownStageTarget, { id: string }>;
const corners: readonly TownRoomCorner[] = ['se', 'sw', 'nw', 'ne'];
const probes = [0.5, 0.26, 0.74, 0.1, 0.9];
const mount = document.querySelector('main');
if (!mount) throw new Error('Missing TownStage mount.');
const stageMount = mount;
let stage: ThreeTownStage | undefined;
let observed: { scene: THREE.Object3D; camera: THREE.Camera; renderer: THREE.WebGLRenderer } | undefined;
let frames = 0;
let ready: string | null = null;
const stageErrors: string[] = [];

function sameTarget(a: TownStageTarget | null, b: Target): boolean {
  return a?.kind === b.kind && a.id === b.id;
}

function meshTarget(mesh: THREE.Object3D): TownStageTarget | null {
  for (let object: THREE.Object3D | null = mesh; object; object = object.parent) {
    const target: unknown = object.userData['stageTarget'];
    if (target && typeof target === 'object' && 'kind' in target && 'id' in target) return target as Target;
  }
  return null;
}

function projector(camera: THREE.Camera) {
  return (point: THREE.Vector3) => {
    const clip = point.clone().project(camera);
    return { x: (clip.x + 1) * innerWidth / 2, y: (1 - clip.y) * innerHeight / 2, inDepth: Math.abs(clip.z) <= 1 };
  };
}

function isMesh(object: THREE.Object3D): object is THREE.Mesh {
  return object instanceof THREE.Mesh;
}

function candidatePixels(scene: THREE.Object3D, camera: THREE.Camera, target: Target) {
  const project = projector(camera);
  const projected = stage?.projectTargetToScreen(target);
  const candidates = projected?.visible ? [{ ...projected, source: 'stage' }] : [];
  scene.traverseVisible((mesh) => {
    if (!isMesh(mesh) || !sameTarget(meshTarget(mesh), target) || mesh.userData['isGuide'] === true) return;
    const bounds = new THREE.Box2();
    const vertices = mesh.geometry.getAttribute('position');
    for (let index = 0; index < vertices.count; index += 1) {
      const point = project(new THREE.Vector3().fromBufferAttribute(vertices, index).applyMatrix4(mesh.matrixWorld));
      if (point.inDepth) bounds.expandByPoint(new THREE.Vector2(point.x, point.y));
    }
    if (bounds.isEmpty()) return;
    for (const row of probes) {
      for (const col of probes) candidates.push({
        x: THREE.MathUtils.lerp(bounds.min.x, bounds.max.x, col),
        y: THREE.MathUtils.lerp(bounds.min.y, bounds.max.y, row), visible: true, source: mesh.name || mesh.type,
      });
    }
  });
  const distinct = new Map<string, { x: number; y: number; source: string }>();
  for (const { x, y, source } of candidates) {
    const px = Math.round(x);
    const py = Math.round(y);
    if (px >= 0 && py >= 0 && px < innerWidth && py < innerHeight) distinct.set(`${String(px)},${String(py)}`, { x: px, y: py, source });
  }
  return [...distinct.values()];
}

function getFrame() {
  if (!observed) throw new Error('TownStage has not rendered.');
  const { renderer } = observed;
  const gl = renderer.getContext();
  const debug = gl.getExtension('WEBGL_debug_renderer_info');
  const gpu: unknown = debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : null;
  const { drawingBufferWidth: width, drawingBufferHeight: height } = gl;
  const rgba = new Uint8Array(width * height * 4);
  gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, rgba);
  let lit = 0;
  let dark = 255;
  let bright = 0;
  let samples = 0;
  for (let index = 0; index < rgba.length; index += 32) {
    const light = Math.max(rgba[index] ?? 0, rgba[index + 1] ?? 0, rgba[index + 2] ?? 0);
    if (light > 12) lit += 1;
    dark = Math.min(dark, light);
    bright = Math.max(bright, light);
    samples += 1;
  }
  return {
    webgl2: gl instanceof WebGL2RenderingContext, gpu, width, height, frames,
    triangles: renderer.info.render.triangles, drawCalls: renderer.info.render.calls,
    litCoverage: lit / samples, range: bright - dark,
  };
}

async function initialize(snapshot: TownStageSnapshot, scenes: readonly TownSceneDescriptor[], models: readonly string[]) {
  const ids = new Set(models);
  const missing = new Set<string>();
  const absent = 'QA has no local GLB for this asset';
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  stage = new ThreeTownStage(stageMount, {
    initial: snapshot,
    viewport: { width: innerWidth, height: innerHeight, devicePixelRatio: 1 },
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => {
      if (ids.has(id)) return `/qa-model/${id}.glb`;
      missing.add(`Failed to load GLB "${id}": ${absent}`);
      throw new Error(absent);
    },
  }, {
    sceneResolver: (id) => scenes.find((scene) => scene.id === id) ?? null,
    allowFallbackScene: false, texturesBaseUrl: null, sfxEnabled: false,
    loadGltf: models.length ? async (url) => loader.loadAsync(url) : undefined,
    createRenderer: (canvas, options) => {
      const renderer = new THREE.WebGLRenderer({ ...options, canvas, preserveDrawingBuffer: true });
      const render = renderer.render.bind(renderer);
      renderer.render = (scene, camera) => {
        render(scene, camera);
        observed = { scene, camera, renderer };
        frames += 1;
      };
      return renderer;
    },
  });
  stage.subscribe((event) => {
    if (event.type === 'ready') ready = event.sceneId;
    if (event.type === 'error' && !(event.code === 'assetLoadFailed' && missing.delete(event.detail))) stageErrors.push(`${event.code} ${event.detail}`);
  });
  stage.setActive(true);
  await stage.initialize();
}

async function nextFrame() {
  await new Promise<void>((resolve) => requestAnimationFrame(() => { resolve(); }));
}

async function show(snapshot: TownStageSnapshot, shuttersOpen: boolean, targets: readonly Target[]) {
  if (!stage) throw new Error('TownStage is missing.');
  const before = frames;
  stage.apply(snapshot);
  for (let attempts = 0; attempts < 120; attempts += 1) {
    if (stageErrors.length) throw new Error(stageErrors.join('\n'));
    if (ready === snapshot.sceneId && stage.getStats().currentSceneId === snapshot.sceneId && frames > before &&
        stage.getStats().activeConcurrentGlbs === 0) break;
    await nextFrame();
  }
  if (ready !== snapshot.sceneId || !observed || frames <= before) throw new Error(`No fresh render for ${snapshot.sceneId}.`);
  stage.setShuttersOpen(shuttersOpen);
  await nextFrame();
  const frame = getFrame();
  const hits = targets.map((target) => ({ target, attempts: 0, pick: null as (Target & {
    x: number; y: number; source: string; corner: TownRoomCorner;
  }) | null, observed: [] as string[] }));
  const initial = stage.getCameraState().corner;
  for (const corner of [initial, ...corners.filter((value) => value !== initial)]) {
    if (hits.every(({ pick }) => pick !== null)) break;
    stage.setCorner(corner);
    await nextFrame();
    for (const result of hits) {
      if (result.pick !== null) continue;
      const seen = new Set(result.observed);
      for (const point of candidatePixels(observed.scene, observed.camera, result.target)) {
        const pick = stage.pickTargetAtScreenPos(point.x, point.y);
        result.attempts += 1;
        if (sameTarget(pick, result.target) && pick && pick.kind !== 'point') {
          result.pick = { ...pick, ...point, corner };
          break;
        }
        seen.add(pick && pick.kind !== 'point' ? `${pick.kind}:${pick.id}` : pick?.kind ?? 'none');
      }
      result.observed = [...seen];
    }
  }
  stage.setCorner(initial, false);
  return { sceneId: ready, frame, hits };
}

export type HouseBrowser = { initialize: typeof initialize; show: typeof show; close: () => void };

declare global {
  interface Window { houseQuestQa: HouseBrowser }
}
window.houseQuestQa = { initialize, show, close: () => stage?.dispose() };
