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
import {
  DEFAULT_VIDEO_PLAYBACK,
  type VideoPlayback,
  type VideoPlayerPort,
  type VideoPlayerViewProps,
} from '../../src/index.ts';

/* Written from test/helpers/fakes.ts without vitest, so the visual harness can run in a browser. */
const noop = (): void => undefined;

export class DevProgressStore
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

export function createDevCourseCatalog(options?: {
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

export function createDevServices(overrides: Partial<CoquiServices> = {}): {
  readonly services: CoquiServices;
  readonly clock: FakeClock;
  readonly keyValueStore: FakeKeyValueStore;
  readonly progressStore: DevProgressStore;
  readonly navigator: AppNavigator & { readonly gone: AppRoute[]; readonly backs: number };
} {
  const clock = new FakeClock(1_700_000_000_000);
  const keyValueStore = new FakeKeyValueStore();
  const progressStore = new DevProgressStore();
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
    courseCatalog: createDevCourseCatalog(),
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
    haptics: { tick: noop, unlock: noop },
    appInfo,
    clipPlayer: {
      unlock: () => Promise.resolve(),
      preload: () => Promise.resolve([]),
      play: () => Promise.resolve(false),
      tone: noop,
      noiseBurst: noop,
      loop: noop,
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
        cancel: noop,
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
          apply: noop,
          send: noop,
          subscribe: () => () => undefined,
          resize: noop,
          setActive: noop,
          dispose: noop,
        }),
    },
    ...overrides,
  };

  return { services, clock, keyValueStore, progressStore, navigator: appNavigator };
}


/** The words that have a meaning in the harness course. The rest show "no meaning yet". */
export const DEV_MEANINGS: readonly { readonly w: string; readonly en: string }[] = [
  { w: 'hola', en: 'hello' },
  { w: 'días', en: 'days' },
  { w: 'cita', en: 'appointment' },
  { w: 'urgente', en: 'urgent' },
  { w: 'clientes', en: 'clients' },
];

/** The moment of the video the harness holds, in seconds: inside the "Necesito ponerme…" line. */
export const DEV_START_SECONDS = 43;

/**
 * A player that never touches the network: a plain 16:9 box in the lesson panel colour, stopped at
 * a fixed moment. `harness-seek` window events move the moment, so a run can advance the line.
 */
export class DevPlayerPort implements VideoPlayerPort {
  private readonly listeners = new Set<(value: VideoPlayback) => void>();
  private seconds = DEV_START_SECONDS;
  private playback: VideoPlayback = {
    ...DEFAULT_VIDEO_PLAYBACK,
    state: 'paused',
    title: 'Learn Spanish Video Series Buena Gente S1 E3',
    author: 'Spanish Playground',
    durationMs: 4 * 60_000,
  };

  readonly changes: Subscribable<VideoPlayback> = {
    subscribe: (listener) => {
      this.listeners.add(listener);
      queueMicrotask(() => {
        listener(this.playback);
      });
      return () => {
        this.listeners.delete(listener);
      };
    },
  };

  private readonly onSeek = (event: Event): void => {
    if (!(event instanceof CustomEvent) || typeof event.detail !== 'number') return;
    this.seconds = event.detail;
    this.playback = { ...this.playback };
    for (const listener of [...this.listeners]) listener(this.playback);
  };

  constructor() {
    window.addEventListener('harness-seek', this.onSeek);
  }

  currentSeconds(): Promise<number> {
    return Promise.resolve(this.seconds);
  }

  play(): Promise<void> {
    return Promise.resolve();
  }

  pause(): Promise<void> {
    return Promise.resolve();
  }

  seekTo(seconds: number): Promise<void> {
    this.seconds = seconds;
    return Promise.resolve();
  }

  setRate(): Promise<void> {
    return Promise.resolve();
  }

  loadVideo(): Promise<void> {
    return Promise.resolve();
  }

  view(props: VideoPlayerViewProps) {
    return createElement('div', {
      'data-testid': 'dev-player-view',
      'data-aspect-ratio': String(props.aspectRatio),
      style: {
        inlineSize: '100%',
        blockSize: '100%',
        background: 'var(--noche-lesson-panel)',
        border: '1px solid var(--noche-lesson-line)',
        boxSizing: 'border-box',
      },
    });
  }

  close(): Promise<void> {
    window.removeEventListener('harness-seek', this.onSeek);
    this.listeners.clear();
    return Promise.resolve();
  }
}
