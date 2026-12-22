import { ALLOW_ALL_ENTITLEMENTS, makeCharacterAppearance, Mulberry32, SPANISH, type CharacterAppearance,
  type TownActionEvent, type TownSave, type TownStageSnapshot, type TownStageViewport } from '@coqui/contracts';
import {
  DEFAULT_KID_APPEARANCE, HAIR_COLOR_SWATCHES, HAIR_STYLES, KID_BODIES, PRIMARY_COLOR_SWATCHES,
  SKIN_TONE_SWATCHES, TownRoomScreen,
} from '@coqui/feature-town';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost } from '@coqui/testing';
import {
  ALL_PBR_TEXTURE_KEYS, MOBILE_STAGE_LIMITS, resolveCharacterBodyModelId, resolveCharacterHairModelId, ThreeTownStage, worldPointToLayout,
} from '@coqui/town-stage';
import { NocheRoot, NocheTabBar } from '@coqui/ui';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { houseQuestNumber, TownWorldEngine } from '@coqui/world';
import * as THREE from 'three';
const THREE_Vector3 = THREE.Vector3;
import { createRoot } from 'react-dom/client';
import type { TownPoint } from '@coqui/contracts';
import { requireValue, targetAnchors } from './fixture.ts';
import { fixture, modelIds } from './local-pack.ts';
import { RenderObserver } from './observe.ts';
import { createAssetKit, loadHouseProfile, summarizeDecodes } from './proof-assets.ts';
import { orderTracker } from './proof-cat.ts';
import { pickRequest, targetLabel } from './proof-contacts.ts';
import { PBR_KEYS, PBR_ROUTE, pbrFiles } from './proof-textures.ts';
import { createClipResolver, preloadMotion, type MotionChoice, type MotionControl } from './proof-motion.ts';
import { ASSET_MODES, CAMERAS, PROFILES, PROOF_BUDGET, roomCase, type AssetMode, type ProofCamera,
  type ProofProfile } from './proof-cases.ts';
import * as probes from './proof-probes.ts';

function pick<T extends string>(name: string, allowed: readonly T[], fallback: T): T {
  const value = new URLSearchParams(location.search).get(name);
  if (value === null) return fallback;
  const match = allowed.find((entry) => entry === value);
  if (!match) throw new Error(`Bad ${name} parameter: ${value}`);
  return match;
}
const params = new URLSearchParams(location.search);
const mode: AssetMode = pick('assets', ASSET_MODES, 'procedural');
const profileKey: ProofProfile = pick('profile', PROFILES, 'a');
const camera: ProofCamera = pick('camera', CAMERAS, 'follow');
const idle = pick('idle', ['pin', 'live'] as const, 'pin');
const roomKey = roomCase(params.get('room') ?? 'front');
const step = (params.get('step') ?? roomKey.step) as typeof roomKey.step;
const heldItem = params.get('held');
const extraScript = JSON.parse(params.get('script') ?? '{}') as Record<string, string | boolean | number | null>;
const room = roomKey.room;
// `persist=1` keeps the engine's own save in localStorage, so a reload is a real restart (S4).
const persist = params.get('persist') === '1';
const SAVE_KEY = 'coqui-house-proof-save';
const restored = persist ? localStorage.getItem(SAVE_KEY) : null;

function creatorAppearance(): CharacterAppearance {
  const at = (list: readonly { id: string }[], id: string) => requireValue(list.find((entry) => entry.id === id), id).id;
  return makeCharacterAppearance({
    sex: 'female', bodyId: at(KID_BODIES, 'body_kid_dress'), skinToneId: at(SKIN_TONE_SWATCHES, 'skin_deep'),
    hairId: at(HAIR_STYLES, 'hair_braids'), hairColorId: at(HAIR_COLOR_SWATCHES, 'hair_black'),
    primaryColorId: at(PRIMARY_COLOR_SWATCHES, 'shirt_coral'), accentColorId: 'accent_navy', gearIds: [],
  });
}
const appearance = profileKey === 'a' ? DEFAULT_KID_APPEARANCE : creatorAppearance();

// Production limits must be the story's limits, or the proof would measure the wrong thing.
for (const [key, value] of [
  ['maxVisibleTriangles', PROOF_BUDGET.maxVisibleTriangles], ['maxDrawCalls', PROOF_BUDGET.maxDrawCalls],
  ['maxTextureEdge', PROOF_BUDGET.maxTextureEdge], ['maxConcurrentGlbs', PROOF_BUDGET.maxConcurrentGlbs],
  ['maxPixelRatio', PROOF_BUDGET.maxPixelRatio],
] as const) {
  if (MOBILE_STAGE_LIMITS[key] !== value) throw new Error(`MOBILE_STAGE_LIMITS.${key} is ${String(MOBILE_STAGE_LIMITS[key])}, the story says ${String(value)}`);
}

const house = mode === 'enhanced' ? await loadHouseProfile() : null;
if (mode === 'enhanced' && !house) throw new Error('enhanced mode requested but the house build is not served');
const kit = createAssetKit(mode, modelIds, house);
const motions = house ? await preloadMotion(house.profile) : null;
const { pack, scenes } = fixture;
const host = createFakeHost();
host.speechListener.isAvailable = false;
// The fake store is in memory. With `persist=1` its entries are mirrored to localStorage, so a reload keeps
// the graded word progress the same way the engine's own save is kept.
const KV_PREFIX = 'coqui-house-proof-kv:';
if (persist) {
  const write = host.keyValueStore.write.bind(host.keyValueStore);
  const remove = host.keyValueStore.delete.bind(host.keyValueStore);
  for (let index = 0; index < localStorage.length; index += 1) {
    const name = localStorage.key(index);
    if (name?.startsWith(KV_PREFIX)) await write(name.slice(KV_PREFIX.length), localStorage.getItem(name) ?? '');
  }
  host.keyValueStore.write = (key, value) => { localStorage.setItem(KV_PREFIX + key, value); return write(key, value); };
  host.keyValueStore.delete = (key) => { localStorage.removeItem(KV_PREFIX + key); return remove(key); };
}
const progressStore = new PalabrasStore(host.keyValueStore, host.clock);
function kvDump(): Record<string, string> {
  progressStore.flush();
  const dump: Record<string, string> = {};
  for (let index = 0; index < localStorage.length; index += 1) {
    const name = localStorage.key(index);
    if (name?.startsWith(KV_PREFIX)) dump[name.slice(KV_PREFIX.length)] = localStorage.getItem(name) ?? '';
  }
  return dump;
}
const held = heldItem !== null;
const freshSave: TownSave = {
  schemaVersion: 1, townDay: 1, timeBlock: 'morning', currentBuildingId: 'family_house', currentRoomId: room,
  money: 20, slumpLevel: 0, ownedHomeItems: [], activePlans: [], appearance, dialogueCooldowns: {},
  normalDailyNeedTarget: 3, lastRealDayUtc: '1970-01-01',
  worldFlags: {
    characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1',
    'quest.family_house': {
      v: 1, questNumber: houseQuestNumber(step), taughtLedger: {}, provenNeeds: [],
      heldItemId: heldItem, heldPropId: null, heldLiquidId: null, heldCanDrink: params.get('drinkable') === '1',
      scriptState: {
        scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [], ...roomKey.script, ...extraScript,
        ...held ? { heldItemId: heldItem } : {},
      },
    },
  },
};
const initialSave: TownSave = restored ? JSON.parse(restored) as TownSave : freshSave;
const townEngine = new TownWorldEngine({
  pack, initialSave, clock: host.clock, progress: progressStore, rng: new Mulberry32(42),
  familyHouse: {
    houseTurns: requireValue(pack.houseTurns, 'house turns'), availableRecordings: pack.recordedClipIds,
    // The shipped list of scripted props per room (the same ids the offline traversal check uses).
    scriptedPropIds: {
      family_house_front: new Set(['porch_shutters', 'porch_table_water', 'porch_table_juice', 'porch_side_table', 'plant_big_planter',
        'plant_small_pot_1', 'plant_small_pot_2', 'plant_window_box', 'porch_chair_empty_glass', 'porch_chair_kid', 'porch_chair_mama',
        'porch_chair_1', 'porch_chair_2', 'porch_umbrella']),
      family_house_living: new Set(['living_empty_glass', 'living_table', 'living_chair', 'living_sofa']),
      family_house_kitchen: new Set(['kitchen_guineo']),
      family_house_patio: new Set(['patio_flowers', 'patio_ball_big', 'patio_ball_small']),
      family_house_bathroom: new Set(['bathroom_sink']),
      family_house_bedroom: new Set(['bedroom_bed']),
    },
  },
});
// Every input the screen gives the scripted house, and whether the story took it (a fact for S6 to report).
const houseInputs: { input: string; handled: boolean }[] = [];
let cause: { step: string; at: number } | null = null;
{
  const dispatchFamilyHouse = townEngine.dispatchFamilyHouse.bind(townEngine);
  townEngine.dispatchFamilyHouse = (cue, input) => {
    // Static checkpoints stay on their task caption: the idle-help nudge would otherwise swap it mid-capture.
    if (idle === 'pin' && input.kind === 'timeout') return false;
    const stepBefore = townEngine.familyHouse?.step ?? null;
    const handled = dispatchFamilyHouse(cue, input);
    // The stage action that this input starts is requested after the engine has moved on, so the cue
    // lookup must begin at the step the input was given in, not the step the engine is on now.
    if (handled && stepBefore !== null) cause = { step: stepBefore, at: performance.now() };
    if (input.kind !== 'timeout' && input.kind !== 'played') houseInputs.push({ input: JSON.stringify(input), handled });
    return handled;
  };
}

const steps: string[] = [];
function persistSave() {
  if (persist) localStorage.setItem(SAVE_KEY, JSON.stringify(townEngine.exportSave()));
}
function trackStep() {
  persistSave();
  const now = townEngine.familyHouse?.step;
  if (now && steps[steps.length - 1] !== now) steps.push(now);
}
setInterval(trackStep, 50);
const currentSteps = () => {
  trackStep();
  const recent = steps.slice(-4).reverse();
  // The step whose input caused the action comes first (for two seconds after the input).
  return cause !== null && performance.now() - cause.at < 2000 ? [cause.step, ...recent.filter((name) => name !== cause?.step)] : recent;
};

// The shipped architectural maps the stage asks the loopback host for, recorded as they are requested (the browser's own
// resource buffer is small and would drop them). The hand-written list must be exactly the stage's own list.
const pbrRequests: { file: string; status: number }[] = [];
if ([...ALL_PBR_TEXTURE_KEYS].sort().join() !== [...PBR_KEYS].sort().join()) throw new Error(`The stage's PBR keys ${ALL_PBR_TEXTURE_KEYS.join(',')} differ from the proof's list ${PBR_KEYS.join(',')}`);
new PerformanceObserver((list) => {
  for (const entry of list.getEntries() as PerformanceResourceTiming[]) {
    const url = new URL(entry.name);
    // The probe's own decode fetch carries a query; only the stage's plain requests count as the stage asking.
    const file = url.search === '' && url.pathname.startsWith(`${PBR_ROUTE}/`) ? url.pathname.slice(PBR_ROUTE.length + 1) : null;
    if (file !== null && pbrFiles().includes(file)) pbrRequests.push({ file, status: entry.responseStatus });
  }
}).observe({ type: 'resource', buffered: true });

const render = new RenderObserver();
let stage: ThreeTownStage | undefined;
let snapshot: TownStageSnapshot | undefined;
let viewport: TownStageViewport | undefined;
const errors: string[] = [];
// One shared sequence orders action events, requests and stage commands (the rounded `t` cannot).
let sequence = 0;
const nextSeq = () => { sequence += 1; return sequence; };
const commandLog: { seq: number; at: number; type: string; actorId: string | null }[] = [];
const actionLog: { t: number; seq: number; at: number; event: TownActionEvent; heldBy: Record<string, string | null>; heldItemId: string | null }[] = [];
const motionLog: MotionChoice[] = [];
const motionParam = new URLSearchParams(location.search).get('motionControl');
const motionControl: MotionControl = motionParam === 'rebase-hips' || motionParam === 'prefix' ? motionParam : null;
const requestLog: { actionId: string; action: string; mode: string; actor: string; partner: string | null; target: string | null; vessel: string | null; contacts: string[]; contactProps: (string | null)[]; step: string | null; usedClip: boolean | null }[] = [];
// The request that caused a resolver call: the host logs each request before it forwards it to the stage, so the earliest
// logged request of that action and actor that no earlier call claimed, and that is not already rejected or ended, is the one
// being resolved. The resolver claims it once for every call, whether or not a motion is then selected.
const claimed = new Set<string>();
const requestOf = (action: string, actorId: string) => {
  const closed = new Set(actionLog.filter(({ event }) => event.type === 'rejected' || event.type === 'ended').map(({ event }) => event.actionId));
  const entry = pickRequest(requestLog, claimed, closed, action, actorId);
  if (!entry) return null;
  claimed.add(entry.actionId);
  return entry;
};
const watchedProps = ['ta_fh_front_water', 'front_water', 'porch_table_water', 'ta_fh_front_juice', 'porch_table_juice',
  'ta_fh_front_drinking_glass', 'porch_chair_empty_glass'];
// Pictures and visibility taken on the frame an action event arrives (S1, S6): the draw has just
// happened, so the canvas holds what the learner sees at that beat.
interface PendingBeat { label: string; actionId: string; actors: string[]; animals?: boolean; catCrop?: boolean }
interface Beat { label: string; actionId: string; t: number; visibility: probes.Visibility[]; grounding: probes.Grounding[]; full: string; crop: string | null }
const pendingBeats: PendingBeat[] = [];
const beatLog: Beat[] = [];
function captureBeat(renderer: THREE.WebGLRenderer, beat: PendingBeat) {
  try {
    const ctx = context();
    const seen = probes.visibility(ctx, beat.actors);
    const grounded = probes.grounding(ctx, beat.actors);
    const boxes = beat.actors.map((id) => probes.actorBox(ctx, id)).filter((box) => box !== null);
    if (beat.animals) {
      for (const animal of requireValue(stage, 'stage').getAnimalStates()) {
        const point = projectWorld(animal.worldPosition);
        if (point) boxes.push({ x0: point.x - 60, y0: point.y - 70, x1: point.x + 60, y1: point.y + 30 });
      }
    }
    const canvas = renderer.domElement;
    const full = canvas.toDataURL('image/jpeg', 0.88);
    let crop: string | null = null;
    const cat = beat.catCrop ? requireValue(stage, 'stage').getAnimalStates().find((animal) => animal.kind === 'cat') : undefined;
    const catPoint = cat ? projectWorld({ x: cat.worldPosition.x, y: cat.worldPosition.y + 0.15, z: cat.worldPosition.z }) : null;
    if (beat.catCrop) {
      // About 90 x 90 CSS px around the cat, scaled up to at least 500 px.
      if (catPoint && catPoint.x > 0 && catPoint.y > 0 && catPoint.x < innerWidth && catPoint.y < innerHeight) {
        const scale = canvas.width / innerWidth;
        const out = document.createElement('canvas');
        out.width = 540; out.height = 540;
        const context2d = out.getContext('2d');
        if (context2d) {
          context2d.imageSmoothingEnabled = true;
          context2d.drawImage(canvas, (catPoint.x - 45) * scale, (catPoint.y - 45) * scale, 90 * scale, 90 * scale, 0, 0, 540, 540);
        }
        crop = out.toDataURL('image/jpeg', 0.92);
      }
    } else if (boxes.length) {
      const pad = 28;
      let x0 = Math.min(...boxes.map((box) => box.x0)) - pad; let y0 = Math.min(...boxes.map((box) => box.y0)) - pad;
      let x1 = Math.max(...boxes.map((box) => box.x1)) + pad; let y1 = Math.max(...boxes.map((box) => box.y1)) + pad;
      x0 = Math.max(0, x0); y0 = Math.max(0, y0); x1 = Math.min(innerWidth, x1); y1 = Math.min(innerHeight, y1);
      const scale = canvas.width / innerWidth;
      const out = document.createElement('canvas');
      const zoom = Math.min(3, 640 / Math.max(1, (x1 - x0) * scale));
      out.width = Math.round((x1 - x0) * scale * zoom); out.height = Math.round((y1 - y0) * scale * zoom);
      out.getContext('2d')?.drawImage(canvas, x0 * scale, y0 * scale, (x1 - x0) * scale, (y1 - y0) * scale, 0, 0, out.width, out.height);
      crop = out.toDataURL('image/jpeg', 0.9);
    }
    beatLog.push({ label: beat.label, actionId: beat.actionId, t: Math.round(performance.now()), visibility: seen, grounding: grounded, full, crop });
  } catch (error) {
    errors.push(`beat capture failed: ${String(error)}`);
  }
}
function projectWorld(world: { x: number; y: number; z: number }) {
  const camera = render.camera;
  if (!camera) return null;
  const ndc = new THREE_Vector3(world.x, world.y, world.z).project(camera);
  return { x: (ndc.x + 1) * innerWidth / 2, y: (1 - ndc.y) * innerHeight / 2 };
}
let lightingRequest: ((value: ReturnType<typeof probes.readLighting>) => void) | null = null;
render.afterFrame = (renderer) => {
  const gl = renderer.getContext();
  const code = gl.getError();
  if (!(gl instanceof WebGL2RenderingContext) || gl.isContextLost() || code !== gl.NO_ERROR) {
    errors.push(`WebGL2 failure on draw ${String(render.frames)} (error ${String(code)})`);
  }
  if (pendingBeats.length) {
    for (const beat of pendingBeats.splice(0)) captureBeat(renderer, beat);
  }
  if (lightingRequest) {
    const resolve = lightingRequest;
    lightingRequest = null;
    resolve(probes.readLighting(renderer));
  }
};
const unexpected = () => { throw new Error('Unexpected navigation from the Family House'); };
let mapOpens = 0;
const openMap = () => { mapOpens += 1; };
// Where the harness has put the player (layout units); null leaves the engine's own place.
let placeAt: TownPoint | null = null;
let placedScene = '';
const services: CoquiServices = {
  ...host, townEngine, progressStore, townPack: pack, language: SPANISH, rng: new Mulberry32(42),
  entitlements: ALLOW_ALL_ENTITLEMENTS, appNavigator: { go: unexpected, back: unexpected },
  appInfo: { build: 'qa', isWeb: true, isIos: false, isAndroid: false, installed: false, callsAllowed: false },
  externalUrlOpener: unexpected, haptics: { tick: () => {}, unlock: () => {} },
  bookFileStore: { writeBook: unexpected, readBook: unexpected, deleteBook: unexpected },
  wordDictionary: { languageCode: 'es', lookup: () => Promise.resolve([]) },
  courseCatalog: {
    load: unexpected, places: [], meta: () => null, story: unexpected, book: unexpected,
    pairs: [], pairFor: () => null, levelItems: [], callFor: () => null, clip: () => null,
    fixedClip: unexpected, goodbyeWords: [], linesWith: () => Promise.resolve([]),
  },
  townStageFactory: {
    async create(mount, options) {
      snapshot = options.initial;
      viewport = options.viewport;
      const live = new ThreeTownStage(mount, options, {
        sceneResolver: (id) => { const scene = scenes[id]; return scene ? kit.rewriteScene(scene) : null; },
        allowFallbackScene: false, createRenderer: render.createRenderer, loadGltf: kit.loadGltf,
        sfxEnabled: false, texturesBaseUrl: PBR_ROUTE,
        // Outside the enhanced pass the stage keeps its own clips (D5).
        ...house && motions ? { actionClipResolver: createClipResolver(house.profile, motions, currentSteps, motionLog, (id) => (render.scene ? probes.actorRoots(render.scene).get(id) ?? null : null), requestOf, motionControl) } : {},
      });
      const apply = live.apply.bind(live);
      const resize = live.resize.bind(live);
      live.apply = (value) => {
        if (value.sceneId !== placedScene) placeAt = null;
        const here = placeAt;
        snapshot = here ? { ...value, actors: value.actors.map((actor) => (actor.id === 'player' ? { ...actor, position: here } : actor)) } : value;
        apply(snapshot);
      };
      live.resize = (value) => { viewport = value; resize(value); };
      await live.initialize();
      live.subscribe((event) => {
        if (event.type === 'error' && !(event.code === 'assetLoadFailed' && kit.isMissingError(event.detail))) {
          errors.push(event.detail);
        }
      });
      live.subscribeActions((event) => {
        if (event.type === 'accepted') {
          // Which clip the stage really plays: its own state says whether a bound clip drives this action.
          const entry = requestLog.find((candidate) => candidate.actionId === event.actionId);
          if (entry) entry.usedClip = live.getActionStateForTest(event.actionId)?.usedClip ?? null;
        }
        if (event.type === 'contact' || event.type === 'holding' || event.type === 'ended' || event.type === 'accepted') {
          const request = requestLog.find((entry) => entry.actionId === event.actionId);
          // The player, the acting actor and the partner, once each: Abuela is measured when she gives the juice.
          const actors = [...new Set(['player', request?.actor, request?.partner].filter((id): id is string => typeof id === 'string'))];
          pendingBeats.push({ label: `${event.type}${event.type === 'contact' ? `:${event.contactId}` : ''}`, actionId: event.actionId, actors });
        }
        actionLog.push({
          t: Math.round(performance.now()), seq: nextSeq(), at: performance.now(), event, heldItemId: townEngine.familyHouse?.heldItemId ?? null,
          heldBy: Object.fromEntries(watchedProps.map((id) => [id, live.getHeldPropOwner(id)?.id ?? null])),
        });
      });
      // Every stage command, logged as it is sent: a walkTo or turnTo to a seated actor ends their sit as superseded (town-action-runner.ts:1203-1216).
      const send = live.send.bind(live);
      live.send = (command) => {
        commandLog.push({ seq: nextSeq(), at: performance.now(), type: command.type, actorId: 'actorId' in command ? command.actorId : null });
        send(command);
      };
      const startAction = live.startAction.bind(live);
      live.startAction = (request) => {
        requestLog.push({ actionId: request.actionId, action: request.action, mode: request.mode, actor: request.actor.id,
          partner: request.partner?.id ?? null, target: targetLabel(request.target), vessel: request.vessel?.id ?? null, contacts: request.contacts.map(({ id }) => id),
      contactProps: request.contacts.map(({ prop }) => prop?.id ?? null), step: townEngine.familyHouse?.step ?? null, usedClip: null });
        startAction(request);
      };
      if (camera === 'overview') live.setZoomStep(1);
      stage = live;
      return live;
    },
  },
};

createRoot(requireValue(document.getElementById('house'), 'root')).render(
  <CoquiProvider services={services}>
    <NocheRoot>
      <TownRoomScreen active pack={pack} packCode="es" assets={kit.assets} onOpenMap={openMap}
        onOpenCloset={unexpected} onStartStageExam={unexpected} onStartGrowUp={unexpected} />
      <NocheTabBar selected="map" names={SPANISH.tabNames} course={{ lang: 'es' }} onSelect={unexpected} />
    </NocheRoot>
  </CoquiProvider>,
);

const bodyModel = resolveCharacterBodyModelId(appearance.bodyId);
const hairModel = resolveCharacterHairModelId(appearance.hairId);
function expected() { return kit.expectedModels(room, bodyModel, hairModel); }

function progress() {
  const view = townEngine.familyHouse;
  return view ? { step: view.step, quest: view.quest, completedQuests: [...view.completedQuests], provenNeeds: [...view.provenNeeds],
    heldItemId: view.heldItemId, heldPropId: view.heldPropId, heldLiquidId: view.heldLiquidId, room: view.room } : null;
}

function status() {
  const stats = stage?.getStats();
  const view = townEngine.familyHouse;
  const canvas = document.querySelector('.town-room-screen canvas');
  return {
    ready: stats !== undefined && stats.currentSceneId === snapshot?.sceneId && stats.draws > 0 && stats.triangles > 0 &&
      stats.activeConcurrentGlbs === 0 && render.frames > 0 && !view?.playback &&
      viewport?.width === innerWidth && viewport.height === innerHeight,
    mode, profile: profileKey, camera, room, scene: stats?.currentSceneId ?? null, progress: progress(), mapOpens, step: view?.step ?? null, playback: Boolean(view?.playback), waitsForTimeout: view?.waitsForTimeout ?? false,
    heldItemId: view?.heldItemId ?? null, heldCanDrink: view?.heldCanDrink ?? false, choices: view?.choices ?? [],
    errors: [...errors], frames: render.frames, steps: [...steps],
    canvas: canvas ? { width: canvas.clientWidth, height: canvas.clientHeight } : null,
    stats: stats ?? null, cameraState: stage?.getCameraState() ?? null,
    assets: summarizeDecodes(kit, expected()), motion: [...motionLog], actions: [...actionLog], commands: [...commandLog], seq: sequence,
    requests: [...requestLog], houseInputs: [...houseInputs], animals: stage?.getAnimalStates() ?? [],
    caption: document.querySelector('.town-caption-card .noche-caption')?.textContent ?? null,
    appearance: { body: appearance.bodyId, hair: appearance.hairId, skin: appearance.skinToneId },
    heldBy: Object.fromEntries(watchedProps.map((id) => [id, stage?.getHeldPropOwner(id)?.id ?? null])),
  };
}

function context(): probes.ProbeContext {
  const sceneId = requireValue(stage, 'stage').getStats().currentSceneId;
  const profile = house?.profile.rooms.find((entry) => entry.id === sceneId);
  return {
    stage: requireValue(stage, 'stage'), render, spec: requireValue(scenes[sceneId], sceneId),
    snapshot: requireValue(snapshot, 'snapshot'), expectedPlacements: profile?.placements ?? null, loaderPeak: kit.loads.peak,
  };
}

type Command =
  | { kind: 'zoom'; step: 1 | 2 }
  | { kind: 'probe'; name: 'budgets' | 'duplicates' | 'occlusion' | 'layout' | 'lighting'; peak?: probes.PeakWindow }
  | { kind: 'coverage' }
  | { kind: 'tapProbe'; targets: probes.TapRequest[]; placement: 'entry' | 'approach' }
  | { kind: 'locate'; requests: probes.TapRequest[] }
  | { kind: 'heldOwner'; ids?: string[] }
  | { kind: 'attachGlass' }
  | { kind: 'takeBeats' }
  | { kind: 'captureNow'; label: string; actors: string[]; animals?: boolean }
  | { kind: 'script' }
  | { kind: 'visibility'; actors: string[] }
  | { kind: 'actorNodes'; id: string }
  | { kind: 'catCrop'; label: string; ratio: number }
  | { kind: 'pose'; actor: string; prop: string }
  | { kind: 'grounding'; actors: string[] }
  | { kind: 'cues'; step: string }
  | { kind: 'kv' }
  | { kind: 'pbr' }
  | { kind: 'awayFromCat' }
  | { kind: 'frame' }
  | { kind: 'camera' }
  | { kind: 'peak'; seconds: number }
  | { kind: 'rigMorphs'; id: string }
  | { kind: 'save' }
  | { kind: 'project'; targets: { kind: 'actor' | 'item' | 'doorway'; id: string }[] }
  | { kind: 'advance'; seconds: number; stepMs: number; sample: boolean; until?: readonly string[] };

let virtualNow = 0;
async function command(cmd: Command): Promise<unknown> {
  const live = requireValue(stage, 'stage');
  switch (cmd.kind) {
    case 'zoom':
      live.setZoomStep(cmd.step);
      return live.getCameraState();
    case 'coverage': {
      // How many authored targets of the room are on screen in the current camera.
      const spec = context().spec;
      const anchors = targetAnchors(spec, spec.spawn, new Set());
      const visible = anchors.filter(({ target }) => live.projectTargetToScreen(target)?.visible === true).length;
      return { visible, total: anchors.length };
    }
    case 'save':
      persistSave();
      return progress();
    case 'rigMorphs': {
      // The morph meshes of one actor's rig and their target names in index order (what a morph track must match).
      const root = render.scene ? probes.actorRoots(render.scene).get(cmd.id) : undefined;
      const found: string[] = [];
      root?.traverse((node) => {
        if (node instanceof THREE.Mesh && node.morphTargetDictionary) {
          found.push(`${node.name}:[${Object.entries(node.morphTargetDictionary).sort((a, b) => a[1] - b[1]).map(([name]) => name).join(',')}]`);
        }
      });
      return found;
    }
    case 'peak': {
      // The room's own idle animation (a periodic blink, a drifting mote) adds a few draws on some frames, and it runs on the
      // real clock: the budget is the largest frame the stage really draws over a window longer than its period.
      const window = { min: [Infinity, Infinity], max: [0, 0], frames: new Set<number>() };
      const started = performance.now();
      await new Promise<void>((resolve) => {
        const tick = () => {
          const stats = live.getStats();
          window.frames.add(render.frames);
          window.min = [Math.min(window.min[0] ?? Infinity, stats.draws), Math.min(window.min[1] ?? Infinity, stats.triangles)];
          window.max = [Math.max(window.max[0] ?? 0, stats.draws), Math.max(window.max[1] ?? 0, stats.triangles)];
          if (performance.now() - started >= cmd.seconds * 1000) resolve();
          else requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
      });
      return { samples: window.frames.size, seconds: cmd.seconds, minDraws: window.min[0], maxDraws: window.max[0], minTriangles: window.min[1], maxTriangles: window.max[1] };
    }
    case 'camera': {
      // One reading of the camera the learner sees: stage state plus the rendered camera's own position and field of view.
      const state = live.getCameraState();
      const rendered = render.camera;
      const lens = rendered instanceof THREE.PerspectiveCamera ? rendered : null;
      return {
        zoomStep: state.zoomStep, corner: state.corner, fade: state.fadeOpacity, yaw: state.yawRadians,
        position: [state.position.x, state.position.y, state.position.z], target: [state.target.x, state.target.y, state.target.z],
        rendered: rendered ? rendered.position.toArray() : null, fov: lens?.fov ?? null, frames: render.frames,
      };
    }
    case 'frame': {
      // The camera and where the room's exits fall, after the stage has framed the room.
      const spec = context().spec;
      return {
        scene: spec.id, camera: live.getCameraState(), viewport: { width: innerWidth, height: innerHeight },
        player: live.projectTargetToScreen({ kind: 'actor', id: 'player' }),
        exits: spec.doorways.map((door) => ({ id: door.id, point: live.projectTargetToScreen({ kind: 'doorway', id: door.id }) })),
      };
    }
    case 'kv': return kvDump();
    case 'pbr': return probes.pbrReading(context(), pbrRequests);
    case 'takeBeats': return beatLog.splice(0);
    case 'visibility': return probes.visibility(context(), cmd.actors);
    case 'pose': return probes.poseCheck(context(), cmd.actor, cmd.prop);
    case 'grounding': return probes.grounding(context(), cmd.actors);
    case 'cues': return house?.profile.cues[cmd.step] ?? [];
    case 'catCrop': {
      // A one-frame capture at a higher pixel ratio (the live stage keeps the production cap), then back.
      const renderer = requireValue(render.renderer, 'renderer');
      const before = renderer.getPixelRatio();
      renderer.setPixelRatio(cmd.ratio);
      pendingBeats.push({ label: cmd.label, actionId: 'capture', actors: ['player'], animals: true, catCrop: true });
      virtualNow = Math.max(virtualNow, performance.now()) + 16;
      live.stepFrameForTest(virtualNow);
      const taken = beatLog.splice(0);
      renderer.setPixelRatio(before);
      virtualNow += 16;
      live.stepFrameForTest(virtualNow);
      return taken;
    }
    case 'actorNodes': {
      // Every hit proxy of one actor in the scene and where its root stands (a count above one is a duplicate).
      const found: { actor: string; root: string; position: number[]; meshes: number }[] = [];
      render.scene?.traverseVisible((node) => {
        const target = (node.userData as Record<string, unknown>)['stageTarget'] as { kind: string; id: string } | undefined;
        if ((node.userData as Record<string, unknown>)['isHitProxy'] === true && target?.kind === 'actor' && (cmd.id === '*' || target.id === cmd.id) && node.parent) {
          let meshes = 0; node.parent.traverseVisible((child) => { if ((child as { isMesh?: boolean }).isMesh === true) meshes += 1; });
          found.push({ actor: target.id, root: node.parent.name || node.parent.type, position: node.parent.getWorldPosition(new THREE.Vector3()).toArray().map((v) => Math.round(v * 100) / 100), meshes });
        }
      });
      return found;
    }
    case 'script': {
      const flag = (townEngine.exportSave().worldFlags as Record<string, { scriptState?: Record<string, unknown> }>)['quest.family_house'];
      return flag?.scriptState ?? null;
    }
    case 'locate': return cmd.requests.map((request) => {
      const found = probes.locateTarget(context(), request);
      return { request, target: found.target, approach: found.approach, error: found.error };
    });
    case 'heldOwner': {
      const ids = cmd.ids ?? [...watchedProps, 'item_drinking_glass', 'living_empty_glass', 'porch_water_glass_full', 'porch_juice_glass_full', 'item_banana'];
      return Object.fromEntries(ids.map((id) => [id, live.getHeldPropOwner(id)?.id ?? null]));
    }
    case 'attachGlass': {
      // The stage's own restore for a carried item: a pick-up whose vessel is already in the hand.
      const actionId = `proof-attach-${String(requestLog.length)}`;
      // No room but the porch authors a glass, so the harness adds one to the snapshot at the kid's feet first.
      const current = requireValue(snapshot, 'snapshot');
      if (!current.items.some((item) => item.id === 'item_drinking_glass')) {
        const kid = current.actors.find((actor) => actor.id === 'player');
        snapshot = { ...current, items: [...current.items, { id: 'item_drinking_glass', position: kid?.position ?? null, state: 'normal' }] };
        live.apply(snapshot);
        virtualNow = Math.max(virtualNow, performance.now()) + 16;
        live.stepFrameForTest(virtualNow);
      }
      live.startAction({ version: 1, actionId, action: 'pickUp', mode: 'oneShot', roomId: context().spec.id,
        actor: { kind: 'actor', id: 'player' }, target: null, vessel: { kind: 'item', id: 'item_drinking_glass' }, gear: [],
        partner: null, contacts: [] });
      return actionId;
    }
    case 'captureNow': {
      pendingBeats.push({ label: cmd.label, actionId: 'capture', actors: cmd.actors, ...cmd.animals ? { animals: true } : {} });
      virtualNow = Math.max(virtualNow, performance.now()) + 16;
      live.stepFrameForTest(virtualNow);
      return beatLog.splice(0);
    }
    case 'awayFromCat': {
      // The farthest published place from the cat, so the kid is not between the camera and the cat. The stand spots come first;
      // a room that publishes none falls back to the doorway walk points and the spawn.
      const spec = context().spec;
      const cat = live.getAnimalStates().find((animal) => animal.kind === 'cat');
      const catAt = cat?.worldPosition;
      const spots = Object.values(spec.standSpots ?? {}).map((spot) => ({ id: spot.id, world: spot.position, layout: spot.layoutPoint, source: 'stand spot' }));
      const candidates = spots.length ? spots : [
        { id: 'spawn', world: spec.spawn, layout: worldPointToLayout(spec.floorSpace, spec.spawn), source: 'spawn' },
        ...spec.doorways.map((door) => ({ id: door.id, world: door.walkTo, layout: worldPointToLayout(spec.floorSpace, door.walkTo), source: 'doorway walk point' })),
      ];
      if (!cat || !catAt || !candidates.length) return { moved: false, reason: cat ? 'no candidates' : 'no cat', standSpots: spots.length };
      const byDistance = [...candidates].sort((a, b) => Math.hypot(b.world.x - catAt.x, b.world.z - catAt.z) - Math.hypot(a.world.x - catAt.x, a.world.z - catAt.z));
      let far = byDistance[0] ?? candidates[0];
      if (!far) return { moved: false, reason: 'no candidates' };
      let cameraKeepsCat = true;
      for (const spot of byDistance) {
        far = spot;
        placedScene = spec.id;
        placeAt = spot.layout;
        live.apply(requireValue(snapshot, 'snapshot'));
        virtualNow = Math.max(virtualNow, performance.now());
        for (let frame = 0; frame < 4; frame += 1) { virtualNow += 16; live.stepFrameForTest(virtualNow); }
        const seen = projectWorld({ x: catAt.x, y: catAt.y + 0.15, z: catAt.z });
        cameraKeepsCat = Boolean(seen && seen.x > 45 && seen.y > 45 && seen.x < innerWidth - 45 && seen.y < innerHeight - 45);
        // The farthest spot that still keeps the cat in the camera's frame.
        if (cameraKeepsCat || camera === 'overview') break;
      }
      const at = cat.worldPosition;
      const covering = spec.obstacles.filter((box) => at.x >= box.minX && at.x <= box.maxX && at.z >= box.minZ && at.z <= box.maxZ).map((box) => box.id);
      const props = spec.props.filter((prop) => at.x >= prop.bounds3d.minX && at.x <= prop.bounds3d.maxX && at.z >= prop.bounds3d.minZ && at.z <= prop.bounds3d.maxZ)
        .map((prop) => `${prop.id} ${(prop.bounds3d.maxX - prop.bounds3d.minX).toFixed(2)}x${(prop.bounds3d.maxZ - prop.bounds3d.minZ).toFixed(2)} m, ${(prop.bounds3d.maxY - prop.bounds3d.minY).toFixed(3)} m high`);
      return { moved: true, cameraKeepsCat, spot: `${far.source} ${far.id}`, standSpots: spots.length, cat: at, obstaclesCoveringCat: covering, propsUnderCat: props };
    }
    case 'tapProbe': {
      // Stand at the stage's own approach for each target, then measure the tap area (D7).
      const results: unknown[] = [];
      for (const request of cmd.targets) {
        const located = probes.locateTarget(context(), request);
        if (!located.target || (cmd.placement === 'approach' && !located.approach)) {
          results.push({ request, error: located.error ?? `the stage publishes no approach for ${request.kind}:${request.id}` });
          continue;
        }
        if (cmd.placement === 'approach' && located.approach) {
          placedScene = context().spec.id;
          placeAt = located.approach.point;
          live.apply(requireValue(snapshot, 'snapshot'));
          virtualNow = Math.max(virtualNow, performance.now());
          for (let frame = 0; frame < 3; frame += 1) { virtualNow += 16; live.stepFrameForTest(virtualNow); }
        }
        const measure = probes.measureTap(context(), probes.locateTarget(context(), request));
        results.push({ request, placement: cmd.placement, approach: located.approach ? { ...located.approach, source: 'resolveTargetApproach' } : null, measure,
          camera: live.getCameraState(), player: live.projectTargetToScreen({ kind: 'actor', id: 'player' }) });
      }
      return results;
    }
    case 'project':
      return cmd.targets.map((target) => {
        const point = live.projectTargetToScreen(target);
        return { target, point, pick: point?.visible ? live.pickTargetAtScreenPos(point.x, point.y) : null };
      });
    case 'advance': {
      // One synchronous loop: the stage's real animation-frame loop cannot run between two samples of it. `until` stops it inside the page
      // once the cat's clips have shown that order, so the sampled timeline is one uninterrupted stretch of animation history.
      virtualNow = Math.max(virtualNow, performance.now());
      const timeline: { t: number; phase: string; clip: string; x: number; z: number }[] = [];
      const order = cmd.until ? orderTracker(cmd.until) : null;
      const framesBefore = render.frames;
      let steps = 0;
      for (let elapsed = 0; elapsed < cmd.seconds * 1000; elapsed += cmd.stepMs) {
        virtualNow += cmd.stepMs;
        live.stepFrameForTest(virtualNow);
        steps += 1;
        if (cmd.sample) {
          for (const animal of live.getAnimalStates()) {
            if (animal.kind !== 'cat') continue;
            timeline.push({ t: (elapsed + cmd.stepMs) / 1000, phase: animal.phase, clip: animal.clipName,
              x: animal.worldPosition.x, z: animal.worldPosition.z });
            order?.push(animal.clipName);
          }
        }
        if (order?.done) break;
      }
      return { timeline, animals: live.getAnimalStates(), stepSeconds: cmd.stepMs / 1000, orderSeen: order?.done ?? null, steps, drawn: render.frames - framesBefore };
    }
    case 'probe':
      switch (cmd.name) {
        case 'budgets': return probes.budgets(context(), cmd.peak);
        case 'duplicates': return probes.duplicates(context());
        case 'occlusion': return probes.occlusion(context());
        case 'layout': return probes.layout(context());
        case 'lighting':
          return await new Promise((resolve) => {
            lightingRequest = resolve;
            live.stepFrameForTest(performance.now() + 16);
          });
      }
  }
}

declare global {
  interface Window {
    readonly __HOUSE_PROOF__?: ReturnType<typeof status>;
    readonly __HOUSE_PROOF_CMD__?: (cmd: Command) => Promise<unknown>;
  }
}
Object.defineProperties(window, {
  __HOUSE_PROOF__: { get: status },
  __HOUSE_PROOF_CMD__: { value: command },
});
