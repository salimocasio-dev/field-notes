import { ALLOW_ALL_ENTITLEMENTS, makeCallBrief, SPANISH } from '@coqui/contracts';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it } from 'vitest';
import {
  CALL_FIN_CAP_MS,
  CALL_HANDSHAKE_TIMEOUT_MS,
  CALL_REPEAT_AFTER_MS,
  CALL_TEXTS,
  CallController,
  CallMinutesMeter,
  CallReview,
  CallStartError,
  makeSignedUrlCallToken,
  readCallPlan,
  rememberSpeakingUnlocked,
  ReplyFit,
  requestCallLaunch,
  SPEAK_WORDING,
  SPEAKING_UNLOCKED_KEY,
  takeCallLaunch,
  WebCallSession,
  type CallRoute,
  type CallTokenSource,
  type Conv,
  type ConvLibrary,
  type ConvOptions,
} from '../src/index.ts';
import {
  FakeCallSession,
  FakeConv,
  FakeCourseCatalog,
  FakeEntitlements,
  FakeNavigator,
  FakeProgressStore,
} from './fakes.ts';

function flushMicrotasks(): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, 0);
  });
}

describe('CallController, CallPlan, CallMinutesMeter, ReplyFit & CallReview', () => {
  it('unlocks CallPlan by 20 words, skill checks, or levelResult and remembers unlock', () => {
    const progress = new FakeProgressStore();
    expect(readCallPlan(progress).open).toBe(false);

    progress.seedUnlockedWords(19);
    expect(readCallPlan(progress).open).toBe(false);

    progress.seedWord('palabra20', { openForSpeaking: true, earEtapa: 1 });
    const pureOpened = readCallPlan(progress);
    expect(pureOpened.open).toBe(true);
    expect(progress.setting(SPEAKING_UNLOCKED_KEY)).toBeUndefined();

    rememberSpeakingUnlocked(progress, pureOpened);
    expect(progress.setting(SPEAKING_UNLOCKED_KEY)).toBe(true);

    const bySkills = new FakeProgressStore();
    bySkills.skillCheckResults = new Map([
      ['reading', { level: 'a1' }],
      ['listening', { level: 'a1' }],
      ['writing', { level: 'a1' }],
      ['speaking', { level: 'belowA1' }],
    ]);
    expect(readCallPlan(bySkills).open).toBe(false);
    bySkills.skillCheckResults = new Map([
      ['reading', { level: 'a1' }],
      ['listening', { level: 'a1' }],
      ['writing', { level: 'a1' }],
      ['speaking', { level: 'a1' }],
    ]);
    expect(readCallPlan(bySkills).open).toBe(true);

    const byLevel = new FakeProgressStore();
    byLevel.levelResult = { log: [], cefr: 'A2' };
    expect(readCallPlan(byLevel).open).toBe(true);
  });

  it('enforces CallLaunch 5s anti-replay and ProgressStore ownership', () => {
    const session = new FakeCallSession();
    const clock = new FakeClock(1_000);
    const nav = new FakeNavigator();
    const progress = new FakeProgressStore();
    const otherProgress = new FakeProgressStore();
    const route: CallRoute = { type: 'callRoute', placeId: 'casa', callId: null };

    expect(takeCallLaunch(session, clock, progress, route)).toBe(false);

    requestCallLaunch(session, nav, clock, progress, route);
    expect(nav.routes).toEqual([route]);
    expect(takeCallLaunch(session, clock, otherProgress, route)).toBe(false);

    requestCallLaunch(session, nav, clock, progress, route);
    clock.advance(4999);
    expect(takeCallLaunch(session, clock, progress, route)).toBe(true);
    expect(takeCallLaunch(session, clock, progress, route)).toBe(false);

    requestCallLaunch(session, nav, clock, progress, route);
    clock.advance(5000);
    expect(takeCallLaunch(session, clock, progress, route)).toBe(false);
  });

  it('debits CallMinutesMeter across local month rollover and serializes persistence', async () => {
    const storage = new FakeKeyValueStore();
    const entitlements = new FakeEntitlements();
    entitlements.minutesAllowance = 3;
    const dec31 = new Date(2026, 11, 31, 23, 59, 0, 0).getTime();
    const clock = new FakeClock(dec31);
    const meter = new CallMinutesMeter(entitlements, clock, storage);

    expect(meter.displayMinutes).toBe(3);
    const jan1Plus30s = new Date(2027, 0, 1, 0, 0, 30, 0).getTime();
    const chargedTo = meter.spend(dec31, jan1Plus30s);
    expect(chargedTo).toBe(jan1Plus30s);
    await meter.flushWrites();

    expect(storage.read('usedMs-2026-12')).toBe('60000');
    expect(storage.read('usedMs-2027-1')).toBe('30000');
    expect(meter.remainingAt(dec31)).toBe(120_000);
    expect(meter.remainingAt(jan1Plus30s)).toBe(150_000);
  });

  it('grades independent answers only and supports both RepasoCatalog and raw repaso JSON', () => {
    const progress = new FakeProgressStore();
    const rawCourse = new FakeCourseCatalog();
    const fitRaw = new ReplyFit(rawCourse, ['agua', 'café']);
    expect(fitRaw.answeredWords('¿Quieres agua?', 'Sí, agua por favor.')).toEqual(['agua']);
    // Rejects echoes and questions in reply.
    expect(fitRaw.answeredWords('¿Quieres agua?', '¿Quieres agua?')).toEqual([]);
    expect(fitRaw.answeredWords('¿Quieres agua?', '¿Agua?')).toEqual([]);

    const typedCourse = new FakeCourseCatalog({
      repaso: {
        word(w: string) {
          if (w !== 'agua') return null;
          return { say: [{ forms: ['agua', 'agüita'] }] };
        },
      },
    });
    const review = new CallReview(progress, typedCourse, ['agua']);
    review.prompt('¡Hola! ¿Quieres agua?');
    review.answer({ help: false, reply: 'Quiero agüita' });
    review.prompt('¿Más agua?');
    review.answer({ help: true });
    expect(progress.answers).toEqual([{ word: 'agua', skill: 'ear', ok: true, ms: null }]);
    expect(review.helped).toEqual([]);
  });

  it('runs full live call lifecycle: open, connect, quiet-before-dots, repeat, help, show_picture, goodbye, and summary', async () => {
    const clock = new FakeClock(10_000);
    const session = new FakeCallSession(true);
    const course = new FakeCourseCatalog();
    const progress = new FakeProgressStore();
    progress.seedUnlockedWords(20);
    progress.seedWord('agua', { openForSpeaking: true, dueEar: true });
    progress.seedWord('café', { openForSpeaking: false, earEtapa: 1, dueEar: true });

    let closedCount = 0;
    const controller = new CallController({
      session,
      clock,
      course,
      progress,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
      onClose: () => {
        closedCount += 1;
      },
    });

    controller.open();
    await flushMicrotasks();
    expect(controller.state).toBe('idle');
    expect(controller.dannyLine).toBe('La casa');
    expect(controller.lineMuted).toBe(true);
    expect(controller.pictureWord).toBe('agua');
    expect(controller.pictureShown).toBe(true);

    await controller.start();
    expect(controller.state).toBe('connecting');
    expect(controller.ticking).toBe(true);

    session.emit({ type: 'connected' });
    expect(controller.state).toBe('danny');
    expect(controller.timerText).toBe('00:00');

    session.emit({ type: 'mode', mode: 'speaking' });
    session.emit({ type: 'agentLine', text: '¿Quieres café?' });
    session.emit({ type: 'tool', name: 'show_picture', args: { picture: 'agua' } });
    expect(controller.pictureWord).toBe('agua');

    // Learner's turn: test 8s silent repeat -> sends (ayuda) once without marking Help pressed.
    session.emit({ type: 'mode', mode: 'listening' });
    expect(controller.state).toBe('you');
    clock.advance(CALL_REPEAT_AFTER_MS);
    controller.tick();
    expect(session.sentMessages).toEqual([CALL_TEXTS.sendHelp]);

    // Help button grades due ear word as not ok and sets note.
    controller.help();
    expect(controller.helpPressed).toBe(true);
    expect(controller.helped).toEqual(['café']);
    expect(controller.note).toBe(`${SPANISH.partnerName} will say it again, slowly.`);
    expect(session.sentMessages).toEqual([CALL_TEXTS.sendHelp, CALL_TEXTS.sendHelp]);

    // Simulate speaking loud for 150ms then 600ms quiet -> transitions to proc.
    session.currentInputVolume = 0.5;
    clock.advance(100);
    controller.tick();
    clock.advance(150);
    controller.tick();
    session.currentInputVolume = 0.0;
    clock.advance(600);
    controller.tick();
    expect(controller.state).toBe('proc');

    session.emit({ type: 'heard', text: 'Sí, agua por favor' });
    expect(controller.said).toContain('agua');
    expect(controller.heardLine).toBe('Sí, agua por favor');

    // Learner says goodbye -> sends (fin), then Juan speaks and yields -> ends 400ms later.
    session.emit({ type: 'heard', text: 'adiós' });
    expect(session.sentMessages.at(-1)).toBe(CALL_TEXTS.sendEnd);
    session.emit({ type: 'mode', mode: 'speaking' });
    session.emit({ type: 'mode', mode: 'listening' });
    clock.advance(400);
    controller.tick();

    expect(controller.state).toBe('done');
    expect(controller.why).toBe('fin');
    expect(progress.callDone('casa_main')).toBe(true);
    expect(progress.learningMinutesAdded.length).toBe(1);

    controller.close();
    expect(closedCount).toBe(1);
    controller.dispose();
  });

  it('handles handshake timeout, pre-billing safety cap, and Juan-initiated goodbye + 15s fin cap', async () => {
    // 1. Handshake timeout at 20s
    const clock1 = new FakeClock(0);
    const session1 = new FakeCallSession(true);
    const progress1 = new FakeProgressStore();
    progress1.seedUnlockedWords(20);
    const c1 = new CallController({
      session: session1,
      clock: clock1,
      course: new FakeCourseCatalog(),
      progress: progress1,
      placeId: 'casa',
    });
    c1.open();
    await flushMicrotasks();
    await c1.start();
    clock1.advance(CALL_HANDSHAKE_TIMEOUT_MS);
    c1.tick();
    expect(c1.state).toBe('err');
    expect(c1.errorLine).toBe(CALL_TEXTS.handshakeTimedOut);
    expect(c1.errorBack).toBe(true);
    expect(session1.endCount).toBe(1);
    c1.dispose();

    // 2. Pre-billing safety ceiling: soft 360s sends (fin) + 15s cap, and jumping straight to 420s hits 'max'
    const clock2 = new FakeClock(0);
    const session2 = new FakeCallSession(true);
    const progress2 = new FakeProgressStore();
    progress2.seedUnlockedWords(20);
    const c2 = new CallController({
      session: session2,
      clock: clock2,
      course: new FakeCourseCatalog(),
      progress: progress2,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    c2.open();
    await flushMicrotasks();
    await c2.start();
    session2.emit({ type: 'connected' });
    clock2.advance(360_000);
    c2.tick();
    expect(c2.ending).toBe(true);
    expect(session2.sentMessages).toEqual([CALL_TEXTS.sendEnd]);
    clock2.advance(CALL_FIN_CAP_MS);
    c2.tick();
    expect(c2.state).toBe('done');
    expect(c2.why).toBe('cap');
    c2.dispose();

    const clockMax = new FakeClock(0);
    const sessionMax = new FakeCallSession(true);
    const progressMax = new FakeProgressStore();
    progressMax.seedUnlockedWords(20);
    const cMax = new CallController({
      session: sessionMax,
      clock: clockMax,
      course: new FakeCourseCatalog(),
      progress: progressMax,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cMax.open();
    await flushMicrotasks();
    await cMax.start();
    sessionMax.emit({ type: 'connected' });
    clockMax.advance(420_000);
    cMax.tick();
    expect(cMax.state).toBe('done');
    expect(cMax.why).toBe('max');
    cMax.dispose();

    // 3. Juan says goodbye on his own and finCapMs hits at 15s
    const clock3 = new FakeClock(0);
    const session3 = new FakeCallSession(true);
    const progress3 = new FakeProgressStore();
    progress3.seedUnlockedWords(20);
    const c3 = new CallController({
      session: session3,
      clock: clock3,
      course: new FakeCourseCatalog(),
      progress: progress3,
      placeId: 'casa',
    });
    c3.open();
    await flushMicrotasks();
    await c3.start();
    session3.emit({ type: 'connected' });
    session3.emit({ type: 'agentLine', text: '¡Hasta luego!' });
    expect(c3.ending).toBe(true);
    expect(session3.sentMessages).toEqual([]);
    clock3.advance(CALL_FIN_CAP_MS);
    c3.tick();
    expect(c3.state).toBe('done');
    expect(c3.why).toBe('cap');
    c3.dispose();
  });

  it('handles closeX during live call vs connecting and pageHide + server refusal errors', async () => {
    const clock = new FakeClock(0);
    const session = new FakeCallSession(true);
    session.startError = new CallStartError('dailyLimit', '429');
    const progress = new FakeProgressStore();
    progress.seedUnlockedWords(20);
    const course = new FakeCourseCatalog({
      calls: {
        casa: [
          makeCallBrief({
            id: 'casa_main',
            placeId: 'casa',
            minutes: 2,
            job: 'Talk.',
            opening: 'Hola',
          }),
        ],
      },
    });

    const cErr = new CallController({
      session,
      clock,
      course,
      progress,
      placeId: 'casa',
    });
    cErr.open();
    await flushMicrotasks();
    await cErr.start();
    expect(cErr.state).toBe('err');
    expect(cErr.errorBack).toBe(true);
    expect(cErr.errorLine).toContain(`You've done your calls with ${SPANISH.partnerName} for today`);
    cErr.dispose();

    const sessionLive = new FakeCallSession(true);
    const cLive = new CallController({
      session: sessionLive,
      clock,
      course,
      progress,
      placeId: 'casa',
    });
    cLive.open();
    await flushMicrotasks();
    await cLive.start();
    sessionLive.emit({ type: 'connected' });
    cLive.closeX();
    expect(cLive.state).toBe('done');
    expect(cLive.why).toBe('x');
    cLive.dispose();

    const sessionHide = new FakeCallSession(true);
    const cHide = new CallController({
      session: sessionHide,
      clock,
      course,
      progress,
      placeId: 'casa',
    });
    cHide.open();
    await flushMicrotasks();
    await cHide.start();
    sessionHide.emit({ type: 'connected' });
    clock.advance(10_000);
    cHide.pageHide();
    expect(sessionHide.endCount).toBe(1);
    expect(cHide.getSnapshot().ticking).toBe(false);
    expect(progress.learningMinutesAdded.length).toBeGreaterThan(0);
    cHide.leave();
    cHide.dispose();
  });

  it('pageHide() cancels in-flight story word preload, token fetch, and pending startSession cleanly', async () => {
    // 1. Pre-connect story word preload
    const clock1 = new FakeClock(0);
    const session1 = new FakeCallSession(true);
    const progress1 = new FakeProgressStore();
    progress1.seedUnlockedWords(20);
    let resolveStory!: (value: Readonly<Record<string, unknown>>) => void;
    const slowCourse = new FakeCourseCatalog();
    slowCourse.story = () =>
      new Promise<Readonly<Record<string, unknown>>>((resolve) => {
        resolveStory = resolve;
      });

    const cPreload = new CallController({
      session: session1,
      clock: clock1,
      course: slowCourse,
      progress: progress1,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cPreload.open();
    const startPreload = cPreload.start();
    cPreload.pageHide();
    resolveStory({ id: 's1', place: 'La casa', focus_words: ['hola'] });
    await startPreload;

    expect(session1.startCalls).toHaveLength(0);
    expect(session1.endCount).toBe(0);
    expect(cPreload.state).toBe('idle');
    expect(cPreload.dannyLine).toBe('La casa');
    expect(cPreload.lineMuted).toBe(true);
    expect(cPreload.label).toBe(CALL_TEXTS.startCall);
    await cPreload.start();
    expect(session1.startCalls).toHaveLength(1);
    cPreload.dispose();

    // 2. Token fetch in flight via WebCallSession
    const startedOptions2: ConvOptions[] = [];
    const lib2: ConvLibrary = {
      loaded: true,
      libsampleratePath: 'assets/elevenlabs/libsamplerate.worklet.js',
      load: () => Promise.resolve(true),
      startSession: (opts) => {
        startedOptions2.push(opts);
        return Promise.resolve(new FakeConv());
      },
    };
    let resolveToken!: (token: ReturnType<typeof makeSignedUrlCallToken>) => void;
    const tokenSource2: CallTokenSource = {
      fetchToken: () =>
        new Promise((resolve) => {
          resolveToken = resolve;
        }),
    };
    const webSession2 = new WebCallSession({
      library: lib2,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
      tokenSource: tokenSource2,
    });
    const progress2 = new FakeProgressStore();
    progress2.seedUnlockedWords(20);
    const cToken = new CallController({
      session: webSession2,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: progress2,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cToken.open();
    const startToken = cToken.start();
    await flushMicrotasks();
    cToken.pageHide();
    resolveToken(makeSignedUrlCallToken('wss://relay.example.com/ws?t=1'));
    await startToken;

    expect(startedOptions2).toHaveLength(0);
    expect(cToken.state).toBe('idle');
    cToken.dispose();

    // 3. library.startSession() pending
    const convPending = new FakeConv();
    let resolveConv!: (conv: Conv) => void;
    const lib3: ConvLibrary = {
      loaded: true,
      libsampleratePath: 'assets/elevenlabs/libsamplerate.worklet.js',
      load: () => Promise.resolve(true),
      startSession: () =>
        new Promise<Conv>((resolve) => {
          resolveConv = resolve;
        }),
    };
    const webSession3 = new WebCallSession({
      library: lib3,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
    });
    const progress3 = new FakeProgressStore();
    progress3.seedUnlockedWords(20);
    const cPending = new CallController({
      session: webSession3,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: progress3,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cPending.open();
    const startPending = cPending.start();
    await flushMicrotasks();
    cPending.pageHide();
    resolveConv(convPending);
    await startPending;

    expect(convPending.ended).toBe(1);
    expect(cPending.state).toBe('idle');
    cPending.dispose();
  });

  it('scopes cancellation to owning attempt so late controller A never kills live controller B', async () => {
    const convA = new FakeConv();
    const convB = new FakeConv();
    let resolveA!: (conv: Conv) => void;
    let callNum = 0;
    const optsSeen: ConvOptions[] = [];

    const sharedLib: ConvLibrary = {
      loaded: true,
      libsampleratePath: 'assets/elevenlabs/libsamplerate.worklet.js',
      load: () => Promise.resolve(true),
      startSession: (opts) => {
        callNum += 1;
        optsSeen.push(opts);
        if (callNum === 1) {
          return new Promise<Conv>((resolve) => {
            resolveA = resolve;
          });
        }
        return Promise.resolve(convB);
      },
    };
    const sharedSession = new WebCallSession({
      library: sharedLib,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
    });

    const progress = new FakeProgressStore();
    progress.seedUnlockedWords(20);
    const course = new FakeCourseCatalog();

    const controllerA = new CallController({
      session: sharedSession,
      clock: new FakeClock(0),
      course,
      progress,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    controllerA.open();
    const startA = controllerA.start();
    await flushMicrotasks();
    controllerA.closeX();
    controllerA.dispose();

    const controllerB = new CallController({
      session: sharedSession,
      clock: new FakeClock(1_000),
      course,
      progress,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    controllerB.open();
    await controllerB.start();
    optsSeen[1]?.onConnect(null);
    expect(controllerB.state).toBe('danny');

    // Now resolve A's pending SDK promise late: A's Conv ends once, B's Conv stays alive!
    resolveA(convA);
    await startA;
    await flushMicrotasks();

    expect(convA.ended).toBe(1);
    expect(convB.ended).toBe(0);
    expect(controllerB.state).toBe('danny');
    controllerB.dispose();
  });

  it('prevents same-controller retry race when stale attempt A resolves or rejects late', async () => {
    // 1. Same-controller retry + stale attempt A resolves late
    const convA1 = new FakeConv();
    const convB1 = new FakeConv();
    let resolveA1!: (conv: Conv) => void;
    let call1 = 0;
    const opts1: ConvOptions[] = [];
    const lib1: ConvLibrary = {
      loaded: true,
      libsampleratePath: 'assets/elevenlabs/libsamplerate.worklet.js',
      load: () => Promise.resolve(true),
      startSession: (opts) => {
        call1 += 1;
        opts1.push(opts);
        if (call1 === 1) {
          return new Promise<Conv>((resolve) => {
            resolveA1 = resolve;
          });
        }
        return Promise.resolve(convB1);
      },
    };
    const session1 = new WebCallSession({
      library: lib1,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
    });
    const progress1 = new FakeProgressStore();
    progress1.seedUnlockedWords(20);
    const controller1 = new CallController({
      session: session1,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: progress1,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });

    controller1.open();
    const startA1 = controller1.start();
    await flushMicrotasks();
    controller1.pageHide();
    expect(controller1.state).toBe('idle');

    await controller1.start();
    opts1[1]?.onConnect(null);
    opts1[1]?.onModeChange({ mode: 'speaking' });
    expect(controller1.state).toBe('danny');

    resolveA1(convA1);
    await startA1;
    await flushMicrotasks();

    expect(convA1.ended).toBe(1);
    expect(convB1.ended).toBe(0);
    expect(controller1.state).toBe('danny');
    controller1.help();
    expect(convB1.sent).toEqual([CALL_TEXTS.sendHelp]);

    controller1.dispose();
    expect(convB1.ended).toBe(1);

    // 2. Same-controller retry + stale attempt A rejects late
    const convB2 = new FakeConv();
    let rejectA2!: (error: Error) => void;
    let call2 = 0;
    const opts2: ConvOptions[] = [];
    const lib2: ConvLibrary = {
      loaded: true,
      libsampleratePath: 'assets/elevenlabs/libsamplerate.worklet.js',
      load: () => Promise.resolve(true),
      startSession: (opts) => {
        call2 += 1;
        opts2.push(opts);
        if (call2 === 1) {
          return new Promise<Conv>((_resolve, reject) => {
            rejectA2 = reject;
          });
        }
        return Promise.resolve(convB2);
      },
    };
    const session2 = new WebCallSession({
      library: lib2,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
    });
    const progress2 = new FakeProgressStore();
    progress2.seedUnlockedWords(20);
    const controller2 = new CallController({
      session: session2,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: progress2,
      placeId: 'casa',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });

    controller2.open();
    const startA2 = controller2.start();
    await flushMicrotasks();
    controller2.pageHide();
    expect(controller2.state).toBe('idle');

    await controller2.start();
    opts2[1]?.onConnect(null);
    opts2[1]?.onModeChange({ mode: 'speaking' });
    expect(controller2.state).toBe('danny');

    rejectA2(new Error('network abort from attempt A'));
    await startA2;
    await flushMicrotasks();

    expect(convB2.ended).toBe(0);
    expect(controller2.state).toBe('danny');
    controller2.help();
    expect(convB2.sent).toEqual([CALL_TEXTS.sendHelp]);

    controller2.dispose();
    expect(convB2.ended).toBe(1);
  });

  it('enters err with errorBack=true when open() is called with invalid placeId, invalid callId, or missing calls entitlement (#1920)', () => {
    const course = new FakeCourseCatalog();

    // 1. Missing 'calls' entitlement
    const noCallsEnt = new FakeEntitlements();
    noCallsEnt.setFeatures([]);
    const p1 = new FakeProgressStore();
    p1.seedUnlockedWords(20);
    const cNoEnt = new CallController({
      session: new FakeCallSession(true),
      clock: new FakeClock(0),
      course,
      progress: p1,
      placeId: 'casa',
      entitlements: noCallsEnt,
    });
    cNoEnt.open();
    expect(cNoEnt.state).toBe('err');
    expect(cNoEnt.errorBack).toBe(true);
    expect(cNoEnt.errorLine).toBe(SPEAK_WORDING.callsNotOpenForYou(SPANISH.partnerName));
    cNoEnt.dispose();

    // 2. Invalid placeId
    const p2 = new FakeProgressStore();
    p2.seedUnlockedWords(20);
    const cBadPlace = new CallController({
      session: new FakeCallSession(true),
      clock: new FakeClock(0),
      course,
      progress: p2,
      placeId: 'unknown_place',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cBadPlace.open();
    expect(cBadPlace.state).toBe('err');
    expect(cBadPlace.errorBack).toBe(true);
    expect(cBadPlace.errorLine).toBe(SPEAK_WORDING.callsLaterFor(SPANISH.partnerName));
    cBadPlace.dispose();

    // 3. Invalid callId
    const p3 = new FakeProgressStore();
    p3.seedUnlockedWords(20);
    const cBadCall = new CallController({
      session: new FakeCallSession(true),
      clock: new FakeClock(0),
      course,
      progress: p3,
      placeId: 'casa',
      callId: 'missing_call_id',
      entitlements: ALLOW_ALL_ENTITLEMENTS,
    });
    cBadCall.open();
    expect(cBadCall.state).toBe('err');
    expect(cBadCall.errorBack).toBe(true);
    expect(cBadCall.errorLine).toBe(SPEAK_WORDING.callsLaterFor(SPANISH.partnerName));
    cBadCall.dispose();
  });

  it('sets errorBack=true on microphone denial and pre-connect mic drop (#1920)', async () => {
    // 1. CallStartError('microphone', ...)
    const sMicDenied = new FakeCallSession(true);
    sMicDenied.startError = new CallStartError('microphone', 'PermissionDenied');
    const p1 = new FakeProgressStore();
    p1.seedUnlockedWords(20);
    const cMicDenied = new CallController({
      session: sMicDenied,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: p1,
      placeId: 'casa',
    });
    cMicDenied.open();
    await flushMicrotasks();
    await cMicDenied.start();
    expect(cMicDenied.state).toBe('err');
    expect(cMicDenied.errorLine).toBe(CALL_TEXTS.micOff);
    expect(cMicDenied.errorBack).toBe(true);
    cMicDenied.dispose();

    // 2. Pre-connect mic drop via callError + ended before connected
    const sMicDrop = new FakeCallSession(true);
    const p2 = new FakeProgressStore();
    p2.seedUnlockedWords(20);
    const cMicDrop = new CallController({
      session: sMicDrop,
      clock: new FakeClock(0),
      course: new FakeCourseCatalog(),
      progress: p2,
      placeId: 'casa',
    });
    cMicDrop.open();
    await flushMicrotasks();
    await cMicDrop.start();
    sMicDrop.emit({ type: 'callError', message: 'microphone permission denied' });
    sMicDrop.emit({ type: 'ended', reason: 'error' });
    expect(cMicDrop.state).toBe('err');
    expect(cMicDrop.errorLine).toBe(CALL_TEXTS.micOff);
    expect(cMicDrop.errorBack).toBe(true);
    cMicDrop.dispose();
  });
});
