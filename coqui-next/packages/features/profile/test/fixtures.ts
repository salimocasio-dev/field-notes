import {
  ALLOW_ALL_ENTITLEMENTS,
  makeCharacterAppearance,
  makeSkillRecord,
  makeTownSnapshot,
  SPANISH,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type BookFileStore,
  type CallBrief,
  type CheckCatalog,
  type CheckTest,
  type ClipInfo,
  type CourseCatalog,
  type Entitlements,
  type ExternalUrlOpener,
  type Haptics,
  type JsonValue,
  type Language,
  type LanguageCatalog,
  type LanguageProgressStore,
  type LevelItem,
  type LocalDayKey,
  type Place,
  type ProgressStore,
  type ProgressStoreCollection,
  type ReviewPair,
  type Rng,
  type Skill,
  type SkillRecord,
  type StoryMeta,
  type StoryRecord,
  type Subscribable,
  type TownBuilding,
  type TownEngine,
  type TownEvent,
  type TownPack,
  type TownSave,
  type TownSnapshot,
  type WordDictionary,
  type WordRecord,
} from "@coqui/contracts";
import { createFakeHost } from "@coqui/testing";
import type { CoquiServices } from "@coqui/wiring";

export class Emitter<T> implements Subscribable<T> {
  private readonly listeners = new Set<(value: T) => void>();

  subscribe(listener: (value: T) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  emit(value: T): void {
    for (const listener of [...this.listeners]) {
      listener(value);
    }
  }
}

export class FakeProgressStore implements ProgressStore, LanguageProgressStore {
  readonly changes = new Emitter<void>();
  private readonly wordMap = new Map<string, WordRecord>();
  private readonly storyMap = new Map<string, StoryRecord>();
  private readonly settings: Record<string, unknown> = {};
  private readonly minutesMap = new Map<LocalDayKey, number>();
  private readonly addedList: string[] = [];
  private rawChecks: Record<string, unknown> | undefined;
  private rawLevelResult: Record<string, unknown> | null = null;
  private rawMinutosDia: Record<string, number> | undefined;
  private rawCuentos: Record<string, unknown> | undefined;

  totalMinutes = 0;
  currentStreak = 0;
  language: Language;
  stageMax = 4;
  streakFreezes: number | null = null;

  constructor(language: Language = SPANISH) {
    this.language = language;
  }

  get raw(): Readonly<Record<string, unknown>> {
    const out: Record<string, unknown> = {
      ajustes: { ...this.settings },
    };
    if (this.rawChecks !== undefined) out["checks"] = this.rawChecks;
    if (this.rawLevelResult !== null) out["nivel"] = this.rawLevelResult;
    if (this.rawMinutosDia !== undefined) out["minutosDia"] = this.rawMinutosDia;
    if (this.rawCuentos !== undefined) out["cuentos"] = this.rawCuentos;
    return out;
  }

  get words(): Iterable<WordRecord> {
    return this.wordMap.values();
  }

  get minutes(): number {
    return this.totalMinutes;
  }

  get streak(): number {
    return this.currentStreak;
  }

  get added(): readonly string[] {
    return this.addedList;
  }

  get levelResult(): Readonly<Record<string, unknown>> | null {
    return this.rawLevelResult;
  }

  setWord(word: WordRecord): void {
    this.wordMap.set(word.w, word);
  }

  setPlayed(id: string, played = true): void {
    if (played) {
      this.storyMap.set(id, { n: 1, primera: 1, ultima: 1, perdido: null, presunto: null });
    } else {
      this.storyMap.delete(id);
    }
  }

  setMinutesOn(dayKey: LocalDayKey, value: number): void {
    this.minutesMap.set(dayKey, value);
  }

  setRawMinutosDia(map: Record<string, number>): void {
    this.rawMinutosDia = map;
  }

  setRawCuentos(map: Record<string, unknown>): void {
    this.rawCuentos = map;
  }

  setRawChecks(checks: Record<string, unknown> | undefined): void {
    this.rawChecks = checks;
    this.changes.emit(undefined);
  }

  setLevelResult(result: Record<string, unknown> | null): void {
    this.rawLevelResult = result;
    this.changes.emit(undefined);
  }

  minutesOn(day: LocalDayKey): number {
    return this.minutesMap.get(day) ?? 0;
  }

  word(w: string): WordRecord | null {
    return this.wordMap.get(w) ?? null;
  }

  story(id: string): StoryRecord | null {
    return this.storyMap.get(id) ?? null;
  }

  played(id: string): boolean {
    return this.storyMap.has(id);
  }

  due(): readonly string[] {
    return [];
  }

  heard(w: string): WordRecord {
    const existing = this.wordMap.get(w);
    if (existing !== undefined) return existing;
    const created: WordRecord = {
      w,
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 1 }),
      mouth: makeSkillRecord(),
      read: null,
    };
    this.wordMap.set(w, created);
    return created;
  }

  answer(w: string, skill: Skill): SkillRecord {
    const record = this.heard(w);
    return skill === "ear" ? record.ear : skill === "mouth" ? record.mouth : makeSkillRecord();
  }

  storyFinished(): void {}
  presume(): void {}
  listened(): void {}
  hasRead(): boolean {
    return false;
  }
  markRead(): void {}

  addMinutes(minutes: number): void {
    this.totalMinutes += minutes;
    this.changes.emit(undefined);
  }

  openForSpeaking(): boolean {
    return true;
  }

  setting(key: string): unknown {
    return this.settings[key];
  }

  setSetting(key: string, value: Exclude<JsonValue, null>): void {
    this.settings[key] = value;
    this.changes.emit(undefined);
  }

  add(wordOrGoal: string): void {
    this.addedList.push(wordOrGoal);
  }

  export(): string {
    return JSON.stringify(this.raw);
  }

  import(): void {
    this.changes.emit(undefined);
  }

  reset(): void {
    this.wordMap.clear();
    this.storyMap.clear();
    for (const key of Object.keys(this.settings)) {
      Reflect.deleteProperty(this.settings, key);
    }
    this.minutesMap.clear();
    this.rawChecks = undefined;
    this.rawLevelResult = null;
    this.totalMinutes = 0;
    this.currentStreak = 0;
    this.changes.emit(undefined);
  }
}

export class FakeCourseCatalog implements CourseCatalog, LanguageCatalog {
  readonly language: Language;
  readonly places: readonly Place[];
  readonly pairs: readonly ReviewPair[] = [];
  readonly levelItems: readonly LevelItem[];
  readonly goodbyeWords: readonly string[] = [];

  constructor(
    language: Language = SPANISH,
    places: readonly Place[] = [],
    levelItems: readonly LevelItem[] = [],
  ) {
    this.language = language;
    this.places = places;
    this.levelItems = levelItems;
  }

  load(): Promise<void> {
    return Promise.resolve();
  }
  meta(): StoryMeta | null {
    return null;
  }
  story(): Promise<Readonly<Record<string, unknown>>> {
    return Promise.resolve({});
  }
  book(): Promise<null> {
    return Promise.resolve(null);
  }
  pairFor(): ReviewPair | null {
    return null;
  }
  callFor(): CallBrief | null {
    return null;
  }
  clip(): ClipInfo | null {
    return null;
  }
  fixedClip(): string {
    return "";
  }
  linesWith(): Promise<readonly never[]> {
    return Promise.resolve([]);
  }
}

export class FakeCheckCourseCatalog extends FakeCourseCatalog implements CheckCatalog {
  readonly levelCheck: CheckTest | null;
  readonly checkSoundTestClipId: string | null = null;

  constructor(
    language: Language = SPANISH,
    places: readonly Place[] = [],
    levelCheck: CheckTest | null = null,
    levelItems: readonly LevelItem[] = [],
  ) {
    super(language, places, levelItems);
    this.levelCheck = levelCheck;
  }

  stageExam(): CheckTest | null {
    return null;
  }
}

export function makeReadyCheckCatalog(
  language: Language = SPANISH,
  places: readonly Place[] = [],
): FakeCheckCourseCatalog {
  const levelCheck: CheckTest = {
    id: `level-check-${language.code}`,
    languageCode: language.code,
    kind: "levelCheck",
    papers: [],
  };
  return new FakeCheckCourseCatalog(language, places, levelCheck);
}

export function makeUnreadyCheckCatalog(
  language: Language = SPANISH,
  places: readonly Place[] = [],
): FakeCheckCourseCatalog {
  return new FakeCheckCourseCatalog(language, places, null);
}

export class FakeNavigator implements AppNavigator {
  readonly history: AppRoute[] = [];
  backCount = 0;

  go(route: AppRoute): void {
    this.history.push(route);
  }

  back(): void {
    this.backCount += 1;
  }
}

export class FakeHaptics implements Haptics {
  ticks = 0;
  unlocks = 0;

  tick(): void {
    this.ticks += 1;
  }
  unlock(): void {
    this.unlocks += 1;
  }
}

export class FakeTownEngine implements TownEngine {
  readonly changes = new Emitter<TownSnapshot>();
  state: TownSnapshot;

  constructor(snapshot?: Partial<TownSnapshot>) {
    this.state = makeTownSnapshot({
      currentBuildingId: "family_house",
      timeBlock: "morning",
      townDay: 1,
      money: 0,
      appearance: makeCharacterAppearance({
        bodyId: "body_1",
        skinToneId: "skin_1",
        hairId: "hair_1",
        hairColorId: "black",
        accentColorId: "blue",
        sex: "female",
      }),
      ...snapshot,
    });
  }

  setState(next: TownSnapshot): void {
    this.state = next;
    this.changes.emit(next);
  }

  dispatch(): TownEvent {
    return { type: "townNoOpEvent", reason: null };
  }

  exportSave(): TownSave {
    return {
      schemaVersion: 1,
      townDay: this.state.townDay,
      timeBlock: this.state.timeBlock,
      currentBuildingId: this.state.currentBuildingId,
      currentRoomId: this.state.currentRoomId,
      money: this.state.money,
      slumpLevel: 0,
      ownedHomeItems: [],
      activePlans: [],
      appearance: this.state.appearance,
      dialogueCooldowns: {},
      worldFlags: {},
      normalDailyNeedTarget: 3,
      lastRealDayUtc: "2026-12-16",
    };
  }

  loadSave(): void {}
}

export function makeBuilding(
  id: string,
  lockedUntilLevel: TownBuilding["lockedUntilLevel"] = "a1",
): TownBuilding {
  return {
    id,
    nodeId: `node_${id}`,
    lockedUntilLevel,
    unlockWords: [],
    entryRoomId: `${id}_main`,
    primaryArea: null,
  };
}

export function makeTestTownPack(options: {
  readonly language?: Language;
  readonly buildings?: readonly TownBuilding[];
  readonly signs?: Readonly<Record<string, string>>;
} = {}): TownPack {
  const language = options.language ?? SPANISH;
  const buildings = options.buildings ?? [
    makeBuilding("family_house", "a1"),
    makeBuilding("bakery", "a1"),
    makeBuilding("home", "a2"),
  ];
  return {
    language,
    layout: {
      nodes: buildings.map((b, i) => ({ id: b.nodeId, x: i * 10, y: 0 })),
      streets: [],
      buildings,
    },
    items: {},
    rooms: {},
    npcs: {},
    dialogueRules: [],
    countWords: {},
    digitWords: {},
    signs: options.signs ?? {
      sign_family_house: "La casa de familia",
      sign_bakery: "La panadería",
      sign_home: "Tu casa",
    },
  };
}

export class FakeProgressStoreCollection implements ProgressStoreCollection {
  readonly changes = new Emitter<void>();
  private readonly stores = new Map<string, FakeProgressStore>();
  private activeCode: string;
  private readonly sharedMinutes = new Map<LocalDayKey, number>();

  constructor(initialLanguageCode = "es") {
    this.activeCode = initialLanguageCode;
  }

  setStore(code: string, store: FakeProgressStore): void {
    this.stores.set(code, store);
  }

  forLanguage(language: Language): ProgressStore {
    const existing = this.stores.get(language.code);
    if (existing !== undefined) return existing;
    const created = new FakeProgressStore(language);
    this.stores.set(language.code, created);
    return created;
  }

  get languagesWithProgress(): readonly string[] {
    return [...this.stores.entries()]
      .filter(([, store]) => [...store.words].length > 0)
      .map(([code]) => code);
  }

  hasProgress(languageCode: string): boolean {
    const store = this.stores.get(languageCode);
    if (store === undefined) return false;
    return [...store.words].length > 0 || store.raw["checks"] !== undefined;
  }

  get currentLanguageCode(): string {
    return this.activeCode;
  }

  set currentLanguageCode(code: string) {
    this.activeCode = code;
    this.changes.emit(undefined);
  }

  get streak(): number {
    let best = 0;
    for (const store of this.stores.values()) {
      if (store.streak > best) best = store.streak;
    }
    return best;
  }

  get minutes(): number {
    let sum = 0;
    for (const store of this.stores.values()) {
      sum += store.minutes;
    }
    return sum;
  }

  setSharedMinutesOn(dayKey: LocalDayKey, value: number): void {
    this.sharedMinutes.set(dayKey, value);
  }

  minutesOn(day: LocalDayKey): number {
    return this.sharedMinutes.get(day) ?? 0;
  }
}

export function createTestServices(overrides: {
  readonly language?: Language;
  readonly courseCatalog?: CourseCatalog;
  readonly levelCheckReady?: boolean;
  readonly progressStore?: FakeProgressStore;
  readonly navigator?: FakeNavigator;
  readonly entitlements?: Entitlements;
  readonly haptics?: FakeHaptics;
  readonly townEngine?: FakeTownEngine;
  readonly appInfo?: Partial<AppInfo>;
  readonly nowMs?: number;
  readonly speechAvailable?: boolean;
} = {}): {
  readonly services: CoquiServices;
  readonly host: ReturnType<typeof createFakeHost>;
  readonly progressStore: FakeProgressStore;
  readonly navigator: FakeNavigator;
  readonly haptics: FakeHaptics;
  readonly townEngine: FakeTownEngine;
} {
  const host = createFakeHost();
  host.clock.set(overrides.nowMs ?? Date.UTC(2026, 11, 16, 15, 0, 0));
  host.speechListener.isAvailable = overrides.speechAvailable ?? true;

  const language = overrides.language ?? SPANISH;
  const progressStore = overrides.progressStore ?? new FakeProgressStore(language);
  const courseCatalog =
    overrides.courseCatalog ??
    (overrides.levelCheckReady === true
      ? makeReadyCheckCatalog(language)
      : new FakeCourseCatalog(language));
  const navigator = overrides.navigator ?? new FakeNavigator();
  const haptics = overrides.haptics ?? new FakeHaptics();
  const townEngine = overrides.townEngine ?? new FakeTownEngine();

  const appInfo: AppInfo = {
    build: "412",
    isWeb: true,
    isIos: false,
    isAndroid: false,
    installed: false,
    callsAllowed: true,
    ...overrides.appInfo,
  };

  const rng: Rng = { next: () => 0.5 };
  const wordDictionary: WordDictionary = {
    languageCode: language.code,
    lookup: () => Promise.resolve([]),
  };
  const externalUrlOpener: ExternalUrlOpener = () => Promise.resolve(true);
  const bookFileStore: BookFileStore = {
    readBook: () => Promise.resolve(null),
    writeBook: () => Promise.resolve(),
    deleteBook: () => Promise.resolve(),
  };

  const services: CoquiServices = {
    courseCatalog,
    language,
    appNavigator: navigator,
    entitlements: overrides.entitlements ?? ALLOW_ALL_ENTITLEMENTS,
    wordDictionary,
    progressStore,
    townEngine,
    keyValueStore: host.keyValueStore,
    clock: host.clock,
    rng,
    haptics,
    appInfo,
    clipPlayer: host.clipPlayer,
    speechListener: host.speechListener,
    phoneVoice: host.phoneVoice,
    externalUrlOpener,
    bookFileStore,
    townStageFactory: host.townStageFactory,
  };

  return { services, host, progressStore, navigator, haptics, townEngine };
}
