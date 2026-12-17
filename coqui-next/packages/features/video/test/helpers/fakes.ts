import {
  SPANISH,
  addedWordKey,
  makeSkillRecord,
  type AddedWord,
  type AddedWordEdit,
  type AddedWordsProgressStore,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type CourseCatalog,
  type FlushableProgressStore,
  type ProgressStore,
  type Skill,
  type SkillRecord,
  type StreakDayProgressStore,
  type Subscribable,
  type TownEngine,
  type TownSnapshot,
  type WordDictionary,
  type WordRecord,
} from '@coqui/contracts';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import type { CoquiServices } from '@coqui/wiring';
import { createElement } from 'react';
import { vi } from 'vitest';
import {
  DEFAULT_VIDEO_PLAYBACK,
  type IsolatedYouTubeWebViewBridge,
  type NativeErrorEvent,
  type NativeMetadataEvent,
  type NativePlayerBounds,
  type NativePluginListenerHandle,
  type NativeStateChangeEvent,
  type NativeWebResourceErrorEvent,
  type NativeYouTubeMountOptions,
  type VideoPlayback,
  type VideoPlayerPort,
  type VideoPlayerViewProps,
} from '../../src/index.ts';

export class TestProgressStore
  implements
    ProgressStore,
    AddedWordsProgressStore,
    StreakDayProgressStore,
    FlushableProgressStore
{
  private readonly wordMap = new Map<string, WordRecord>();
  private readonly addedList: AddedWord[] = [];
  private readonly settingsMap = new Map<string, unknown>();
  private readonly listeners = new Set<() => void>();
  private totalMinutes = 0;
  private streakDays = 0;
  private flushCountValue = 0;
  private streakMarkedCount = 0;
  private levelResultValue: Readonly<Record<string, unknown>> | null = null;
  private dueEarWords: string[] = [];

  readonly changes: Subscribable<void> = {
    subscribe: (listener) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  get raw(): Readonly<Record<string, unknown>> {
    return {};
  }

  get words(): Iterable<WordRecord> {
    return this.wordMap.values();
  }

  get minutes(): number {
    return this.totalMinutes;
  }

  get streak(): number {
    return this.streakDays;
  }

  get added(): readonly string[] {
    return this.addedList.map((entry) => entry.word);
  }

  get addedWords(): readonly AddedWord[] {
    return [...this.addedList];
  }

  get levelResult(): Readonly<Record<string, unknown>> | null {
    return this.levelResultValue;
  }

  get flushCount(): number {
    return this.flushCountValue;
  }

  get streakMarked(): number {
    return this.streakMarkedCount;
  }

  setLevelResult(value: Readonly<Record<string, unknown>> | null): void {
    this.levelResultValue = value;
  }

  setDueEar(words: readonly string[]): void {
    this.dueEarWords = [...words];
  }

  seedWord(record: WordRecord): void {
    this.wordMap.set(record.w, record);
  }

  word(w: string): WordRecord | null {
    return this.wordMap.get(w) ?? null;
  }

  story(): null {
    return null;
  }

  played(): boolean {
    return false;
  }

  due(skill: Skill): readonly string[] {
    return skill === 'ear' ? [...this.dueEarWords] : [];
  }

  heard(w: string): WordRecord {
    const existing = this.wordMap.get(w);
    if (existing !== undefined) {
      const next: WordRecord = { ...existing, oida: existing.oida + 1 };
      this.wordMap.set(w, next);
      return next;
    }
    const created: WordRecord = {
      w,
      primera: 1,
      oida: 1,
      ear: makeSkillRecord(),
      mouth: makeSkillRecord(),
      read: null,
    };
    this.wordMap.set(w, created);
    return created;
  }

  answer(w: string): SkillRecord {
    const record = this.heard(w);
    return record.ear;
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
    this.streakDays += 1;
    this.streakMarkedCount += 1;
    this.emit();
  }

  addLearningMinutes(minutes: number): void {
    this.totalMinutes += minutes;
    this.emit();
  }

  recordStreakDay(): void {
    this.streakDays += 1;
    this.streakMarkedCount += 1;
    this.emit();
  }

  flush(): void {
    this.flushCountValue += 1;
    this.emit();
  }

  openForSpeaking(): boolean {
    return false;
  }

  setting(key: string): unknown {
    return this.settingsMap.get(key);
  }

  setSetting(key: string, value: unknown): void {
    this.settingsMap.set(key, value);
  }

  add(wordOrGoal: string): void {
    this.addedList.push({
      word: wordOrGoal,
      meaning: null,
      sentence: null,
      source: 'typed',
      sourceTitle: null,
      addedAt: 0,
    });
  }

  addedWord(word: string): AddedWord | null {
    const target = addedWordKey(word);
    return this.addedList.find((entry) => addedWordKey(entry.word) === target) ?? null;
  }

  addAddedWord(entry: AddedWord): AddedWord {
    const existing = this.addedWord(entry.word);
    if (existing !== null) return existing;
    this.addedList.push(entry);
    const key = addedWordKey(entry.word);
    if (!this.dueEarWords.some((w) => addedWordKey(w) === key)) {
      this.dueEarWords.push(entry.word);
    }
    this.emit();
    return entry;
  }

  editAddedWord(word: string, edit: AddedWordEdit): AddedWord | null {
    const idx = this.addedList.findIndex(
      (entry) => addedWordKey(entry.word) === addedWordKey(word),
    );
    if (idx < 0) return null;
    const prev = this.addedList[idx];
    if (prev === undefined) return null;
    const updated: AddedWord = {
      ...prev,
      meaning: edit.clearMeaning === true ? null : (edit.meaning ?? prev.meaning),
      sentence: edit.clearSentence === true ? null : (edit.sentence ?? prev.sentence),
    };
    this.addedList[idx] = updated;
    return updated;
  }

  removeAddedWord(word: string): boolean {
    const idx = this.addedList.findIndex(
      (entry) => addedWordKey(entry.word) === addedWordKey(word),
    );
    if (idx < 0) return false;
    this.addedList.splice(idx, 1);
    return true;
  }

  export(): string {
    return '{}';
  }
  import(): void {}
  reset(): void {
    this.wordMap.clear();
    this.addedList.length = 0;
  }

  emit(): void {
    for (const listener of [...this.listeners]) {
      listener();
    }
  }
}

export function createTestCourseCatalog(options?: {
  readonly repasoPalabras?: readonly { readonly w: string; readonly en?: string | null }[];
  readonly pairWords?: readonly string[];
  readonly levelWords?: readonly string[];
}): CourseCatalog & { readonly repaso: { readonly palabras: readonly unknown[] } } {
  const palabras = (options?.repasoPalabras ?? []).map((entry) => ({
    w: entry.w,
    ...(entry.en === undefined ? {} : { en: entry.en }),
  }));
  return {
    repaso: { palabras },
    load: () => Promise.resolve(),
    places: [],
    meta: () => null,
    story: () => Promise.resolve({}),
    book: () => Promise.resolve(null),
    pairs: (options?.pairWords ?? []).map((word) => ({
      word,
      say: word,
      scene: 'scene',
      yes: { scene: null, set: {}, cam: [] },
      no: { scene: null, set: {}, cam: [] },
    })),
    pairFor: () => null,
    levelItems: (options?.levelWords ?? []).map((word, idx) => ({
      word,
      step: idx + 1,
      pictures: [],
    })),
    callFor: () => null,
    clip: () => null,
    fixedClip: () => '',
    goodbyeWords: [],
    linesWith: () => Promise.resolve([]),
  };
}

export function createFakeServices(overrides: Partial<CoquiServices> = {}): {
  readonly services: CoquiServices;
  readonly clock: FakeClock;
  readonly keyValueStore: FakeKeyValueStore;
  readonly progressStore: TestProgressStore;
  readonly navigator: AppNavigator & { readonly gone: AppRoute[]; readonly backs: number };
} {
  const clock = new FakeClock(1_700_000_000_000);
  const keyValueStore = new FakeKeyValueStore();
  const progressStore = new TestProgressStore();
  const gone: AppRoute[] = [];
  let backs = 0;
  const appNavigator: AppNavigator & { readonly gone: AppRoute[]; readonly backs: number } = {
    gone,
    get backs() {
      return backs;
    },
    go(route) {
      gone.push(route);
    },
    back() {
      backs += 1;
    },
  };

  const townSnapshot: TownSnapshot = {
    currentBuildingId: 'home',
    currentRoomId: null,
    timeBlock: 'morning',
    townDay: 1,
    learnerLevel: 'a1',
    areaNeeds: {},
    buildingNeeds: {},
    slumpTier: 'none',
    activePrompt: null,
    homeItemStates: {},
    ownedHomeItems: [],
    activePlans: [],
    money: 0,
    appearance: {
      sex: 'male',
      bodyId: 'body',
      skinToneId: 'skin',
      hairId: 'hair',
      hairColorId: 'hairColor',
      primaryColorId: 'primary',
      accentColorId: 'accent',
      gearIds: [],
    },
    unlockedBuildingIds: new Set(),
    quietMode: false,
  };

  const townEngine: TownEngine = {
    changes: { subscribe: () => () => undefined },
    state: townSnapshot,
    dispatch: () => ({ type: 'townNoOpEvent', reason: null }),
    exportSave: () => {
      throw new Error('Unexpected exportSave call');
    },
    loadSave: () => undefined,
  };

  const appInfo: AppInfo = {
    build: '1',
    isWeb: true,
    isIos: false,
    isAndroid: false,
    installed: false,
    callsAllowed: false,
  };

  const wordDictionary: WordDictionary = {
    languageCode: 'es',
    lookup: () => Promise.resolve([]),
  };

  const services: CoquiServices = {
    courseCatalog: createTestCourseCatalog(),
    language: SPANISH,
    appNavigator,
    entitlements: {
      plan: 'free',
      changes: { subscribe: () => () => undefined },
      has: () => false,
      priceOf: () => null,
      callMinutes: () => null,
      buy: () => Promise.resolve(),
      restore: () => Promise.resolve(),
    },
    wordDictionary,
    progressStore,
    townEngine,
    keyValueStore,
    clock,
    rng: { next: () => 0.5 },
    haptics: { tick: vi.fn(), unlock: vi.fn() },
    appInfo,
    clipPlayer: {
      unlock: () => Promise.resolve(),
      preload: () => Promise.resolve([]),
      play: () => Promise.resolve(false),
      tone: vi.fn(),
      noiseBurst: vi.fn(),
      loop: vi.fn(),
      muted: false,
      stop: () => Promise.resolve(),
    },
    speechListener: {
      available: () => Promise.resolve(false),
      listen: () => ({
        result: Promise.resolve({
          alternatives: [],
          error: 'no-speech',
          msToSound: null,
          confidence: null,
        }),
        speechEnd: Promise.resolve(),
        cancel: vi.fn(),
      }),
    },
    phoneVoice: {
      canSpeak: () => false,
      speak: () => Promise.resolve(false),
      stop: () => Promise.resolve(),
    },
    externalUrlOpener: () => Promise.resolve(false),
    bookFileStore: {
      writeBook: () => Promise.resolve(),
      readBook: () => Promise.resolve(null),
      deleteBook: () => Promise.resolve(),
    },
    townStageFactory: {
      create: () =>
        Promise.resolve({
          apply: vi.fn(),
          send: vi.fn(),
          subscribe: () => () => undefined,
          resize: vi.fn(),
          setActive: vi.fn(),
          dispose: vi.fn(),
        }),
    },
    ...overrides,
  };

  return { services, clock, keyValueStore, progressStore, navigator: appNavigator };
}

export class FakeVideoPlayerPort implements VideoPlayerPort {
  private readonly listeners = new Set<(value: VideoPlayback) => void>();
  private currentTimeSeconds = 0;
  private playback: VideoPlayback = DEFAULT_VIDEO_PLAYBACK;

  readonly calls: string[] = [];
  closed = false;

  readonly changes: Subscribable<VideoPlayback> = {
    subscribe: (listener) => {
      this.listeners.add(listener);
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  emit(next: Partial<VideoPlayback>): void {
    this.playback = { ...this.playback, ...next };
    for (const listener of [...this.listeners]) {
      listener(this.playback);
    }
  }

  setPosition(seconds: number): void {
    this.currentTimeSeconds = seconds;
  }

  currentSeconds(): Promise<number> {
    return Promise.resolve(this.currentTimeSeconds);
  }

  play(): Promise<void> {
    this.calls.push('play');
    this.emit({ state: 'playing' });
    return Promise.resolve();
  }

  pause(): Promise<void> {
    this.calls.push('pause');
    this.emit({ state: 'paused' });
    return Promise.resolve();
  }

  seekTo(seconds: number): Promise<void> {
    this.calls.push(`seekTo:${String(seconds)}`);
    this.currentTimeSeconds = seconds;
    return Promise.resolve();
  }

  setRate(rate: number): Promise<void> {
    this.calls.push(`setRate:${String(rate)}`);
    this.emit({ rate });
    return Promise.resolve();
  }

  loadVideo(videoId: string): Promise<void> {
    this.calls.push(`loadVideo:${videoId}`);
    return Promise.resolve();
  }

  view(props: VideoPlayerViewProps) {
    return createElement('div', {
      'data-testid': 'fake-player-view',
      'data-aspect-ratio': String(props.aspectRatio),
    });
  }

  close(): Promise<void> {
    this.closed = true;
    this.calls.push('close');
    this.listeners.clear();
    return Promise.resolve();
  }
}

export class FakeIsolatedYouTubeBridge implements IsolatedYouTubeWebViewBridge {
  available = true;
  mountedOptions: NativeYouTubeMountOptions[] = [];
  updatedBounds: { readonly playerId: string; readonly bounds: NativePlayerBounds }[] = [];
  commands: string[] = [];
  currentTime = 0;

  private readonly stateListeners = new Set<(e: NativeStateChangeEvent) => void>();
  private readonly metaListeners = new Set<(e: NativeMetadataEvent) => void>();
  private readonly errorListeners = new Set<(e: NativeErrorEvent) => void>();
  private readonly webErrorListeners = new Set<(e: NativeWebResourceErrorEvent) => void>();

  isAvailable(): boolean {
    return this.available;
  }

  mount(options: NativeYouTubeMountOptions): Promise<void> {
    this.mountedOptions.push(options);
    this.commands.push(`mount:${options.videoId}`);
    return Promise.resolve();
  }

  updateBounds(options: { readonly playerId: string; readonly bounds: NativePlayerBounds }): Promise<void> {
    this.updatedBounds.push(options);
    this.commands.push('updateBounds');
    return Promise.resolve();
  }

  play(options: { readonly playerId: string }): Promise<void> {
    this.commands.push(`play:${options.playerId}`);
    return Promise.resolve();
  }

  pause(options: { readonly playerId: string }): Promise<void> {
    this.commands.push(`pause:${options.playerId}`);
    return Promise.resolve();
  }

  seekTo(options: { readonly playerId: string; readonly seconds: number }): Promise<void> {
    this.currentTime = options.seconds;
    this.commands.push(`seekTo:${String(options.seconds)}`);
    return Promise.resolve();
  }

  setRate(options: { readonly playerId: string; readonly rate: number }): Promise<void> {
    this.commands.push(`setRate:${String(options.rate)}`);
    return Promise.resolve();
  }

  loadVideo(options: {
    readonly playerId: string;
    readonly videoId: string;
    readonly embedUrl: string;
  }): Promise<void> {
    this.commands.push(`loadVideo:${options.videoId}`);
    return Promise.resolve();
  }

  getCurrentTime(): Promise<number> {
    return Promise.resolve(this.currentTime);
  }

  destroy(options: { readonly playerId: string }): Promise<void> {
    this.commands.push(`destroy:${options.playerId}`);
    return Promise.resolve();
  }

  addListener(
    eventName: 'stateChange',
    listener: (event: NativeStateChangeEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'metadata',
    listener: (event: NativeMetadataEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'error',
    listener: (event: NativeErrorEvent) => void,
  ): NativePluginListenerHandle;
  addListener(
    eventName: 'webResourceError',
    listener: (event: NativeWebResourceErrorEvent) => void,
  ): NativePluginListenerHandle;
  addListener(eventName: string, listener: unknown): NativePluginListenerHandle {
    if (eventName === 'stateChange') {
      const fn = listener as (event: NativeStateChangeEvent) => void;
      this.stateListeners.add(fn);
      return { remove: () => { this.stateListeners.delete(fn); } };
    }
    if (eventName === 'metadata') {
      const fn = listener as (event: NativeMetadataEvent) => void;
      this.metaListeners.add(fn);
      return { remove: () => { this.metaListeners.delete(fn); } };
    }
    if (eventName === 'error') {
      const fn = listener as (event: NativeErrorEvent) => void;
      this.errorListeners.add(fn);
      return { remove: () => { this.errorListeners.delete(fn); } };
    }
    const fn = listener as (event: NativeWebResourceErrorEvent) => void;
    this.webErrorListeners.add(fn);
    return { remove: () => { this.webErrorListeners.delete(fn); } };
  }

  emitStateChange(event: NativeStateChangeEvent): void {
    for (const fn of this.stateListeners) fn(event);
  }

  emitMetadata(event: NativeMetadataEvent): void {
    for (const fn of this.metaListeners) fn(event);
  }

  emitError(event: NativeErrorEvent): void {
    for (const fn of this.errorListeners) fn(event);
  }

  emitWebResourceError(event: NativeWebResourceErrorEvent): void {
    for (const fn of this.webErrorListeners) fn(event);
  }
}
