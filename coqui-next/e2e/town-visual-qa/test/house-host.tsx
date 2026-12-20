import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { ALLOW_ALL_ENTITLEMENTS, Mulberry32, SPANISH, type TownSave,
  type TownStageSnapshot, type TownStageViewport } from '@coqui/contracts';
import { DEFAULT_KID_APPEARANCE, TownRoomScreen } from '@coqui/feature-town';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost } from '@coqui/testing';
import { ThreeTownStage } from '@coqui/town-stage';
import { NocheRoot, NocheTabBar } from '@coqui/ui';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { houseQuestNumber, TownWorldEngine } from '@coqui/world';
import { createRoot } from 'react-dom/client';
import { FRONT } from './cases.ts';
import { requireValue } from './fixture.ts';
import { auditHouse } from './house-audits.ts';
import { checkpoints, GLASS, names } from './house-cases.ts';
import { fixture, modelIds } from './local-pack.ts';
import { RenderObserver } from './observe.ts';

const name = requireValue(names.find((key) => key === location.search.slice(1)), 'checkpoint');
const { room, step } = checkpoints[name];
const { pack, scenes } = fixture;
const host = createFakeHost();
host.speechListener.isAvailable = false;
const progressStore = new PalabrasStore(host.keyValueStore, host.clock);
const initialSave: TownSave = {
  schemaVersion: 1, townDay: 1, timeBlock: 'morning', currentBuildingId: 'family_house',
  currentRoomId: room, money: 20, slumpLevel: 0, ownedHomeItems: [], activePlans: [],
  appearance: DEFAULT_KID_APPEARANCE, dialogueCooldowns: {}, normalDailyNeedTarget: 3,
  lastRealDayUtc: '1970-01-01',
  worldFlags: {
    characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1',
    'quest.family_house': {
      v: 1, questNumber: houseQuestNumber(step), taughtLedger: {}, provenNeeds: [],
      heldItemId: null, heldPropId: null, heldLiquidId: null, heldCanDrink: false,
      scriptState: {
        scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [],
        porchDoor: name === 'door' ? 'open' : 'closed',
        porchShutters: name === 'window' || name === 'door' ? 'open' : 'closed',
        abuelaAt: name === 'window' ? 'at_window' : name === 'door' || name === 'glass' ? 'porch'
          : name === 'living' ? 'kitchen' : 'inside',
        porchChairEmptyGlass: name === 'glass' ? 'on_chair' : 'off',
      },
    },
  },
};
const townEngine = new TownWorldEngine({
  pack, initialSave, clock: host.clock, progress: progressStore, rng: new Mulberry32(42),
  familyHouse: {
    houseTurns: requireValue(pack.houseTurns, 'house turns'), availableRecordings: pack.recordedClipIds,
    scriptedPropIds: { [FRONT]: new Set(['porch_shutters', 'porch_chair_empty_glass', 'porch_side_table',
      'porch_table_water', 'porch_table_juice']) },
  },
});
// Keep static QA checkpoints pinned on their task caption across all viewport captures so the
// 12-second idle-help nudge never swaps out the caption mid-click or between resizes.
const dispatchFamilyHouse = townEngine.dispatchFamilyHouse.bind(townEngine);
townEngine.dispatchFamilyHouse = (cue, input) => (
  input.kind === 'timeout' ? false : dispatchFamilyHouse(cue, input)
);

const render = new RenderObserver();
const loader = new GLTFLoader();
let stage: ThreeTownStage | undefined;
let snapshot: TownStageSnapshot | undefined;
let viewport: TownStageViewport | undefined;
const errors: string[] = [];
render.afterFrame = (renderer) => {
  const gl = renderer.getContext();
  const code = gl.getError();
  if (!(gl instanceof WebGL2RenderingContext) || gl.isContextLost() || code !== gl.NO_ERROR) {
    errors.push(`WebGL2 failure on draw ${String(render.frames)} (error ${String(code)})`);
  }
};
const missing = new Set<string>();
const unexpected = () => { throw new Error('Unexpected navigation from the Family House'); };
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
        sceneResolver: (id) => requireValue(scenes[id], id), allowFallbackScene: false,
        createRenderer: render.createRenderer, loadGltf: (url) => loader.loadAsync(url),
        sfxEnabled: false, texturesBaseUrl: null,
      });
      const apply = live.apply.bind(live);
      const resize = live.resize.bind(live);
      live.apply = (value) => { snapshot = value; apply(value); };
      live.resize = (value) => { viewport = value; resize(value); };
      await live.initialize();
      live.subscribe((event) => {
        if (event.type === 'error' && !(event.code === 'assetLoadFailed' && missing.has(event.detail))) {
          errors.push(event.detail);
        }
      });
      stage = live;
      return live;
    },
  },
};

function assets(id: string) {
  if (modelIds.has(id)) return `/qa-model/${id}.glb`;
  missing.add(`Failed to load GLB "${id}": no local model`);
  throw new Error('no local model');
}

createRoot(requireValue(document.getElementById('house'), 'root')).render(
  <CoquiProvider services={services}>
    <NocheRoot>
      <TownRoomScreen active pack={pack} packCode="es" assets={assets} onOpenMap={unexpected}
        onOpenCloset={unexpected} onStartStageExam={unexpected} onStartGrowUp={unexpected} />
      <NocheTabBar selected="map" names={SPANISH.tabNames} course={{ lang: 'es' }} onSelect={unexpected} />
    </NocheRoot>
  </CoquiProvider>,
);

function status() {
  const stats = stage?.getStats();
  const view = townEngine.familyHouse;
  return {
    ready: stats?.currentSceneId === room && stats.draws > 0 && stats.triangles > 0 &&
      stats.activeConcurrentGlbs === 0 && render.frames > 0 && !view?.playback &&
      viewport?.width === innerWidth && viewport.height === innerHeight,
    step: view?.step, errors: [...errors], frames: render.frames,
    held: view?.heldItemId === 'item_drinking_glass' && stage?.getHeldPropOwner(GLASS)?.id === 'player',
  };
}

function audit() {
  return auditHouse(name, requireValue(stage, 'stage'), render, requireValue(scenes[room], room),
    requireValue(snapshot, 'snapshot'), requireValue(viewport, 'viewport'), status().held);
}

declare global {
  interface Window {
    readonly __HOUSE_QA__?: ReturnType<typeof status>;
    readonly __HOUSE_AUDIT__?: ReturnType<typeof audit>;
  }
}
Object.defineProperties(window, {
  __HOUSE_QA__: { get: status },
  __HOUSE_AUDIT__: { get: audit },
});
