import { ALLOW_ALL_ENTITLEMENTS, makeCharacterAppearance, Mulberry32, SPANISH, type CharacterAppearance,
  type TownActionEvent, type TownSave, type TownStageSnapshot, type TownStageViewport } from '@coqui/contracts';
import {
  DEFAULT_KID_APPEARANCE, HAIR_COLOR_SWATCHES, HAIR_STYLES, KID_BODIES, PRIMARY_COLOR_SWATCHES,
  SKIN_TONE_SWATCHES, TownRoomScreen,
} from '@coqui/feature-town';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost } from '@coqui/testing';
import {
  MOBILE_STAGE_LIMITS, resolveCharacterBodyModelId, resolveCharacterHairModelId, ThreeTownStage,
} from '@coqui/town-stage';
import { NocheRoot, NocheTabBar } from '@coqui/ui';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { houseQuestNumber, TownWorldEngine } from '@coqui/world';
import { createRoot } from 'react-dom/client';
import type { TownPoint } from '@coqui/contracts';
import { requireValue, targetAnchors } from './fixture.ts';
import { fixture, modelIds } from './local-pack.ts';
import { RenderObserver } from './observe.ts';
import { createAssetKit, loadHouseProfile, summarizeDecodes } from './proof-assets.ts';
import { createClipResolver, preloadMotion, type MotionChoice } from './proof-motion.ts';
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
  const at = <T extends { id: string }>(list: readonly T[], id: string) => requireValue(list.find((entry) => entry.id === id), id).id;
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
const progressStore = new PalabrasStore(host.keyValueStore, host.clock);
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
    scriptedPropIds: { family_house_front: new Set(['porch_shutters', 'porch_chair_empty_glass', 'porch_side_table',
      'porch_table_water', 'porch_table_juice']) },
  },
});
if (idle === 'pin') {
  // Static checkpoints stay on their task caption: the idle-help nudge would otherwise swap it mid-capture.
  const dispatchFamilyHouse = townEngine.dispatchFamilyHouse.bind(townEngine);
  townEngine.dispatchFamilyHouse = (cue, input) => (input.kind === 'timeout' ? false : dispatchFamilyHouse(cue, input));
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
const currentSteps = () => { trackStep(); return steps.slice(-4).reverse(); };

const render = new RenderObserver();
let stage: ThreeTownStage | undefined;
let snapshot: TownStageSnapshot | undefined;
let viewport: TownStageViewport | undefined;
const errors: string[] = [];
const actionLog: { t: number; event: TownActionEvent; heldBy: Record<string, string | null>; heldItemId: string | null }[] = [];
const motionLog: MotionChoice[] = [];
const requestLog: { actionId: string; action: string; actor: string; partner: string | null; contacts: string[] }[] = [];
const watchedProps = ['ta_fh_front_water', 'front_water', 'porch_table_water', 'ta_fh_front_juice', 'porch_table_juice',
  'ta_fh_front_drinking_glass', 'porch_chair_empty_glass'];
let lightingRequest: ((value: ReturnType<typeof probes.readLighting>) => void) | null = null;
render.afterFrame = (renderer) => {
  const gl = renderer.getContext();
  const code = gl.getError();
  if (!(gl instanceof WebGL2RenderingContext) || gl.isContextLost() || code !== gl.NO_ERROR) {
    errors.push(`WebGL2 failure on draw ${String(render.frames)} (error ${String(code)})`);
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
        sfxEnabled: false, texturesBaseUrl: null,
        // Outside the enhanced pass the stage keeps its own clips (D5).
        ...house && motions ? { actionClipResolver: createClipResolver(house.profile, motions, currentSteps, motionLog) } : {},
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
        actionLog.push({
          t: Math.round(performance.now()), event, heldItemId: townEngine.familyHouse?.heldItemId ?? null,
          heldBy: Object.fromEntries(watchedProps.map((id) => [id, live.getHeldPropOwner(id)?.id ?? null])),
        });
      });
      const startAction = live.startAction.bind(live);
      live.startAction = (request) => {
        requestLog.push({ actionId: request.actionId, action: request.action, actor: request.actor.id,
          partner: request.partner?.id ?? null, contacts: request.contacts.map(({ id }) => id) });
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
    assets: summarizeDecodes(kit, expected()), motion: [...motionLog], actions: [...actionLog],
    requests: [...requestLog], animals: stage?.getAnimalStates() ?? [],
    caption: document.querySelector('.town-caption-card .noche-caption')?.textContent ?? null,
    appearance: { body: appearance.bodyId, hair: appearance.hairId, skin: appearance.skinToneId },
    heldBy: Object.fromEntries(watchedProps.map((id) => [id, stage?.getHeldPropOwner(id)?.id ?? null])),
  };
}

function context(): probes.ProbeContext {
  const sceneId = requireValue(stage, 'stage').getStats().currentSceneId ?? room;
  const profile = house?.profile.rooms.find((entry) => entry.id === sceneId);
  return {
    stage: requireValue(stage, 'stage'), render, spec: requireValue(scenes[sceneId], sceneId),
    snapshot: requireValue(snapshot, 'snapshot'), expectedPlacements: profile?.placements ?? null,
  };
}

type Command =
  | { kind: 'zoom'; step: 1 | 2 }
  | { kind: 'probe'; name: 'budgets' | 'duplicates' | 'occlusion' | 'layout' | 'lighting' }
  | { kind: 'coverage' }
  | { kind: 'tapProbe'; targets: probes.TapRequest[] }
  | { kind: 'frame' }
  | { kind: 'save' }
  | { kind: 'project'; targets: { kind: 'actor' | 'item' | 'doorway'; id: string }[] }
  | { kind: 'advance'; seconds: number; stepMs: number; sample: boolean };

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
    case 'frame': {
      // The camera and where the room's exits fall, after the stage has framed the room.
      const spec = context().spec;
      return {
        scene: spec.id, camera: live.getCameraState(), viewport: { width: innerWidth, height: innerHeight },
        player: live.projectTargetToScreen({ kind: 'actor', id: 'player' }),
        exits: spec.doorways.map((door) => ({ id: door.id, point: live.projectTargetToScreen({ kind: 'doorway', id: door.id }) })),
      };
    }
    case 'tapProbe': {
      // Stand at the stage's own approach for each target, then measure the tap area (D7).
      const results: unknown[] = [];
      for (const request of cmd.targets) {
        const located = probes.locateTarget(context(), request);
        if (!located.target || !located.approach) {
          results.push({ request, error: located.error ?? `the stage publishes no approach for ${request.kind}:${request.id}` });
          continue;
        }
        placedScene = context().spec.id;
        placeAt = located.approach.point;
        live.apply(requireValue(snapshot, 'snapshot'));
        virtualNow = Math.max(virtualNow, performance.now());
        for (let frame = 0; frame < 3; frame += 1) { virtualNow += 16; live.stepFrameForTest(virtualNow); }
        const measure = probes.measureTap(context(), probes.locateTarget(context(), request));
        results.push({ request, approach: { ...located.approach, source: 'resolveTargetApproach' }, measure,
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
      virtualNow = Math.max(virtualNow, performance.now());
      const timeline: { t: number; phase: string; clip: string; x: number; z: number }[] = [];
      for (let elapsed = 0; elapsed < cmd.seconds * 1000; elapsed += cmd.stepMs) {
        virtualNow += cmd.stepMs;
        live.stepFrameForTest(virtualNow);
        if (cmd.sample) {
          for (const animal of live.getAnimalStates()) {
            if (animal.kind !== 'cat') continue;
            timeline.push({ t: elapsed / 1000, phase: animal.phase, clip: animal.clipName,
              x: animal.worldPosition.x, z: animal.worldPosition.z });
          }
        }
      }
      return { timeline, animals: live.getAnimalStates() };
    }
    case 'probe':
      switch (cmd.name) {
        case 'budgets': return probes.budgets(context());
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
