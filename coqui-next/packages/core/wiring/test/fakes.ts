import type {
  ProgressStore,
  TownEngine,
  TownSnapshot,
  TownStage,
  TownStageEvent,
  TownStageOptions,
} from "@coqui/contracts";
import { vi } from "vitest";
import type { CoquiServices } from "../src/index.ts";

export function unexpected(): never {
  throw new Error("Unexpected fake service call");
}

const done = () => Promise.resolve();

function signal<T>() {
  const listeners = new Set<(value: T) => void>();
  const unsubscribe = vi.fn();
  const changes = {
    subscribe: vi.fn((listener: (value: T) => void) => {
      listeners.add(listener);
      return () => {
        unsubscribe();
        listeners.delete(listener);
      };
    }),
  };

  return {
    changes,
    unsubscribe,
    emit(value: T) {
      for (const listener of listeners) listener(value);
    },
  };
}

export function fakeProgress(minutes = 0) {
  const updates = signal<undefined>();
  const store: ProgressStore = {
    changes: updates.changes,
    raw: {},
    words: [],
    word: unexpected,
    story: unexpected,
    played: unexpected,
    due: unexpected,
    heard: unexpected,
    answer: unexpected,
    storyFinished: unexpected,
    presume: unexpected,
    listened: unexpected,
    hasRead: unexpected,
    markRead: unexpected,
    addMinutes: unexpected,
    get minutes() { return minutes; },
    streak: 0,
    openForSpeaking: unexpected,
    setting: unexpected,
    setSetting: unexpected,
    added: [],
    add: unexpected,
    levelResult: null,
    export: unexpected,
    import: unexpected,
    reset: unexpected,
  };
  return {
    store,
    updates,
    save(nextMinutes: number) {
      minutes = nextMinutes;
      updates.emit(undefined);
    },
  };
}

export function fakeWorld(money = 0) {
  const updates = signal<TownSnapshot>();
  let state: TownSnapshot = {
    currentBuildingId: "home",
    currentRoomId: null,
    timeBlock: "morning",
    townDay: 1,
    learnerLevel: "a1",
    areaNeeds: {},
    buildingNeeds: {},
    slumpTier: "none",
    activePrompt: null,
    homeItemStates: {},
    ownedHomeItems: [],
    activePlans: [],
    money,
    appearance: {
      sex: "male",
      bodyId: "body",
      skinToneId: "skin",
      hairId: "hair",
      hairColorId: "hairColor",
      primaryColorId: "primary",
      accentColorId: "accent",
      gearIds: [],
    },
    unlockedBuildingIds: new Set(),
    quietMode: false,
  };
  const engine: TownEngine = {
    changes: updates.changes,
    get state() { return state; },
    dispatch: unexpected,
    exportSave: unexpected,
    loadSave: unexpected,
  };
  return {
    engine,
    updates,
    step(patch: Partial<TownSnapshot>) {
      const previous = state;
      state = { ...state, ...patch };
      updates.emit(previous);
    },
  };
}

export function fakeServices(overrides: Partial<CoquiServices> = {}): CoquiServices {
  return {
    courseCatalog: {
      load: done,
      places: [],
      meta: unexpected,
      story: unexpected,
      book: unexpected,
      pairs: [],
      pairFor: unexpected,
      levelItems: [],
      callFor: unexpected,
      clip: unexpected,
      fixedClip: unexpected,
      goodbyeWords: [],
      linesWith: unexpected,
    },
    language: {
      code: "es",
      englishName: "Spanish",
      nativeName: "Spanish",
      recognitionLocale: "es",
      direction: "ltr",
      script: "Latn",
      partnerName: "Partner",
      callAgentId: "",
      micWords: {
        ready: "",
        listening: "",
        thinking: "",
        theySpeak: "",
        right: "",
        notYet: "",
      },
      tabNames: { library: "", words: "", map: "", speak: "", me: "" },
      a11yWords: {},
    },
    appNavigator: { go: vi.fn(), back: vi.fn() },
    entitlements: {
      plan: "free",
      changes: signal<undefined>().changes,
      has: () => false,
      priceOf: () => null,
      callMinutes: () => null,
      buy: unexpected,
      restore: unexpected,
    },
    wordDictionary: { languageCode: "es", lookup: () => Promise.resolve([]) },
    progressStore: fakeProgress().store,
    townEngine: fakeWorld().engine,
    keyValueStore: { read: () => null, write: unexpected },
    clock: { nowMs: () => 0 },
    rng: { next: () => 0.5 },
    haptics: { tick: vi.fn(), unlock: vi.fn() },
    appInfo: { build: "0", isWeb: true, isIos: false, isAndroid: false, installed: false,
      callsAllowed: false },
    clipPlayer: {
      unlock: done,
      preload: () => Promise.resolve([]),
      play: () => Promise.resolve(false),
      tone: vi.fn(),
      noiseBurst: vi.fn(),
      loop: vi.fn(),
      muted: false,
      stop: done,
    },
    speechListener: { available: () => Promise.resolve(false), listen: unexpected },
    phoneVoice: { canSpeak: () => false, speak: () => Promise.resolve(false), stop: done },
    externalUrlOpener: () => Promise.resolve(false),
    bookFileStore: { writeBook: unexpected, readBook: () => Promise.resolve(null), deleteBook: done },
    townStageFactory: { create: unexpected },
    ...overrides,
  };
}

export function fakeStage() {
  const events = signal<TownStageEvent>();
  const stage = {
    apply: vi.fn<TownStage["apply"]>(),
    send: vi.fn<TownStage["send"]>(),
    subscribe: events.changes.subscribe,
    resize: vi.fn<TownStage["resize"]>(),
    setActive: vi.fn<TownStage["setActive"]>(),
    dispose: vi.fn<TownStage["dispose"]>(),
  } satisfies TownStage;

  return { stage, events };
}

export function stageOptions(): TownStageOptions {
  return {
    initial: {
      version: 1,
      sceneId: "home",
      buildingId: "home",
      roomId: null,
      timeBlock: "morning",
      actors: [],
      items: [],
      doorways: [],
      camera: { mode: "overview" },
      reducedMotion: false,
    },
    viewport: { width: 640, height: 480, devicePixelRatio: 2 },
    quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
    assets: (id) => id,
  };
}

export function deferred<T>() {
  let resolve: (value: T) => void = unexpected;
  let reject: (reason: unknown) => void = unexpected;
  const promise = new Promise<T>((accept, decline) => {
    resolve = accept;
    reject = decline;
  });
  return { promise, resolve, reject };
}
