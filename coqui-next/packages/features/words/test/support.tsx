import {
  makeLanguage,
  makeSkillRecord,
  SPANISH,
  type AppNavigator,
  type AppRoute,
  type Book,
  type CallBrief,
  type ClipInfo,
  type CourseCatalog,
  type DictionaryMeaning,
  type Haptics,
  type HeardLine,
  type Language,
  type LanguageCatalog,
  type LevelItem,
  type Place,
  type ReviewPair,
  type StoryMeta,
  type WordDictionary,
} from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import {
  FakeAudioCoordinator,
  FakeClipPlayer,
  FakeClock,
  FakeKeyValueStore,
  FakePhoneVoice,
  FakeSpeechListener,
} from '@coqui/testing';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import type { ReactNode } from 'react';
import {
  RepasoData,
  WordPictureIndex,
  type RepasoSentence,
  type RepasoWord,
  type WordPictureEntry,
} from '../src/index.ts';

export const DAY_MS = 86_400_000;

export const ARABIC: Language = makeLanguage({
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: 'rtl',
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'agent_ar',
  micWords: {
    ready: 'جاهز',
    listening: 'أسمعك',
    thinking: 'لحظة',
    theySpeak: 'اسمع',
    right: 'ممتاز',
    notYet: 'مرة أخرى',
  },
  tabNames: {
    library: 'المكتبة',
    words: 'الكلمات',
    map: 'الخريطة',
    speak: 'تكلم',
    me: 'أنا',
  },
});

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

export class GateClips extends FakeClipPlayer {
  readonly playedIds: string[] = [];
  readonly pending: { resolve: (value: boolean) => void; settled: boolean }[] = [];
  stops = 0;

  override play(clipId: string): Promise<boolean> {
    this.playedIds.push(clipId);
    return new Promise<boolean>((resolve) => {
      this.pending.push({ resolve, settled: false });
    });
  }

  finish(toEnd = true): void {
    for (const item of [...this.pending]) {
      if (!item.settled) {
        item.settled = true;
        item.resolve(toEnd);
      }
    }
    this.pending.length = 0;
  }

  override stop(): Promise<void> {
    this.stops += 1;
    this.finish(false);
    return super.stop();
  }
}

export class FakeWordDictionary implements WordDictionary {
  readonly languageCode: string;
  readonly entries: Readonly<Record<string, readonly DictionaryMeaning[]>>;
  readonly onLookup:
    | ((word: string) => Promise<readonly DictionaryMeaning[]>)
    | undefined;
  readonly lookedUp: string[] = [];

  constructor(options: {
    readonly languageCode?: string;
    readonly entries?: Readonly<Record<string, readonly DictionaryMeaning[]>>;
    readonly onLookup?: (word: string) => Promise<readonly DictionaryMeaning[]>;
  } = {}) {
    this.languageCode = options.languageCode ?? 'es';
    this.entries = options.entries ?? {};
    this.onLookup = options.onLookup;
  }

  async lookup(word: string): Promise<readonly DictionaryMeaning[]> {
    this.lookedUp.push(word);
    if (this.onLookup !== undefined) return this.onLookup(word);
    const exact = this.entries[word];
    if (exact !== undefined) return exact;
    const lowered = word.toLowerCase();
    for (const [k, v] of Object.entries(this.entries)) {
      if (k.toLowerCase() === lowered) return v;
    }
    return [];
  }
}

export class TestCourseCatalog implements CourseCatalog, LanguageCatalog {
  readonly language: Language;
  readonly places: readonly Place[];
  readonly pairs: readonly ReviewPair[];
  readonly levelItems: readonly LevelItem[] = [];
  readonly goodbyeWords: readonly string[] = [];
  readonly metas: ReadonlyMap<string, StoryMeta>;
  readonly clipsById: ReadonlyMap<string, ClipInfo>;
  readonly heardLinesByWord: ReadonlyMap<string, readonly HeardLine[]>;
  repaso: RepasoData | null;
  wordPictureIndex: WordPictureIndex;
  loadCount = 0;
  failLoad = false;

  constructor(options: {
    readonly language?: Language;
    readonly places?: readonly Place[];
    readonly metas?: ReadonlyMap<string, StoryMeta>;
    readonly pairs?: readonly ReviewPair[];
    readonly clips?: ReadonlyMap<string, ClipInfo>;
    readonly heardLines?: ReadonlyMap<string, readonly HeardLine[]>;
    readonly repaso?: RepasoData | null;
    readonly wordPictureIndex?: WordPictureIndex;
  } = {}) {
    this.language = options.language ?? SPANISH;
    this.places = options.places ?? [];
    this.metas = options.metas ?? new Map();
    this.pairs = options.pairs ?? [];
    this.clipsById = options.clips ?? new Map();
    this.heardLinesByWord = options.heardLines ?? new Map();
    this.repaso = options.repaso ?? null;
    this.wordPictureIndex = options.wordPictureIndex ?? WordPictureIndex.empty;
  }

  load(): Promise<void> {
    this.loadCount += 1;
    if (this.failLoad) return Promise.reject(new Error('course load failed'));
    return Promise.resolve();
  }

  meta(id: string): StoryMeta | null {
    return this.metas.get(id) ?? null;
  }

  story(): Promise<Readonly<Record<string, unknown>>> {
    return Promise.resolve({});
  }

  book(): Promise<Book | null> {
    return Promise.resolve(null);
  }

  pairFor(word: string): ReviewPair | null {
    return this.pairs.find((p) => p.word === word) ?? null;
  }

  callFor(): CallBrief | null {
    return null;
  }

  clip(id: string): ClipInfo | null {
    return this.clipsById.get(id) ?? null;
  }

  fixedClip(role: string): string {
    return role;
  }

  linesWith(word: string, storyIds: Iterable<string>, max = 5): Promise<readonly HeardLine[]> {
    const allowed = new Set(storyIds);
    const lines = (this.heardLinesByWord.get(word) ?? [])
      .filter((line) => allowed.has(line.storyId))
      .slice(0, max);
    return Promise.resolve(lines);
  }
}

export class RawGetterCourseCatalog implements CourseCatalog, LanguageCatalog {
  private readonly inner: TestCourseCatalog;
  private readonly rawRepasoValue: unknown;
  private readonly rawPicturesValue: unknown;

  constructor(options: {
    readonly inner: TestCourseCatalog;
    readonly rawRepaso: unknown;
    readonly rawWordPictureIndex: unknown;
  }) {
    this.inner = options.inner;
    this.rawRepasoValue = options.rawRepaso;
    this.rawPicturesValue = options.rawWordPictureIndex;
  }

  get repaso(): unknown {
    return this.rawRepasoValue;
  }

  get wordPictureIndex(): unknown {
    return this.rawPicturesValue;
  }

  get language(): Language {
    return this.inner.language;
  }

  get places(): readonly Place[] {
    return this.inner.places;
  }

  get pairs(): readonly ReviewPair[] {
    return this.inner.pairs;
  }

  get levelItems(): readonly LevelItem[] {
    return this.inner.levelItems;
  }

  get goodbyeWords(): readonly string[] {
    return this.inner.goodbyeWords;
  }

  load(): Promise<void> {
    return this.inner.load();
  }

  meta(id: string): StoryMeta | null {
    return this.inner.meta(id);
  }

  story(): Promise<Readonly<Record<string, unknown>>> {
    return this.inner.story();
  }

  book(): Promise<Book | null> {
    return this.inner.book();
  }

  pairFor(word: string): ReviewPair | null {
    return this.inner.pairFor(word);
  }

  callFor(): CallBrief | null {
    return this.inner.callFor();
  }

  clip(id: string): ClipInfo | null {
    return this.inner.clip(id);
  }

  fixedClip(role: string): string {
    return this.inner.fixedClip(role);
  }

  linesWith(word: string, storyIds: Iterable<string>, max = 5): Promise<readonly HeardLine[]> {
    return this.inner.linesWith(word, storyIds, max);
  }
}

export function makePlace(
  id: string,
  n: number,
  name: string,
  stories: readonly string[] = [],
): Place {
  return {
    id,
    n,
    name,
    en: name,
    fork: null,
    stories,
    pictureStories: [],
    routines: [],
    scenes: [],
  };
}

export function makePair(word: string, scene = 'casa'): ReviewPair {
  return {
    word,
    say: word,
    scene,
    yes: { scene: null, set: {}, cam: [0, 0, 1] },
    no: { scene: null, set: {}, cam: [0, 0, 1] },
  };
}

export function makeClip(id: string, text = id): ClipInfo {
  return {
    id,
    who: 'a',
    text,
    habla: null,
    startMs: 0,
    endMs: 1000,
    url: `audio/${id}.mp3`,
  };
}

export function makeRepasoSentence(options: {
  readonly clip?: string;
  readonly story?: string;
  readonly text?: string;
  readonly tokens?: readonly string[];
  readonly forbidden?: readonly string[];
  readonly picture?: string | null;
  readonly forHearing?: boolean;
  readonly forBuilding?: boolean;
} = {}): RepasoSentence {
  return {
    clip: options.clip ?? 'c1',
    story: options.story ?? 's1',
    text: options.text ?? 'La casa.',
    tokens: options.tokens ?? ['la', 'casa'],
    forbidden: options.forbidden ?? ['casa'],
    picture: options.picture ?? null,
    forHearing: options.forHearing ?? true,
    forBuilding: options.forBuilding ?? false,
  };
}

export function makeRepasoWord(options: {
  readonly word: string;
  readonly place?: string;
  readonly scoring?: 'cual' | 'queOyes' | 'none';
  readonly solo?: string | null;
  readonly meaning?: string | null;
  readonly apart?: readonly string[];
  readonly meaningApart?: readonly string[];
  readonly pairLines?: readonly { readonly clip: string; readonly text: string; readonly story: string | null }[];
  readonly sentences?: readonly number[];
  readonly where?: readonly { readonly sentence: number; readonly others: readonly string[] }[];
  readonly say?: readonly {
    readonly clip: string;
    readonly story: string;
    readonly text: string;
    readonly forms: readonly string[];
    readonly before: string;
    readonly picture: string | null;
  }[];
}): RepasoWord {
  return {
    word: options.word,
    place: options.place ?? 'casa',
    scoring: options.scoring ?? 'cual',
    solo: options.solo ?? null,
    meaning: options.meaning ?? null,
    apart: options.apart ?? [],
    meaningApart: options.meaningApart ?? [],
    pairLines: options.pairLines ?? [],
    sentences: options.sentences ?? [],
    where: options.where ?? [],
    say: options.say ?? [],
  };
}

export function makeWordPicture(options: {
  readonly word: string;
  readonly place?: string;
  readonly picturable?: boolean;
  readonly image?: string | null;
  readonly espera?: string | null;
}): WordPictureEntry {
  return {
    word: options.word,
    place: options.place ?? 'casa',
    picturable: options.picturable ?? true,
    image: options.image ?? null,
    espera: options.espera ?? null,
  };
}

export class Rig<
  TCourse extends CourseCatalog & LanguageCatalog = TestCourseCatalog,
> {
  readonly clock: FakeClock;
  readonly kv: FakeKeyValueStore;
  readonly audio: FakeAudioCoordinator;
  readonly clips: FakeClipPlayer;
  readonly phoneVoice: FakePhoneVoice;
  readonly haptics: FakeHaptics;
  readonly nav: FakeNavigator;
  readonly course: TCourse;
  readonly dictionary: WordDictionary;
  readonly progress: PalabrasStore;

  constructor(options: {
    readonly clock?: FakeClock;
    readonly course?: TCourse;
    readonly clips?: FakeClipPlayer;
    readonly phoneVoice?: FakePhoneVoice;
    readonly dictionary?: WordDictionary;
    readonly palabrasJsScheduler?: boolean;
  } = {}) {
    this.clock = options.clock ?? new FakeClock(Date.UTC(2026, 10, 19, 12, 0, 0));
    this.kv = new FakeKeyValueStore();
    this.audio = new FakeAudioCoordinator();
    this.clips = options.clips ?? new FakeClipPlayer(this.audio);
    this.phoneVoice = options.phoneVoice ?? new FakePhoneVoice(this.audio);
    this.haptics = new FakeHaptics();
    this.nav = new FakeNavigator();
    this.course = options.course ?? (new TestCourseCatalog() as unknown as TCourse);
    this.dictionary = options.dictionary ?? new FakeWordDictionary({ languageCode: this.course.language.code });
    this.progress = new PalabrasStore(this.kv, this.clock, {
      language: this.course.language,
      ...(options.palabrasJsScheduler === true ? { palabrasJsScheduler: true } : {}),
    });
  }

  get now(): number {
    return this.clock.nowMs();
  }

  seedWord(
    word: string,
    options: {
      readonly ear?: number;
      readonly mouth?: number;
      readonly mouthN?: number;
      readonly read?: number | null;
      readonly due?: number | null;
      readonly dueMs?: number | null;
      readonly mouthDue?: number | null;
      readonly mouthDueMs?: number | null;
      readonly readDue?: number | null;
      readonly earAparc?: number;
      readonly mouthAparc?: number;
      readonly oida?: number;
    } = {},
  ): void {
    const raw = JSON.parse(this.progress.export()) as Record<string, unknown>;
    const palabras = (raw['palabras'] as Record<string, unknown> | undefined) ?? {};
    const earDue =
      options.dueMs !== undefined && options.dueMs !== null
        ? options.dueMs
        : options.due === undefined || options.due === null
          ? 0
          : this.now + options.due * DAY_MS;
    const mouthDue =
      options.mouthDueMs !== undefined && options.mouthDueMs !== null
        ? options.mouthDueMs
        : options.mouthDue === undefined || options.mouthDue === null
          ? 0
          : this.now + options.mouthDue * DAY_MS;
    const readDue =
      options.readDue === undefined || options.readDue === null
        ? 0
        : this.now + options.readDue * DAY_MS;

    const entry: Record<string, unknown> = {
      w: word,
      primera: this.now,
      oida: options.oida ?? 0,
      ear: {
        ...makeSkillRecord(),
        etapa: options.ear ?? 1,
        due: earDue,
        aparcada: options.earAparc ?? 0,
      },
      mouth: {
        ...makeSkillRecord(),
        etapa: options.mouth ?? 0,
        n: options.mouthN ?? 0,
        due: mouthDue,
        aparcada: options.mouthAparc ?? 0,
      },
    };
    if (options.read !== undefined && options.read !== null) {
      entry['read'] = {
        ...makeSkillRecord(),
        etapa: options.read,
        due: readDue,
      };
    }
    palabras[word] = entry;
    raw['palabras'] = palabras;
    this.progress.import(JSON.stringify(raw));
  }

  setCefr(cefr: string): void {
    const raw = JSON.parse(this.progress.export()) as Record<string, unknown>;
    raw['nivel'] = {
      t: this.now,
      log: [],
      historias: 0,
      cefr,
    };
    this.progress.import(JSON.stringify(raw));
  }

  played(storyId: string): void {
    this.progress.storyFinished({
      id: storyId,
      focusWords: [],
      backAgain: [],
      lost: 0,
      log: [],
    });
  }

  get services(): CoquiServices {
    return {
      courseCatalog: this.course,
      language: this.course.language,
      appNavigator: this.nav,
      entitlements: {
        plan: 'free',
        changes: { subscribe: () => () => undefined },
        has: () => false,
        priceOf: () => null,
        callMinutes: () => null,
        buy: () => Promise.resolve(),
        restore: () => Promise.resolve(),
      },
      wordDictionary: this.dictionary,
      progressStore: this.progress,
      townEngine: {
        changes: { subscribe: () => () => undefined },
        state: {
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
        },
        dispatch: () => ({ type: 'townNoOpEvent', reason: 'unused' }),
        exportSave: () => {
          throw new Error('unused');
        },
        loadSave: () => undefined,
      },
      keyValueStore: this.kv,
      clock: this.clock,
      rng: { next: () => 0.5 },
      haptics: this.haptics,
      appInfo: {
        build: '100',
        isWeb: true,
        isIos: false,
        isAndroid: false,
        installed: false,
        callsAllowed: false,
      },
      clipPlayer: this.clips,
      speechListener: new FakeSpeechListener(this.audio),
      phoneVoice: this.phoneVoice,
      externalUrlOpener: () => Promise.resolve(false),
      bookFileStore: {
        writeBook: () => Promise.resolve(),
        readBook: () => Promise.resolve(null),
        deleteBook: () => Promise.resolve(),
      },
      townStageFactory: {
        create: () => {
          throw new Error('unused');
        },
      },
    };
  }
}

export function withProvider<TCourse extends CourseCatalog & LanguageCatalog>(
  rig: Rig<TCourse>,
  children: ReactNode,
) {
  return <CoquiProvider services={rig.services}>{children}</CoquiProvider>;
}

export function addedRig(options: {
  readonly zapatoInCourse?: boolean;
  readonly dictionary?: WordDictionary;
  readonly wordPictures?: readonly WordPictureEntry[];
} = {}): Rig {
  const words = [
    makeRepasoWord({
      word: 'casa',
      meaning: 'house',
      solo: 'solo-casa',
      pairLines: [{ clip: 'p-casa', text: 'Esta es la casa.', story: null }],
    }),
    makeRepasoWord({
      word: 'pájaro',
      meaning: 'bird',
      solo: 'solo-pajaro',
      pairLines: [{ clip: 'p-pajaro', text: 'El pájaro.', story: null }],
    }),
    ...(options.zapatoInCourse === true
      ? [
          makeRepasoWord({
            word: 'zapato',
            meaning: 'shoe',
            solo: 'solo-zapato',
            pairLines: [{ clip: 'p-zapato', text: 'Un zapato.', story: null }],
          }),
        ]
      : []),
  ];
  const pictures =
    options.wordPictures ?? [
      makeWordPicture({ word: 'casa', image: 'word_assets/casa.png' }),
      ...(options.zapatoInCourse === true
        ? [makeWordPicture({ word: 'zapato', image: 'word_assets/zapato.png' })]
        : []),
    ];
  const clips = new Map<string, ClipInfo>([
    ['solo-casa', makeClip('solo-casa', 'casa')],
    ['solo-pajaro', makeClip('solo-pajaro', 'pájaro')],
    ...(options.zapatoInCourse === true
      ? ([['solo-zapato', makeClip('solo-zapato', 'zapato')]] as const)
      : []),
  ]);
  const course = new TestCourseCatalog({
    places: [makePlace('casa', 1, 'La casa', ['s1', 's2'])],
    metas: new Map([
      ['s1', { id: 's1', title: 'Story 1', minutes: 2, minApp: null }],
      ['s2', { id: 's2', title: 'Story 2', minutes: 2, minApp: null }],
    ]),
    pairs: [
      makePair('casa'),
      makePair('pájaro'),
      ...(options.zapatoInCourse === true ? [makePair('zapato')] : []),
    ],
    clips,
    repaso: new RepasoData([], words),
    wordPictureIndex: new WordPictureIndex(pictures),
  });
  const rig = new Rig({
    course,
    ...(options.dictionary !== undefined ? { dictionary: options.dictionary } : {}),
  });
  rig.seedWord('casa', { ear: 2, due: 3 });
  return rig;
}
