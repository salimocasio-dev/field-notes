// The visual proof host: mounts the real check module on fake services, as the Flutter dev entries do.
//   ?scenario=level   the level check          ?scenario=exam   the A1 stage exam
//   ?shell=bare       no 480px column (the app shell's default is the column)
import {
  ALLOW_ALL_ENTITLEMENTS, Mulberry32, SPANISH,
  type ClipPlayer, type CourseCatalog, type ListenOptions, type SpeechListener, type SpeechResult, type SpeechTurn,
  type TownSnapshot,
} from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore, FakePhoneVoice, FakeTownStageFactory } from '@coqui/testing';
import { NocheRoot } from '@coqui/ui';
import { CoquiProvider, type CoquiServices } from '@coqui/wiring';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { createCheckModule, type CheckRoute } from '../../../src/index.ts';
import { forWeb, levelCheckFixture, stageExamFixture } from '../fixtures.ts';
import './host.css';

/** How long a fake recording "plays" (ms). Kept in step with CLIP_MS in flutter-build.mjs. */
const CLIP_MS = 2500;
/** What the fake recogniser always hears. Kept in step with HEARD in flutter-build.mjs. */
const HEARD = 'yes';
/** The Flutter FakeClock's start: 2026-11-19 15:00 UTC. It never moves on its own. */
const CLOCK_START = Date.UTC(2026, 10, 19, 15);

function never(): never {
  throw new Error('Unexpected host service call.');
}

/** Plays any clip successfully after CLIP_MS, silently. stop() ends the pending play unfinished. */
class QuietClipPlayer implements ClipPlayer {
  muted = false;
  private readonly pending = new Set<() => void>();
  unlock(): Promise<void> { return Promise.resolve(); }
  preload(): Promise<readonly string[]> { return Promise.resolve([]); }
  play(_clipId: string, limitMs: number | null = null): Promise<boolean> {
    return new Promise((resolve) => {
      const wait = limitMs === null ? CLIP_MS : Math.min(limitMs, CLIP_MS);
      const finish = (ended: boolean) => { this.pending.delete(cancel); clearTimeout(timer); resolve(ended); };
      const cancel = () => { finish(false); };
      const timer = setTimeout(() => { finish(limitMs === null || limitMs >= CLIP_MS); }, wait);
      this.pending.add(cancel);
    });
  }
  playAtRate(clipId: string): Promise<boolean> { return this.play(clipId); }
  tone(): void { /* silent */ }
  noiseBurst(): void { /* silent */ }
  loop(): void { /* silent */ }
  stop(): Promise<void> {
    for (const cancel of [...this.pending]) cancel();
    return Promise.resolve();
  }
}

/**
 * Hears HEARD (first sound at 120 ms, end of speech at 300 ms, result at 420 ms: the Flutter fake's pace).
 * `examiner`: hears once, then is silent for six turns (no-speech at 500 ms), over and over; the first
 * hearing is the mic test's. Kept in step with the Dart entries in flutter-build.mjs.
 */
class HearingListener implements SpeechListener {
  private turns = 0;
  constructor(private readonly examiner: boolean) {}
  available(): Promise<boolean> { return Promise.resolve(true); }
  listen(options: ListenOptions): SpeechTurn {
    const index = this.turns;
    this.turns += 1;
    if (this.examiner && index > 0 && (index - 1) % 7 !== 0) return this.silence();
    return this.hear(options);
  }
  private silence(): SpeechTurn {
    let settle: (result: SpeechResult) => void = () => undefined;
    const result = new Promise<SpeechResult>((resolve) => { settle = resolve; });
    const timer = setTimeout(() => { settle({ alternatives: [], error: 'no-speech', msToSound: null, confidence: null }); }, 500);
    return {
      result, speechEnd: result.then(() => undefined),
      cancel: () => { clearTimeout(timer); settle({ alternatives: [], error: 'aborted', msToSound: null, confidence: null }); },
    };
  }
  private hear(options: ListenOptions): SpeechTurn {
    let settle: (result: SpeechResult) => void = () => undefined;
    let endSpeech: () => void = () => undefined;
    const result = new Promise<SpeechResult>((resolve) => { settle = resolve; });
    const speechEnd = new Promise<void>((resolve) => { endSpeech = resolve; });
    const cap = Math.max(0, options.maxAlternatives ?? 5);
    const t1 = setTimeout(endSpeech, 300);
    const t2 = setTimeout(() => {
      endSpeech();
      settle({ alternatives: [HEARD].slice(0, cap), error: null, msToSound: 120, confidence: null });
    }, 420);
    return {
      result, speechEnd,
      cancel: () => {
        clearTimeout(t1); clearTimeout(t2); endSpeech();
        settle({ alternatives: [], error: 'aborted', msToSound: null, confidence: null });
      },
    };
  }
}

/** An empty course: the check only reads it to pick words to mark known. */
const course: CourseCatalog & { readonly language: typeof SPANISH } = {
  language: SPANISH,
  load: () => Promise.resolve(),
  places: [], pairs: [], levelItems: [], goodbyeWords: [],
  meta: () => null, story: () => Promise.resolve({}), book: () => Promise.resolve(null),
  pairFor: () => null, callFor: () => null, clip: () => null, fixedClip: () => '',
  linesWith: () => Promise.resolve([]),
};

function buildServices() {
  const clock = new FakeClock(CLOCK_START);
  // The page moves the fake clock on (see flutter-build.mjs): for what the app waits for by the clock.
  Reflect.set(window, '__coquiAdvance', (ms: number) => { clock.advance(ms); });
  const keyValueStore = new FakeKeyValueStore();
  const progressStore = new PalabrasStore(keyValueStore, clock, { language: SPANISH });
  const navigator = { go: () => undefined, back: () => undefined };
  const services: CoquiServices = {
    courseCatalog: course, language: SPANISH, appNavigator: navigator, entitlements: ALLOW_ALL_ENTITLEMENTS,
    wordDictionary: { languageCode: SPANISH.code, lookup: () => Promise.resolve([]) },
    progressStore,
    townEngine: {
      changes: { subscribe: () => () => undefined },
      get state(): TownSnapshot { return never(); },
      dispatch: never, exportSave: never, loadSave: never,
    },
    keyValueStore, clock, rng: new Mulberry32(1),
    haptics: { tick: () => undefined, unlock: () => undefined },
    appInfo: { build: 'visual', isWeb: true, isIos: false, isAndroid: false, installed: false, callsAllowed: false },
    clipPlayer: new QuietClipPlayer(), speechListener: new HearingListener(scenario === 'exam'),
    phoneVoice: new FakePhoneVoice(), externalUrlOpener: () => Promise.resolve(false),
    bookFileStore: { writeBook: never, readBook: () => Promise.resolve(null), deleteBook: () => Promise.resolve() },
    townStageFactory: new FakeTownStageFactory(),
  };
  return { services, keyValueStore };
}

const params = new URLSearchParams(window.location.search);
const scenario = params.get('scenario') === 'exam' ? 'exam' : 'level';
const route: CheckRoute = scenario === 'exam' ? { type: 'stageExamRoute', stage: 'a1' } : { type: 'levelCheckRoute' };
const { services, keyValueStore } = buildServices();
// See forWeb: the language code and the empty prompts of the Dart fixtures.
const module = createCheckModule({
  levelCheck: forWeb(levelCheckFixture, SPANISH.code),
  stageExam: forWeb(stageExamFixture, SPANISH.code),
  storage: keyValueStore,
  // Flutter draws a "Picture not loaded" tile for the exam's picture options; no pictures here either.
  pictureUrl: () => null,
});

const rootElement = document.getElementById('root');
if (rootElement === null) throw new Error('no #root');
document.documentElement.dataset['shell'] = params.get('shell') ?? 'column';
void module.load().then(({ Screen }) => {
  createRoot(rootElement).render(
    <StrictMode>
      <NocheRoot className="coqui-app">
        <CoquiProvider services={services}>
          <div className="coqui-shell">
            <main className="coqui-screen" data-bar="false"><Screen route={route} /></main>
          </div>
        </CoquiProvider>
      </NocheRoot>
    </StrictMode>,
  );
});
