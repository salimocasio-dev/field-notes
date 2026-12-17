import {
  makeCallBrief,
  makeSkillRecord,
  SPANISH,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type Book,
  type BookFileStore,
  type CallBrief,
  type CallsCatalog,
  type ClipInfo,
  type CourseCatalog,
  type Entitlements,
  type ExternalUrlOpener,
  type Feature,
  type Haptics,
  type HeardLine,
  type JsonValue,
  type Language,
  type LanguageCatalog,
  type LevelItem,
  type Place,
  type Plan,
  type ProgressStore,
  type ReviewPair,
  type Rng,
  type Skill,
  type SkillRecord,
  type StoryMeta,
  type StoryRecord,
  type Subscribable,
  type WordDictionary,
  type WordRecord,
} from '@coqui/contracts';
import { createFakeHost } from '@coqui/testing';
import type { CoquiServices } from '@coqui/wiring';
import type {
  CallEvent,
  CallSession,
  Conv,
  ConvLibrary,
  ConvOptions,
  SpeakingOptions,
} from '../src/index.ts';

export class FakeCallSession implements CallSession {
  availableValue: boolean;
  startError: Error | null = null;
  startDeferred: Promise<void> | null = null;
  startCalls: Array<{
    readonly brief: CallBrief;
    readonly variables: Readonly<Record<string, string>>;
  }> = [];
  sentMessages: string[] = [];
  volumeChanges: number[] = [];
  endCount = 0;
  currentInputVolume = 0;
  currentOutputVolume = 0;

  readonly #listeners = new Set<(event: CallEvent) => void>();
  readonly events: Subscribable<CallEvent> = {
    subscribe: (listener) => {
      this.#listeners.add(listener);
      return () => {
        this.#listeners.delete(listener);
      };
    },
  };

  constructor(available = true) {
    this.availableValue = available;
  }

  get available(): boolean {
    return this.availableValue;
  }

  async start(brief: CallBrief, variables: Readonly<Record<string, string>>): Promise<void> {
    this.startCalls.push({ brief, variables });
    if (this.startDeferred !== null) {
      await this.startDeferred;
    }
    if (this.startError !== null) {
      throw this.startError;
    }
  }

  emit(event: CallEvent): void {
    for (const listener of [...this.#listeners]) {
      listener(event);
    }
  }

  send(text: string): void {
    this.sentMessages.push(text);
  }

  setVolume(volume: number): void {
    this.volumeChanges.push(volume);
  }

  inputVolume(): number {
    return this.currentInputVolume;
  }

  outputVolume(): number {
    return this.currentOutputVolume;
  }

  end(): Promise<void> {
    this.endCount += 1;
    return Promise.resolve();
  }
}

export class FakeConv implements Conv {
  readonly sent: string[] = [];
  readonly volumes: number[] = [];
  ended = 0;
  inVolume = 0;
  outVolume = 0;

  sendUserMessage(text: string): void {
    this.sent.push(text);
  }
  endSession(): void {
    this.ended += 1;
  }
  getInputVolume(): number {
    return this.inVolume;
  }
  getOutputVolume(): number {
    return this.outVolume;
  }
  setVolume(volume: number): void {
    this.volumes.push(volume);
  }
}

export class FakeConvLibrary implements ConvLibrary {
  loaded: boolean | null = null;
  loadResult = true;
  loadCalls = 0;
  libsampleratePath = 'assets/elevenlabs/libsamplerate.worklet.js';
  startError: Error | null = null;
  startDeferred: Promise<Conv> | null = null;
  lastOptions: ConvOptions | null = null;
  readonly startedOptions: ConvOptions[] = [];
  readonly conv = new FakeConv();

  load(): Promise<boolean> {
    this.loadCalls += 1;
    this.loaded = this.loadResult;
    return Promise.resolve(this.loadResult);
  }

  async startSession(options: ConvOptions): Promise<Conv> {
    this.lastOptions = options;
    this.startedOptions.push(options);
    if (this.startDeferred !== null) {
      return this.startDeferred;
    }
    if (this.startError !== null) {
      throw this.startError;
    }
    return this.conv;
  }
}

export class FakeProgressStore implements ProgressStore {
  readonly #listeners = new Set<() => void>();
  readonly changes: Subscribable<void> = {
    subscribe: (listener) => {
      this.#listeners.add(listener);
      return () => {
        this.#listeners.delete(listener);
      };
    },
  };

  readonly #words = new Map<string, WordRecord>();
  readonly #openSpeaking = new Set<string>();
  readonly #dueEar = new Set<string>();
  readonly #dueMouth = new Set<string>();
  readonly #settings = new Map<string, unknown>();
  readonly #doneCalls = new Set<string>();
  readonly answers: Array<{
    readonly word: string;
    readonly skill: Skill;
    readonly ok: boolean;
    readonly ms?: number | null;
  }> = [];
  readonly learningMinutesAdded: number[] = [];
  levelResult: Readonly<Record<string, unknown>> | null = null;
  skillCheckResults: ReadonlyMap<string, { readonly level: string }> | undefined = undefined;
  minutes = 0;
  streak = 0;
  added: readonly string[] = [];

  get raw(): Readonly<Record<string, unknown>> {
    return {
      words: this.#words.size,
      answers: this.answers.length,
      doneCalls: [...this.#doneCalls],
    };
  }

  get words(): Iterable<WordRecord> {
    return this.#words.values();
  }

  seedWord(
    w: string,
    options: {
      readonly openForSpeaking?: boolean;
      readonly earEtapa?: number;
      readonly dueEar?: boolean;
      readonly dueMouth?: boolean;
    } = {},
  ): void {
    const record: WordRecord = {
      w,
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: options.earEtapa ?? 1 }),
      mouth: makeSkillRecord({ etapa: options.openForSpeaking ? 1 : 0 }),
      read: null,
    };
    this.#words.set(w, record);
    if (options.openForSpeaking) this.#openSpeaking.add(w);
    if (options.dueEar) this.#dueEar.add(w);
    if (options.dueMouth) this.#dueMouth.add(w);
    this.notify();
  }

  seedUnlockedWords(count = 20, prefix = 'palabra'): void {
    for (let i = 1; i <= count; i += 1) {
      this.seedWord(`${prefix}${String(i)}`, {
        openForSpeaking: true,
        earEtapa: 1,
      });
    }
  }

  word(w: string): WordRecord | null {
    return this.#words.get(w) ?? null;
  }

  story(): StoryRecord | null {
    return null;
  }

  played(): boolean {
    return false;
  }

  due(skill: Skill): readonly string[] {
    if (skill === 'ear') return [...this.#dueEar];
    if (skill === 'mouth') return [...this.#dueMouth];
    return [];
  }

  heard(w: string): WordRecord {
    const existing = this.#words.get(w);
    if (existing !== undefined) return existing;
    this.seedWord(w, { earEtapa: 1 });
    return this.#words.get(w) ?? {
      w,
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 1 }),
      mouth: makeSkillRecord(),
      read: null,
    };
  }

  answer(
    w: string,
    skill: Skill,
    details: { readonly ok: boolean; readonly ms?: number | null; readonly intro?: boolean },
  ): SkillRecord {
    this.answers.push({ word: w, skill, ok: details.ok, ms: details.ms ?? null });
    return makeSkillRecord({ etapa: details.ok ? 1 : 0 });
  }

  storyFinished(): void {}
  presume(): void {}
  listened(): void {}
  hasRead(): boolean {
    return false;
  }
  markRead(): void {}
  addMinutes(minutes: number): void {
    this.minutes += minutes;
  }
  addLearningMinutes(minutes: number): void {
    this.learningMinutesAdded.push(minutes);
  }
  recordStreakDay(): void {}
  callDone(callId: string): boolean {
    return this.#doneCalls.has(callId);
  }
  markCallDone(callId: string): void {
    this.#doneCalls.add(callId);
    this.notify();
  }
  openForSpeaking(w: string): boolean {
    return this.#openSpeaking.has(w);
  }
  setting(key: string): unknown {
    return this.#settings.get(key);
  }
  setSetting(key: string, value: Exclude<JsonValue, null>): void {
    this.#settings.set(key, value);
    this.notify();
  }
  add(): void {}
  export(): string {
    return '{}';
  }
  import(): void {}
  reset(): void {
    this.#words.clear();
    this.#openSpeaking.clear();
    this.#dueEar.clear();
    this.#dueMouth.clear();
    this.#settings.clear();
    this.#doneCalls.clear();
    this.notify();
  }

  notify(): void {
    for (const listener of [...this.#listeners]) {
      listener();
    }
  }
}

export class FakeCourseCatalog implements CourseCatalog, LanguageCatalog, CallsCatalog {
  language: Language;
  places: readonly Place[];
  readonly callsByPlace = new Map<string, readonly CallBrief[]>();
  readonly storiesById = new Map<string, Readonly<Record<string, unknown>>>();
  readonly failingStories = new Set<string>();
  readonly pairsByWord = new Map<string, ReviewPair>();
  goodbyeWords: readonly string[] = ['adiós', 'chao', 'hasta luego'];
  repaso: unknown = null;

  constructor(options: {
    readonly language?: Language;
    readonly places?: readonly Place[];
    readonly calls?: Readonly<Record<string, readonly CallBrief[]>>;
    readonly stories?: Readonly<Record<string, Readonly<Record<string, unknown>>>>;
    readonly pairs?: readonly ReviewPair[];
    readonly repaso?: unknown;
  } = {}) {
    this.language = options.language ?? SPANISH;
    this.places = options.places ?? [
      {
        id: 'casa',
        n: 1,
        name: 'La casa',
        en: 'The house',
        fork: null,
        stories: ['s1'],
        pictureStories: [],
        routines: [],
        scenes: [],
      },
    ];
    if (options.calls !== undefined) {
      for (const [placeId, list] of Object.entries(options.calls)) {
        this.callsByPlace.set(placeId, list);
      }
    } else {
      this.callsByPlace.set('casa', [
        makeCallBrief({
          id: 'casa_main',
          placeId: 'casa',
          minutes: 5,
          job: 'Talk with a friend at home.',
          opening: '¡Hola! ¿Cómo estás?',
          photo: 'agua',
          isMain: true,
        }),
      ]);
    }
    if (options.stories !== undefined) {
      for (const [id, data] of Object.entries(options.stories)) {
        this.storiesById.set(id, data);
      }
    } else {
      this.storiesById.set('s1', {
        id: 's1',
        place: 'La casa',
        focus_words: ['hola', 'agua', 'casa', 'café'],
      });
    }
    if (options.pairs !== undefined) {
      for (const pair of options.pairs) {
        this.pairsByWord.set(pair.word, pair);
      }
    } else {
      this.pairsByWord.set('agua', {
        word: 'agua',
        say: 'el agua',
        scene: 'casa',
        yes: { scene: null, set: {}, cam: [0, 0, 1] },
        no: { scene: null, set: {}, cam: [0, 0, 1] },
      });
    }
    this.repaso = options.repaso ?? {
      v: 1,
      frases: [],
      palabras: [
        { w: 'agua', dilo: [{ formas: ['agua', 'aguas'] }] },
        { w: 'café', dilo: [{ formas: ['café', 'cafe'] }] },
      ],
    };
  }

  get pairs(): readonly ReviewPair[] {
    return [...this.pairsByWord.values()];
  }
  get levelItems(): readonly LevelItem[] {
    return [];
  }

  load(): Promise<void> {
    return Promise.resolve();
  }
  meta(): StoryMeta | null {
    return null;
  }
  story(id: string): Promise<Readonly<Record<string, unknown>>> {
    if (this.failingStories.has(id)) {
      return Promise.reject(new Error(`Failed story ${id}`));
    }
    return Promise.resolve(this.storiesById.get(id) ?? {});
  }
  book(): Promise<Book | null> {
    return Promise.resolve(null);
  }
  pairFor(word: string): ReviewPair | null {
    return this.pairsByWord.get(word) ?? null;
  }
  callsFor(placeId: string): readonly CallBrief[] {
    return this.callsByPlace.get(placeId) ?? [];
  }
  callFor(placeId: string): CallBrief | null {
    const list = this.callsFor(placeId);
    return list.find((item) => item.isMain) ?? list[0] ?? null;
  }
  clip(): ClipInfo | null {
    return null;
  }
  fixedClip(role: string): string {
    return role;
  }
  linesWith(): Promise<readonly HeardLine[]> {
    return Promise.resolve([]);
  }
}

export class FakeEntitlements implements Entitlements {
  plan: Plan = 'courseAndCalls';
  readonly #features = new Set<Feature>(['calls', 'everyPlace', 'library']);
  readonly #listeners = new Set<() => void>();
  readonly changes: Subscribable<void> = {
    subscribe: (listener) => {
      this.#listeners.add(listener);
      return () => {
        this.#listeners.delete(listener);
      };
    },
  };
  minutesAllowance: number | null = 15;

  setFeatures(features: readonly Feature[]): void {
    this.#features.clear();
    for (const feature of features) this.#features.add(feature);
    for (const listener of [...this.#listeners]) listener();
  }

  has(feature: Feature): boolean {
    return this.#features.has(feature);
  }
  priceOf(): string | null {
    return null;
  }
  callMinutes(): number | null {
    return this.minutesAllowance;
  }
  buy(): Promise<void> {
    return Promise.resolve();
  }
  restore(): Promise<void> {
    return Promise.resolve();
  }
}

export class FakeNavigator implements AppNavigator {
  readonly routes: AppRoute[] = [];
  backs = 0;

  go(route: AppRoute): void {
    this.routes.push(route);
  }
  back(): void {
    this.backs += 1;
  }
}

export function createTestContext(options: {
  readonly callsAllowed?: boolean;
  readonly isWeb?: boolean;
  readonly isIos?: boolean;
  readonly isAndroid?: boolean;
  readonly callSession?: FakeCallSession;
  readonly courseCatalog?: FakeCourseCatalog;
  readonly progressStore?: FakeProgressStore;
  readonly entitlements?: FakeEntitlements;
  readonly speakingOptions?: SpeakingOptions;
} = {}) {
  const host = createFakeHost();
  const callsAllowed = options.callsAllowed ?? true;
  const isWeb = options.isWeb ?? true;
  const isIos = options.isIos ?? false;
  const isAndroid = options.isAndroid ?? false;
  const courseCatalog = options.courseCatalog ?? new FakeCourseCatalog();
  const progressStore = options.progressStore ?? new FakeProgressStore();
  const entitlements = options.entitlements ?? new FakeEntitlements();
  const navigator = new FakeNavigator();
  const callSession = options.callSession ?? new FakeCallSession(callsAllowed);

  const appInfo: AppInfo = {
    build: 'test-1',
    isWeb,
    isIos,
    isAndroid,
    installed: false,
    callsAllowed,
  };

  const haptics: Haptics = {
    tick: () => undefined,
    unlock: () => undefined,
  };

  const rng: Rng = { next: () => 0.5 };
  const wordDictionary: WordDictionary = {
    languageCode: courseCatalog.language.code,
    lookup: () => Promise.resolve([]),
  };
  const externalUrlOpener: ExternalUrlOpener = () => Promise.resolve(true);
  const bookFileStore: BookFileStore = {
    writeBook: () => Promise.resolve(),
    readBook: () => Promise.resolve(null),
    deleteBook: () => Promise.resolve(),
  };

  const services: CoquiServices = {
    courseCatalog,
    language: courseCatalog.language,
    appNavigator: navigator,
    entitlements,
    wordDictionary,
    progressStore,
    townEngine: {} as CoquiServices['townEngine'],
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

  const speakingOptions: SpeakingOptions = {
    callSession,
    ...options.speakingOptions,
  };

  return {
    host,
    services,
    speakingOptions,
    callSession,
    courseCatalog,
    progressStore,
    entitlements,
    navigator,
    appInfo,
  };
}
