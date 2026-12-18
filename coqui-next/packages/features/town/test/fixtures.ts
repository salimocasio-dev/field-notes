import { readFile } from 'node:fs/promises';
import { resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  loadFamilyHouseQuests,
  TownPackLoader,
  type LoadedFamilyHouseQuests,
  type LoadedTownPack,
} from '@coqui/content';
import {
  parseTownSave,
  type TownCommand,
  type TownEngine,
  type TownEvent,
  type TownSnapshot,
  ALLOW_ALL_ENTITLEMENTS,
  Mulberry32,
  SPANISH,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type BookFileStore,
  type CourseCatalog,
  type DictionaryMeaning,
  type ExternalUrlOpener,
  type Haptics,
  type KeyValueStore,
  type Rng,
  type TownSave,
  type WordDictionary,
} from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost, FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import {
  FAMILY_HOUSE_ROOMS,
  TownWorldEngine,
  type FamilyHouseOptions,
} from '@coqui/world';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { createElement, type ReactElement } from 'react';
import { onTestFinished } from 'vitest';
import { TOWN_WORDING } from '../src/wording.ts';
import {
  CHARACTER_CREATED_FLAG,
  LIFE_STAGE_ADULT,
  LIFE_STAGE_FLAG,
  LIFE_STAGE_KID,
  MOVED_OUT_FLAG,
  TOWN_SAVE_KEY,
} from '../src/save-store.ts';
import {
  DEFAULT_ADULT_APPEARANCE,
  DEFAULT_KID_APPEARANCE,
} from '../src/creator-catalog.ts';

const repository = pathToFileURL(resolve(import.meta.dirname, '../../../../..') + sep);

export function readRepoText(path: string): Promise<string> {
  return readFile(new URL(path, repository), 'utf8');
}

const SCRIPTED_PROP_IDS: FamilyHouseOptions['scriptedPropIds'] = {
  [FAMILY_HOUSE_ROOMS.front]: new Set([
    'porch_shutters',
    'porch_table_water',
    'porch_table_juice',
    'porch_side_table',
    'plant_big_planter',
    'plant_small_pot_1',
    'plant_small_pot_2',
    'plant_window_box',
    'porch_chair_empty_glass',
    'porch_chair_kid',
    'porch_chair_mama',
    'porch_chair_1',
    'porch_chair_2',
    'porch_umbrella',
  ]),
  [FAMILY_HOUSE_ROOMS.living]: new Set([
    'living_empty_glass',
    'living_table',
    'living_chair',
    'living_sofa',
  ]),
  [FAMILY_HOUSE_ROOMS.kitchen]: new Set(['kitchen_guineo']),
  [FAMILY_HOUSE_ROOMS.patio]: new Set([
    'patio_flowers',
    'patio_ball_big',
    'patio_ball_small',
  ]),
  [FAMILY_HOUSE_ROOMS.bathroom]: new Set(['bathroom_sink']),
  [FAMILY_HOUSE_ROOMS.bedroom]: new Set(['bedroom_bed']),
};

let cachedPack: LoadedTownPack | null = null;
const questLoads = new WeakMap<LoadedTownPack, Promise<LoadedFamilyHouseQuests>>();
const loadedQuests = new WeakMap<LoadedTownPack, LoadedFamilyHouseQuests>();

/** The Family House quest pack for a Town pack. It compiles Ink, so each pack loads it once. */
export function loadTestFamilyHouseQuests(pack: LoadedTownPack): Promise<LoadedFamilyHouseQuests> {
  let load = questLoads.get(pack);
  if (load === undefined) {
    load = loadFamilyHouseQuests(readRepoText, pack).then((quests) => {
      loadedQuests.set(pack, quests);
      return quests;
    });
    questLoads.set(pack, load);
  }
  return load;
}

export async function loadActiveSpanishTownPack(): Promise<LoadedTownPack> {
  if (cachedPack !== null) {
    await loadTestFamilyHouseQuests(cachedPack);
    return cachedPack;
  }
  const loaded = await new TownPackLoader(readRepoText).load('es');
  const active = prepareActiveTownPack(loaded);
  cachedPack = active;
  await loadTestFamilyHouseQuests(active);
  return cachedPack;
}

/** `speechAvailable: false` leaves the option out, as the app's `familyHouseOptionsOf` does. */
export function createFamilyHouseOptions(
  pack: LoadedTownPack,
  speechAvailable = true,
): FamilyHouseOptions | undefined {
  if (pack.houseTurns === null) return undefined;
  return {
    houseTurns: pack.houseTurns,
    availableRecordings: pack.recordedClipIds,
    scriptedPropIds: SCRIPTED_PROP_IDS,
    ...(speechAvailable ? { speechAvailable: true } : {}),
  };
}

export class FakeWordDictionary implements WordDictionary {
  readonly languageCode: string;
  readonly #entries = new Map<string, readonly DictionaryMeaning[]>();

  constructor(languageCode = 'es', entries: Readonly<Record<string, readonly DictionaryMeaning[]>> = {}) {
    this.languageCode = languageCode;
    for (const [word, meanings] of Object.entries(entries)) {
      this.#entries.set(word.toLowerCase(), meanings);
    }
  }

  lookup(word: string): Promise<readonly DictionaryMeaning[]> {
    return Promise.resolve(this.#entries.get(word.toLowerCase()) ?? []);
  }
}

export interface TownTestEnvOptions {
  readonly pack: LoadedTownPack;
  readonly initialSave?: TownSave;
  readonly withFamilyHouse?: boolean;
  readonly dictionary?: WordDictionary;
  readonly a1Done?: boolean;
  /** The world engine's rng: the Family House ball draw comes from it, so a test can pin it. */
  readonly worldRng?: Rng;
  /** Default true. False builds the house options the way the app does (no `speechAvailable`). */
  readonly houseSpeechAvailable?: boolean;
  readonly seedProgress?: (progress: PalabrasStore) => void;
}

export { FakeClock };

export function createTownTestEnv(options: TownTestEnvOptions) {
  const host = createFakeHost();
  const townSpaceStore = new FakeKeyValueStore();
  const progressStore = new PalabrasStore(host.keyValueStore, host.clock);
  if (options.a1Done === true) {
    progressStore.markA1Done();
  }
  options.seedProgress?.(progressStore);
  onTestFinished(() => {
    progressStore.dispose();
  });

  const familyHouse =
    options.withFamilyHouse === true
      ? createFamilyHouseOptions(options.pack, options.houseSpeechAvailable ?? true)
      : undefined;
  const townEngine = new TownWorldEngine({
    pack: options.pack,
    clock: host.clock,
    progress: progressStore,
    rng: options.worldRng ?? new Mulberry32(42),
    ...(options.initialSave !== undefined ? { initialSave: options.initialSave } : {}),
    ...(familyHouse !== undefined ? { familyHouse } : {}),
  });
  onTestFinished(() => {
    townEngine.dispose();
  });

  const navHistory: AppRoute[] = [];
  const appNavigator: AppNavigator = {
    go(route) {
      navHistory.push(route);
    },
    back() {
      navHistory.pop();
    },
  };

  const courseCatalog: CourseCatalog = {
    load: () => Promise.resolve(),
    places: [],
    meta: () => null,
    story: () => Promise.resolve({}),
    book: () => Promise.resolve(null),
    pairs: [],
    pairFor: () => null,
    levelItems: [],
    callFor: () => null,
    clip: () => null,
    fixedClip: () => '',
    goodbyeWords: [],
    linesWith: () => Promise.resolve([]),
  };

  const entitlements = ALLOW_ALL_ENTITLEMENTS;

  const haptics: Haptics = {
    tick: () => {},
    unlock: () => {},
  };

  const appInfo: AppInfo = {
    build: '1.0.0',
    isWeb: true,
    isIos: false,
    isAndroid: false,
    installed: false,
    callsAllowed: true,
  };

  const externalUrlOpener: ExternalUrlOpener = () => Promise.resolve(true);

  const bookFileStore: BookFileStore = {
    writeBook: () => Promise.resolve(),
    readBook: () => Promise.resolve(null),
    deleteBook: () => Promise.resolve(),
  };

  const spaces = new Map<string, KeyValueStore>([['town', townSpaceStore]]);

  const familyHouseQuests = loadedQuests.get(options.pack);
  const services: CoquiServices = {
    courseCatalog,
    language: SPANISH,
    appNavigator,
    entitlements,
    wordDictionary: options.dictionary ?? new FakeWordDictionary('es'),
    progressStore,
    townEngine,
    keyValueStore: host.keyValueStore,
    clock: host.clock,
    rng: new Mulberry32(42),
    haptics,
    appInfo,
    clipPlayer: host.clipPlayer,
    speechListener: host.speechListener,
    phoneVoice: host.phoneVoice,
    externalUrlOpener,
    bookFileStore,
    townStageFactory: host.townStageFactory,
    storageSpace: (name) => {
      const existing = spaces.get(name);
      if (existing !== undefined) return existing;
      const created = new FakeKeyValueStore();
      spaces.set(name, created);
      return created;
    },
    townPack: options.pack,
    ...(familyHouseQuests === undefined ? {} : { familyHouseQuests }),
  };

  return {
    host,
    services,
    townEngine,
    progressStore,
    townSpaceStore,
    navHistory,
  };
}

export function renderWithCoqui(services: CoquiServices, element: ReactElement) {
  return render(createElement(CoquiProvider, { services }, element));
}

export function makeKidTownSave(overrides: Partial<TownSave> = {}): TownSave {
  return {
    schemaVersion: 1,
    townDay: 1,
    timeBlock: 'morning',
    currentBuildingId: 'family_house',
    currentRoomId: 'family_house_front',
    money: 20,
    slumpLevel: 0,
    ownedHomeItems: [],
    activePlans: [],
    appearance: DEFAULT_KID_APPEARANCE,
    dialogueCooldowns: {},
    worldFlags: {
      [CHARACTER_CREATED_FLAG]: true,
      [LIFE_STAGE_FLAG]: LIFE_STAGE_KID,
      [MOVED_OUT_FLAG]: false,
    },
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-11-20',
    ...overrides,
  };
}

export function makeAdultTownSave(overrides: Partial<TownSave> = {}): TownSave {
  return {
    schemaVersion: 1,
    townDay: 1,
    timeBlock: 'morning',
    currentBuildingId: 'home',
    currentRoomId: 'home_living',
    money: 50,
    slumpLevel: 0,
    ownedHomeItems: [],
    activePlans: [],
    appearance: DEFAULT_ADULT_APPEARANCE,
    dialogueCooldowns: {},
    worldFlags: {
      [CHARACTER_CREATED_FLAG]: true,
      [LIFE_STAGE_FLAG]: LIFE_STAGE_ADULT,
      [MOVED_OUT_FLAG]: true,
    },
    normalDailyNeedTarget: 4,
    lastRealDayUtc: '2026-11-20',
    ...overrides,
  };
}

export async function writeSaveToStore(store: KeyValueStore, save: TownSave): Promise<void> {
  await store.write(TOWN_SAVE_KEY, JSON.stringify(save));
}

/** Opens the room-targets sheet from the HUD button and returns its dialog. */
export function openRoomTargets(): HTMLElement {
  fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsLabel }));
  return screen.getByRole('dialog', { name: TOWN_WORDING.roomTargetsLabel });
}

/** Opens the room-targets sheet, then activates the row with this accessible name. */
export function tapRoomTarget(name: RegExp | string): void {
  const dialog = openRoomTargets();
  fireEvent.click(within(dialog).getByRole('button', { name }));
}

/**
 * Mirrors `AppTownEngine` in `@coqui/app`: implements `TownEngine` + `writeExternalSave` by
 * wrapping a private `TownWorldEngine` (NOT `instanceof TownWorldEngine`).
 */
export class WrappedAppTownEngine implements TownEngine {
  readonly #inner: TownWorldEngine;
  #featureFlags: Record<string, unknown> = {};
  readonly loadSaveCalls: TownSave[] = [];
  readonly externalWrites: string[] = [];

  constructor(inner: TownWorldEngine, initialSave?: TownSave) {
    this.#inner = inner;
    if (initialSave !== undefined) {
      this.#featureFlags = { ...initialSave.worldFlags };
    }
  }

  get state(): TownSnapshot {
    return this.#inner.state;
  }

  get changes() {
    return this.#inner.changes;
  }

  exportSave(): TownSave {
    const base = this.#inner.exportSave();
    return {
      ...base,
      worldFlags: {
        ...base.worldFlags,
        ...this.#featureFlags,
      },
    };
  }

  loadSave(save: TownSave): void {
    this.loadSaveCalls.push(save);
    this.#featureFlags = { ...save.worldFlags };
    this.#inner.loadSave(save);
  }

  writeExternalSave(value: string): Promise<void> {
    this.externalWrites.push(value);
    const parsed = parseTownSave(JSON.parse(value));
    const current = this.#inner.exportSave();
    this.#featureFlags = { ...this.#featureFlags, ...parsed.worldFlags };
    const isStructuralChange =
      parsed.currentBuildingId !== current.currentBuildingId ||
      parsed.currentRoomId !== current.currentRoomId ||
      parsed.worldFlags['lifeStage'] !== current.worldFlags['lifeStage'] ||
      parsed.worldFlags['movedOut'] !== current.worldFlags['movedOut'] ||
      JSON.stringify(parsed.appearance) !== JSON.stringify(current.appearance);
    if (isStructuralChange) {
      this.#inner.loadSave(parsed);
    }
    return Promise.resolve();
  }

  dispatch(command: TownCommand): TownEvent {
    return this.#inner.dispatch(command);
  }
}
