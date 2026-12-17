import { MOBILE_TOWN_STAGE_QUALITY, type TownStageEvent } from '@coqui/contracts';
import { ThreeTownStage, worldPointToLayout, type TownRoomCorner } from '@coqui/town-stage';
import type { Vec3 } from '@coqui/town-scenes';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { BISTRO_TABLE, CORNERS, FRONT, KITCHEN, MAMA_OBSTACLE, MUG, PLAYER, type Fault } from './cases.ts';
import { checkSpatial, loadFixture, requireValue, stageSnapshot, withOverlap } from './fixture.ts';
import { RenderObserver, shiftMugProxy, type TargetProbe } from './observe.ts';
import type { QuestControl } from './quest-host.ts';

export type Control =
  | { kind: 'quest'; command: QuestControl }
  | { kind: 'room'; id: string }
  | { kind: 'corner'; corner: TownRoomCorner }
  | { kind: 'inspect' }
  | { kind: 'walk'; doorId: string; point: Vec3 }
  | { kind: 'vacateMarkers' }
  | { kind: 'lose' | 'restore' | 'dispose' };

const MISSING = 'QA asset inventory has no local GLB';
const stageMount = requireValue(document.querySelector<HTMLElement>('#stage'), 'stage mount');
const fixture = await loadFixture(async (path) => {
  const response = await fetch(`/qa-content/${path}`);
  if (!response.ok || response.headers.has('X-QA-Missing-Content')) throw new Error(`Cannot read ${path} (HTTP ${String(response.status)})`);
  return response.text();
});
const inventoryResponse = await fetch('/qa-model-index');
if (!inventoryResponse.ok) throw new Error('Cannot read local model inventory');
const modelIds = new Set(await inventoryResponse.json() as string[]);
const url = new URL(location.href);
const initial = url.searchParams.get('room') ?? FRONT;
const sweep = import.meta.env.DEV && url.searchParams.get('camera') === 'sweep';
const fault = import.meta.env.DEV ? url.searchParams.get('fault') as Fault | null : null;
const render = new RenderObserver();
const assets = new Map<string, 'loaded' | 'unavailable'>();
const plannedMissing = new Set<string>();
const loader = new GLTFLoader();

function canonical(id: string) {
  return requireValue(fixture.scenes[id], `canonical descriptor ${id}`);
}

const faultScene = fault === 'overlap' ? withOverlap(canonical(FRONT)) : null;
const spatialByRoom = new Map<string, ReturnType<typeof checkSpatial>>();
function descriptor(id: string) {
  const scene = faultScene?.id === id ? faultScene : canonical(id);
  // The production Family House camera disables learner corner controls.
  // Allow the QA sweep on a camera-only copy of those descriptors.
  if (sweep && !scene.camera.supportsCornerTurn) {
    return { ...scene, camera: { ...scene.camera, supportsCornerTurn: true } };
  }
  return scene;
}

if (fault === 'drift') {
  const mug = canonical(KITCHEN).props.find(({ id }) => id === MUG);
  if (mug?.modelId !== 'prop_mug') throw new Error('Canonical kitchen_cup/prop_mug is missing');
}

let roomId: string | null = initial;
let ready: string | null = null;
let loadedRoom: string | null = null;
let pendingReady = initial;
let readySerial = 0;
let spawn = descriptor(initial).spawn;
let focusedCorner: TownRoomCorner | null = null;
let absentActors: ReadonlySet<string> = new Set();
let probes: TargetProbe[] = [];
let plant: ReturnType<typeof shiftMugProxy> | null = null;
const events: TownStageEvent[] = [];
const errors: string[] = [];
const canvasContext: { lost: boolean; restored: boolean } = { lost: false, restored: false };
let transition: { doorId: string; from: string; destination: string; via: 'tap' | 'walk' } | null = null;
type DoorWalk = {
  requestId: string; from: string; doorId: string; via: 'tap' | 'walk'; requested: Vec3;
};
let walk: DoorWalk | null = null;
let walkArrival: (DoorWalk & { player: Vec3; expected: Vec3 }) | null = null;
let walkSerial = 0;
let stopped = false;

const stage = new ThreeTownStage(stageMount, {
  initial: stageSnapshot(descriptor(initial)),
  viewport: { width: innerWidth, height: innerHeight, devicePixelRatio },
  quality: MOBILE_TOWN_STAGE_QUALITY,
  assets: (id) => {
    if (!modelIds.has(id)) {
      assets.set(id, 'unavailable');
      plannedMissing.add(`Failed to load GLB "${id}": ${MISSING}`);
      throw new Error(MISSING);
    }
    return `/qa-model/${id}.glb`;
  },
}, {
  sceneResolver: (id) => descriptor(id),
  allowFallbackScene: false,
  createRenderer: render.createRenderer,
  loadGltf: async (assetUrl) => {
    const gltf = await loader.loadAsync(assetUrl);
    const file = assetUrl.split('/').at(-1);
    assets.set(requireValue(file, 'GLB filename').slice(0, -4), 'loaded');
    return gltf;
  },
  sfxEnabled: false,
});

function enter(id: string, arrival = canonical(id).spawn, options?: Parameters<typeof stageSnapshot>[3]) {
  roomId = id;
  spawn = arrival;
  focusedCorner = null;
  probes = [];
  absentActors = new Set();
  pendingReady = id;
  // A townMap exit pauses the stage with its last room intact. Reapplying
  // that same room does not emit another ready event.
  ready = loadedRoom === id ? id : null;
  stage.setActive(true);
  stage.apply(stageSnapshot(descriptor(id), arrival, absentActors, options));
}

function goThrough(from: string, doorId: string, via: 'tap' | 'walk') {
  const door = requireValue(canonical(from).doorways.find(({ id }) => id === doorId), doorId);
  const destination = door.targetKind === 'townMap' ? 'townMap' : requireValue(door.targetRoomId, 'destination');
  transition = { doorId, from, destination, via };
  if (door.targetKind === 'townMap') {
    stage.setActive(false);
    roomId = null;
    ready = null;
    return;
  }
  const scene = canonical(destination);
  const entry = scene.doorways.find((candidate) => candidate.targetRoomId === from);
  enter(destination, entry?.arrival ?? scene.spawn);
}

function beginWalk(from: string, doorId: string, via: DoorWalk['via'], point?: Vec3) {
  const scene = canonical(from);
  const door = requireValue(scene.doorways.find(({ id }) => id === doorId), doorId);
  const requested = point ?? door.walkTo;
  const requestId = `qa-walk-${String(++walkSerial)}`;
  transition = null;
  walkArrival = null;
  walk = { requestId, from, doorId, via, requested };
  stage.send({ type: 'walkTo', actorId: PLAYER, requestId, to: worldPointToLayout(scene.floorSpace, requested) });
}

stage.subscribe((event) => {
  // Stage reports missing files as assetLoadFailed. Only the exact inventory
  // misses above are expected. A present file with any load error is fatal.
  if (event.type === 'error' && event.code === 'assetLoadFailed' && plannedMissing.delete(event.detail)) return;
  events.push(event);
  if (event.type === 'error') errors.push(`${event.code}: ${event.detail}`);
  if (event.type === 'ready' && event.sceneId === pendingReady) {
    ready = event.sceneId;
    loadedRoom = event.sceneId;
    readySerial += 1;
  }
  if (event.type === 'tap' && event.target.kind === 'doorway' && roomId !== null) {
    beginWalk(roomId, event.target.id, 'tap');
  }
  if ((event.type === 'completed' || event.type === 'rejected') && walk?.requestId === event.requestId) {
    const currentWalk = walk;
    walk = null;
    if (event.type === 'completed') {
      const door = requireValue(canonical(currentWalk.from).doorways.find(({ id }) => id === currentWalk.doorId), 'walk doorway');
      const player = requireValue(render.playerPosition(), 'player world position at arrival');
      walkArrival = { ...currentWalk, player, expected: door.walkTo };
      if (Math.hypot(player.x - door.walkTo.x, player.z - door.walkTo.z) <= 0.05) {
        goThrough(currentWalk.from, currentWalk.doorId, currentWalk.via);
      }
    }
  }
});

await stage.initialize();
const canvas = requireValue(stageMount.querySelector('canvas'), 'rendered canvas');
canvas.addEventListener('webglcontextlost', () => { canvasContext.lost = true; });
canvas.addEventListener('webglcontextrestored', () => { canvasContext.restored = true; });

function contextExtension() {
  return requireValue(render.renderer?.getContext().getExtension('WEBGL_lose_context'), 'WEBGL_lose_context');
}

function control(command: Control) {
  if (stopped) throw new Error('QA stage is disposed');
  switch (command.kind) {
    case 'quest':
      if (import.meta.env.DEV) requireValue(questControl, 'quest QA control')(command.command);
      break;
    case 'room':
      transition = null;
      enter(command.id);
      break;
    case 'corner':
      if (!CORNERS.includes(command.corner)) throw new Error('Invalid camera corner');
      stage.setCorner(command.corner, true);
      focusedCorner = command.corner;
      break;
    case 'inspect': {
      const scene = canonical(requireValue(roomId, 'active room'));
      if (import.meta.env.DEV && fault === 'drift' && scene.id === KITCHEN && plant === null) {
        plant = shiftMugProxy(render);
      }
      probes = render.inspect(stage, scene, spawn, absentActors, fixture.markers.get(scene.id) ?? []);
      break;
    }
    case 'walk':
      beginWalk(requireValue(roomId, 'walking room'), command.doorId, 'walk', command.point);
      break;
    case 'vacateMarkers': {
      const id = requireValue(roomId, 'active room');
      absentActors = new Set((fixture.markers.get(id) ?? []).map(({ occupant }) => occupant));
      stage.apply(stageSnapshot(descriptor(id), spawn, absentActors));
      probes = [];
      break;
    }
    case 'lose':
      lossExtension = contextExtension();
      lossExtension.loseContext();
      break;
    case 'restore':
      requireValue(lossExtension, 'lost WebGL context extension').restoreContext();
      break;
    case 'dispose':
      stage.dispose();
      stage.send({ type: 'walkTo', actorId: PLAYER, requestId: 'after-dispose', to: { x: 0, y: 0 } });
      stopped = true;
      break;
  }
}

let lossExtension: WEBGL_lose_context | null = null;
let questControl: ((command: QuestControl) => void) | undefined;
function spatial(id: string) {
  const existing = spatialByRoom.get(id);
  if (existing) return existing;
  const issues = checkSpatial(descriptor(id));
  spatialByRoom.set(id, issues);
  return issues;
}

function observe() {
  const stats = stage.getStats();
  return {
    ids: fixture.ids,
    roomId, ready, readySerial, focusedCorner, events, errors, probes, plant, transition, walkArrival,
    sweep, absentActors: [...absentActors],
    supportsCornerTurn: roomId ? canonical(roomId).camera.supportsCornerTurn : null,
    markers: roomId ? fixture.markers.get(roomId) ?? [] : [],
    frames: render.frames, stats, camera: stage.getCameraState(),
    player: render.playerPosition(),
    canvas: { width: canvas.clientWidth, height: canvas.clientHeight, attached: canvas.isConnected },
    context: { ...canvasContext, currentlyLost: render.renderer?.getContext().isContextLost() },
    disposed: render.disposed, disposedAtFrame: render.disposedAtFrame,
    assets: Object.fromEntries(assets),
    spatial: roomId ? spatial(roomId) : [],
    canonicalDoors: roomId ? [...requireValue(fixture.doors.get(roomId), 'canonical doorway index').values()] : [],
    stageDoors: roomId ? canonical(roomId).doorways : [],
    spawn, defaultSpawn: roomId ? canonical(roomId).spawn : null,
    overlapFault: faultScene ? [MAMA_OBSTACLE, BISTRO_TABLE] : null,
  };
}

function freeze(value: unknown): void {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value as Record<string, unknown>)) freeze(child);
    Object.freeze(value);
  }
}

export type Observation = ReturnType<typeof observe>;
declare global {
  interface Window {
    readonly __COQUI_QA__?: Observation;
  }
}

if (import.meta.env.DEV) {
  Object.defineProperty(window, '__COQUI_QA__', {
    configurable: false,
    get: () => {
      const snapshot = structuredClone(observe());
      freeze(snapshot);
      return snapshot;
    },
  });
  // The runner drives these controls through a dedicated event on the mount.
  // The read-only observation getter exposes no stage, renderer, or controls.
  stageMount.addEventListener('coqui-qa-command', (event) => {
    try {
      control((event as CustomEvent<Control>).detail);
    } catch (error) {
      errors.push(String(error));
    }
  });
  if (url.searchParams.get('quest') === '1') {
    const [{ installQuestQa }, { createVisualQuest }] = await Promise.all([
      import('./quest-host.ts'), import('./quest-fixture.ts'),
    ]);
    questControl = installQuestQa(stage, render, createVisualQuest(fixture.scenes), (id, position, heading, highlight) => {
      enter(id, position, { heading, highlight });
    }).control;
  }
}
