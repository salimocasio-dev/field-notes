import { makeLanguage } from '@coqui/contracts';
import { describe, expect, it, vi } from 'vitest';
import {
  AudioDiagnosticsController,
  resetSpeechNoteDay,
  runSpeakingDiagnostics,
  SPEECH_NOTE_SETTING,
  SPEECH_NOTE_TEXT,
  speechNote,
  UNAVAILABLE_CALL_SESSION,
  VOICE_TEST_RUN_KEY,
  VoiceTestController,
  voiceHeard,
  type VoiceTestContent,
} from '../src/index.ts';
import { createTestContext, FakeCallSession } from './fakes.ts';

const SAMPLE_VOICE_CONTENT: VoiceTestContent = {
  lines: [
    {
      text: 'Buenos días',
      hint: 'Good morning',
      targets: [
        { word: 'buenos', forms: ['buenos'] },
        { word: 'días', forms: ['días', 'dias'] },
      ],
    },
    {
      text: 'Un café, por favor',
      targets: [{ word: 'café', forms: ['café', 'cafe'] }],
    },
  ],
  labels: {
    listening: 'Escuchando',
    processing: 'Un momento',
    unavailable: 'No disponible',
    again: 'Otra vez',
    mic: 'Micrófono',
    next: 'Siguiente',
    progress: 'Progreso',
  },
};

const ARABIC_LANGUAGE = makeLanguage({
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: 'rtl',
  script: 'Arab',
  partnerName: 'Layla',
  callAgentId: 'agent_ar',
  micWords: {
    ready: 'تحدث',
    listening: 'أستمع',
    thinking: 'لحظة',
    theySpeak: 'استمع',
    right: 'ممتاز',
    notYet: 'مرة أخرى',
  },
  tabNames: {
    library: 'المكتبة',
    words: 'كلمات',
    map: 'الخريطة',
    speak: 'تحدث',
    me: 'أنا',
  },
});

describe('VoiceTestController, speechNote & AudioDiagnostics', () => {
  it('evaluates voiceHeard across Spanish and Arabic RTL text', () => {
    const first = SAMPLE_VOICE_CONTENT.lines[0];
    expect(first).toBeDefined();
    if (first !== undefined) {
      expect(voiceHeard(first, ['buenos dias'])).toBe(true);
      expect(voiceHeard(first, ['buenos'])).toBe(false);
    }

    const arabicLine = {
      text: 'أهلاً وسهلاً',
      targets: [{ word: 'أهلاً', forms: ['أهلا', 'اهلا'] }],
    };
    expect(voiceHeard(arabicLine, ['اهلا بك'], ARABIC_LANGUAGE)).toBe(true);
  });

  it('drives VoiceTestController through speechEnd -> proc, saves runs, and handles unavailable short-circuit', async () => {
    const ctx = createTestContext();
    const controller = new VoiceTestController({
      speech: ctx.host.speechListener,
      clock: ctx.host.clock,
      content: SAMPLE_VOICE_CONTENT,
      store: ctx.host.keyValueStore,
      language: ctx.courseCatalog.language,
    });

    await controller.start();
    expect(controller.state).toBe('ready');

    ctx.host.speechListener.outcomes.push('pending');
    const micPromise = controller.onMic();
    expect(controller.state).toBe('listen');
    const turn = ctx.host.speechListener.calls[0];
    expect(turn).toBeDefined();
    turn?.endSpeech();
    await Promise.resolve();
    expect(controller.state).toBe('proc');

    turn?.finish({
      alternatives: ['buenos días'],
      error: null,
      msToSound: 120,
      confidence: 0.9,
    });
    await micPromise;

    expect(controller.state).toBe('done');
    expect(controller.right).toBe(1);
    controller.onNext();
    expect(controller.state).toBe('ready');

    ctx.host.speechListener.outcomes.push({
      alternatives: [],
      error: 'not-allowed',
      msToSound: null,
      confidence: null,
    });
    await controller.onMic();
    expect(controller.state).toBe('end');
    expect(controller.unavailable).toBe('not-allowed');

    const saved = ctx.host.keyValueStore.read(VOICE_TEST_RUN_KEY);
    expect(saved).not.toBeNull();
    expect(saved).toContain('"right":1');
    controller.dispose();

    // Immediate unavailable when speech.available() is false
    const ctxUnavail = createTestContext();
    ctxUnavail.host.speechListener.isAvailable = false;
    const cUnavail = new VoiceTestController({
      speech: ctxUnavail.host.speechListener,
      clock: ctxUnavail.host.clock,
      content: SAMPLE_VOICE_CONTENT,
      store: ctxUnavail.host.keyValueStore,
    });
    await cUnavail.start();
    expect(cUnavail.state).toBe('end');
    expect(cUnavail.unavailable).toBe('unavailable');
    cUnavail.dispose();
  });

  it('cancels active SpeechTurn on VoiceTestController.dispose() and ignores late results', async () => {
    const ctx = createTestContext();
    const controller = new VoiceTestController({
      speech: ctx.host.speechListener,
      clock: ctx.host.clock,
      content: SAMPLE_VOICE_CONTENT,
      store: ctx.host.keyValueStore,
      language: ctx.courseCatalog.language,
    });

    await controller.start();
    expect(controller.state).toBe('ready');

    ctx.host.speechListener.outcomes.push('pending');
    const micPromise = controller.onMic();
    expect(controller.state).toBe('listen');
    const turn = ctx.host.speechListener.calls[0];
    expect(turn).toBeDefined();
    if (turn === undefined) return;
    const cancelSpy = vi.spyOn(turn, 'cancel');

    controller.dispose();
    expect(cancelSpy).toHaveBeenCalledTimes(1);
    await expect(turn.result).resolves.toMatchObject({ error: 'aborted' });

    turn.finish({
      alternatives: ['buenos días'],
      error: null,
      msToSound: 100,
      confidence: 0.9,
    });
    await micPromise;
    expect(controller.right).toBe(0);
  });

  it('shows speechNote at most once per UTC day', async () => {
    resetSpeechNoteDay();
    const ctx = createTestContext();
    ctx.host.clock.set(Date.UTC(2026, 11, 17, 10, 0, 0));
    ctx.host.speechListener.isAvailable = false;

    const first = await speechNote({
      speech: ctx.host.speechListener,
      progress: ctx.progressStore,
      clock: ctx.host.clock,
    });
    expect(first).toBe(SPEECH_NOTE_TEXT);
    expect(ctx.progressStore.setting(SPEECH_NOTE_SETTING)).toBe('2026-12-17');

    // Same day within session stays visible, after reset returns null for same day
    const sameSession = await speechNote({
      speech: ctx.host.speechListener,
      progress: ctx.progressStore,
      clock: ctx.host.clock,
    });
    expect(sameSession).toBe(SPEECH_NOTE_TEXT);

    resetSpeechNoteDay();
    const reloadedSameDay = await speechNote({
      speech: ctx.host.speechListener,
      progress: ctx.progressStore,
      clock: ctx.host.clock,
    });
    expect(reloadedSameDay).toBeNull();

    // Next UTC day shows again
    ctx.host.clock.set(Date.UTC(2026, 11, 18, 0, 5, 0));
    const nextDay = await speechNote({
      speech: ctx.host.speechListener,
      progress: ctx.progressStore,
      clock: ctx.host.clock,
    });
    expect(nextDay).toBe(SPEECH_NOTE_TEXT);
  });

  it('runs AudioDiagnostics with zero ElevenLabs calls on mobile and web', async () => {
    const mobileCtx = createTestContext({
      callsAllowed: false,
      isWeb: false,
      isIos: true,
    });
    mobileCtx.host.phoneVoice.supportedLocales.add('es-US');
    const mobileSession = new FakeCallSession(false);

    const mobileReport = await runSpeakingDiagnostics({
      clock: mobileCtx.host.clock,
      appInfo: mobileCtx.appInfo,
      language: mobileCtx.courseCatalog.language,
      entitlements: mobileCtx.entitlements,
      speechListener: mobileCtx.host.speechListener,
      phoneVoice: mobileCtx.host.phoneVoice,
      clipPlayer: mobileCtx.host.clipPlayer,
      callSession: mobileSession,
      host: { testClipId: 'clip_1' },
    });

    expect(mobileReport.platform).toBe('ios');
    expect(mobileReport.callsAllowed).toBe(false);
    expect(mobileReport.callSessionAvailable).toBe(false);
    expect(mobileReport.callUnavailableReason).toBe('mobile_disabled');
    expect(mobileReport.phoneVoiceAvailable).toBe(true);
    expect(mobileReport.clipCheckPassed).toBe(true);
    expect(mobileSession.startCalls).toHaveLength(0);

    const webCtx = createTestContext({ callsAllowed: true, isWeb: true });
    const controller = new AudioDiagnosticsController({
      clock: webCtx.host.clock,
      appInfo: webCtx.appInfo,
      language: webCtx.courseCatalog.language,
      entitlements: webCtx.entitlements,
      speechListener: webCtx.host.speechListener,
      phoneVoice: webCtx.host.phoneVoice,
      clipPlayer: webCtx.host.clipPlayer,
      callSession: UNAVAILABLE_CALL_SESSION,
      host: {
        runAudioTorture: () =>
          Promise.resolve({
            cycles: 20,
            leakedMicTracks: 0,
            permissionPrompts: 1,
            maxRecoveryMs: 120,
            staleDropped: 0,
            failures: [],
          }),
      },
    });

    const report = await controller.run(true);
    expect(controller.state).toBe('ready');
    expect(report?.callUnavailableReason).toBe('session_unavailable');
    expect(report?.tortureReport?.cycles).toBe(20);
    expect(report?.tortureReport?.failures).toEqual([]);
  });
});
