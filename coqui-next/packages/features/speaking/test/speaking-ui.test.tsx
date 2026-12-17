import { readFileSync } from 'node:fs';
import path from 'node:path';
import { makeLanguage, SPANISH } from '@coqui/contracts';
import { NocheRoot } from '@coqui/ui';
import { CoquiProvider } from '@coqui/wiring';
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { StrictMode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  AudioDiagnosticsPanel,
  CALL_TEXTS,
  CallScreen,
  CallStartError,
  createSpeakingModule,
  HablarTab,
  requestCallLaunch,
  SpeakingProvider,
  VoiceTestScreen,
  type VoiceTestContent,
} from '../src/index.ts';
import { createTestContext, FakeCourseCatalog } from './fakes.ts';

const VOICE_CONTENT: VoiceTestContent = {
  lines: [
    { text: 'Hola', hint: 'Hello', targets: [{ word: 'hola', forms: ['hola'] }] },
    { text: 'Gracias', hint: 'Thanks', targets: [{ word: 'gracias', forms: ['gracias'] }] },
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

const ARABIC = makeLanguage({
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

describe('Speaking UI components & module', () => {
  it('renders locked gate under 20 words and navigates to Town', () => {
    const ctx = createTestContext();
    ctx.progressStore.seedUnlockedWords(5);

    render(
      <NocheRoot>
        <CoquiProvider services={ctx.services}>
          <SpeakingProvider options={ctx.speakingOptions}>
            <HablarTab />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );

    expect(screen.getByTestId('speak-next-call-card')).toBeInTheDocument();
    expect(screen.getByTestId('speaking-progress')).toBeInTheDocument();
    expect(screen.getByText('5 of 20')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: 'Play in the Town' }));
    expect(ctx.navigator.routes).toEqual([{ type: 'tabRoute', tab: 'map' }]);
  });

  it('renders safe unavailable-call state on mobile (callsAllowed=false) with no call button or See plans upsell', () => {
    const ctx = createTestContext({
      callsAllowed: false,
      isWeb: false,
      isIos: true,
    });
    ctx.progressStore.seedUnlockedWords(20);
    ctx.entitlements.setFeatures([]);

    render(
      <NocheRoot>
        <CoquiProvider services={ctx.services}>
          <SpeakingProvider options={ctx.speakingOptions}>
            <HablarTab showDiagnostics />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );

    expect(screen.getByTestId('speak-coming-soon')).toHaveTextContent(
      `Calls with ${SPANISH.partnerName} open later.`,
    );
    expect(screen.queryByTestId('speak-call-disc')).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'See plans' })).not.toBeInTheDocument();
    expect(screen.getByTestId('speaking-diagnostics')).toBeInTheDocument();
    expect(ctx.callSession.startCalls).toHaveLength(0);
  });

  it('renders See plans, Go to Repaso, live Call Juan launch, voice test entry, and Arabic RTL', async () => {
    // 1. Entitlement missing on web -> See plans
    const ctxPlans = createTestContext({ callsAllowed: true });
    ctxPlans.progressStore.seedUnlockedWords(20);
    ctxPlans.entitlements.setFeatures([]);
    const { unmount: unmountPlans } = render(
      <NocheRoot>
        <CoquiProvider services={ctxPlans.services}>
          <SpeakingProvider options={ctxPlans.speakingOptions}>
            <HablarTab />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'See plans' }));
    expect(ctxPlans.navigator.routes).toEqual([{ type: 'plansRoute' }]);
    unmountPlans();

    // 2. Zero minutes -> Go to Repaso
    const ctxEmpty = createTestContext({ callsAllowed: true });
    ctxEmpty.progressStore.seedUnlockedWords(20);
    ctxEmpty.entitlements.minutesAllowance = 0;
    const { unmount: unmountEmpty } = render(
      <NocheRoot>
        <CoquiProvider services={ctxEmpty.services}>
          <SpeakingProvider options={ctxEmpty.speakingOptions}>
            <HablarTab />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );
    fireEvent.click(screen.getByRole('button', { name: 'Go to Repaso' }));
    expect(ctxEmpty.navigator.routes).toEqual([{ type: 'reviewRoute', practice: false }]);
    unmountEmpty();

    // 3. Live ready + Arabic RTL + review words + voice test entry
    const rtlCourse = new FakeCourseCatalog({ language: ARABIC });
    const ctxLive = createTestContext({
      callsAllowed: true,
      courseCatalog: rtlCourse,
      speakingOptions: {
        voiceTest: VOICE_CONTENT,
        voiceTestEntry: 'Voice check',
      },
    });
    ctxLive.progressStore.seedUnlockedWords(20);
    ctxLive.progressStore.seedWord('agua', { openForSpeaking: true, dueMouth: true });

    render(
      <NocheRoot dir="rtl">
        <CoquiProvider services={ctxLive.services}>
          <SpeakingProvider options={ctxLive.speakingOptions}>
            <HablarTab />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );

    expect(screen.getByTestId('minutes-pill')).toHaveTextContent('15 min left');
    await waitFor(() => {
      expect(screen.getByText('agua')).toBeInTheDocument();
    });

    fireEvent.click(screen.getByRole('button', { name: 'Voice check' }));
    expect(ctxLive.navigator.routes).toContainEqual({ type: 'voiceTestRoute' });

    const callAction = screen.getByTestId('speak-call-disc');
    expect(callAction).toHaveAccessibleName('Call Layla');
    fireEvent.click(callAction);
    expect(ctxLive.navigator.routes).toContainEqual({
      type: 'callRoute',
      placeId: 'casa',
      callId: null,
    });
  });

  it('renders CallScreen safely when callsAllowed=false and runs live call UI + server refusal error UI', async () => {
    // 1. Mobile callsAllowed=false guard on CallScreen
    const mobileCtx = createTestContext({ callsAllowed: false, isWeb: false, isAndroid: true });
    const { unmount: unmountMobile } = render(
      <NocheRoot>
        <CoquiProvider services={mobileCtx.services}>
          <SpeakingProvider options={mobileCtx.speakingOptions}>
            <CallScreen placeId="casa" />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );
    expect(screen.getByTestId('call-screen')).toBeInTheDocument();
    expect(screen.getByTestId('speak-coming-soon')).toHaveTextContent(
      `Calls with ${SPANISH.partnerName} open later.`,
    );
    expect(mobileCtx.callSession.startCalls).toHaveLength(0);
    fireEvent.click(within(screen.getByTestId('call-error-back')).getByRole('button'));
    expect(mobileCtx.navigator.backs).toBe(1);
    unmountMobile();

    // 2. Live call flow in CallScreen
    const liveCtx = createTestContext({ callsAllowed: true });
    liveCtx.progressStore.seedUnlockedWords(20);
    liveCtx.progressStore.seedWord('agua', { openForSpeaking: true, dueEar: true });

    const { unmount: unmountLive } = render(
      <NocheRoot>
        <CoquiProvider services={liveCtx.services}>
          <SpeakingProvider options={liveCtx.speakingOptions}>
            <CallScreen placeId="casa" />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );

    const micStage = screen.getByTestId('call-mic-stage');
    await act(async () => {
      fireEvent.click(within(micStage).getByRole('button'));
      await Promise.resolve();
    });

    act(() => {
      liveCtx.callSession.emit({ type: 'connected' });
      liveCtx.callSession.emit({ type: 'mode', mode: 'speaking' });
      liveCtx.callSession.emit({ type: 'agentLine', text: '¿Quieres agua?' });
      liveCtx.callSession.emit({ type: 'mode', mode: 'listening' });
    });

    fireEvent.click(screen.getByRole('button', { name: CALL_TEXTS.help }));
    expect(liveCtx.callSession.sentMessages).toContain(CALL_TEXTS.sendHelp);

    act(() => {
      liveCtx.callSession.emit({ type: 'heard', text: 'agua' });
      liveCtx.callSession.emit({ type: 'ended', reason: 'user' });
    });

    expect(screen.getByText(CALL_TEXTS.done)).toBeInTheDocument();
    expect(screen.getByText('Coming back soon')).toBeInTheDocument();
    expect(screen.getAllByText('agua')).toHaveLength(2);
    fireEvent.click(within(screen.getByTestId('call-end-back')).getByRole('button'));
    expect(liveCtx.navigator.backs).toBe(1);
    unmountLive();

    // 3. Server refusal error state shows calm back button
    const errCtx = createTestContext({ callsAllowed: true });
    errCtx.progressStore.seedUnlockedWords(20);
    errCtx.callSession.startError = new CallStartError('serviceBusy', '503');
    render(
      <NocheRoot>
        <CoquiProvider services={errCtx.services}>
          <SpeakingProvider options={errCtx.speakingOptions}>
            <CallScreen placeId="casa" />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    expect(screen.getByText(`${SPANISH.partnerName} is busy right now. Try again later.`)).toBeInTheDocument();
    expect(screen.getByTestId('call-error-back')).toBeInTheDocument();
  });

  it('renders VoiceTestScreen through lines, feedback, end summary, and retry', async () => {
    const ctx = createTestContext();
    ctx.host.speechListener.outcomes.push(
      { alternatives: ['hola'], error: null, msToSound: 100, confidence: 0.9 },
      { alternatives: ['adiós'], error: null, msToSound: 120, confidence: 0.4 },
    );

    render(
      <NocheRoot>
        <CoquiProvider services={ctx.services}>
          <SpeakingProvider options={ctx.speakingOptions}>
            <VoiceTestScreen content={VOICE_CONTENT} />
          </SpeakingProvider>
        </CoquiProvider>
      </NocheRoot>,
    );

    await waitFor(() => {
      expect(screen.getByText('1 / 2')).toBeInTheDocument();
    });

    fireEvent.click(within(screen.getByTestId('voice-test-close')).getByRole('button'));
    expect(ctx.navigator.backs).toBe(1);

    await act(async () => {
      fireEvent.click(within(screen.getByTestId('voice-test-mic')).getByRole('button'));
      await Promise.resolve();
    });

    fireEvent.click(within(screen.getByTestId('voice-test-next')).getByRole('button'));
    expect(screen.getByText('2 / 2')).toBeInTheDocument();

    await act(async () => {
      fireEvent.click(within(screen.getByTestId('voice-test-mic')).getByRole('button'));
      await Promise.resolve();
    });

    fireEvent.click(within(screen.getByTestId('voice-test-next')).getByRole('button'));
    expect(screen.getByText('Heard right: 1 of 2')).toBeInTheDocument();
    expect(screen.getByTestId('voice-test-again')).toBeInTheDocument();
    fireEvent.click(within(screen.getByTestId('voice-test-close')).getByRole('button'));
    expect(ctx.navigator.backs).toBe(2);
  });

  it('exposes createSpeakingModule owning speak tab, callRoute, and optional voiceTestRoute', async () => {
    const withoutVoice = createSpeakingModule();
    expect(withoutVoice.id).toBe('speak');
    expect(withoutVoice.owns({ type: 'tabRoute', tab: 'speak' })).toBe(true);
    expect(withoutVoice.owns({ type: 'tabRoute', tab: 'map' })).toBe(false);
    expect(withoutVoice.owns({ type: 'callRoute', placeId: 'casa', callId: null })).toBe(true);
    expect(withoutVoice.owns({ type: 'voiceTestRoute' })).toBe(false);

    const ctx = createTestContext({ callsAllowed: false });
    const withVoice = createSpeakingModule({
      ...ctx.speakingOptions,
      voiceTest: VOICE_CONTENT,
    });
    expect(withVoice.owns({ type: 'voiceTestRoute' })).toBe(true);

    const { Screen } = await withVoice.load();
    render(
      <NocheRoot>
        <CoquiProvider services={ctx.services}>
          <Screen route={{ type: 'tabRoute', tab: 'speak' }} />
        </CoquiProvider>
      </NocheRoot>,
    );
    expect(screen.getByTestId('speak-next-call-card')).toBeInTheDocument();
  });

  it('survives React StrictMode in CallScreen (manual & requestCallLaunch) and VoiceTestScreen', async () => {
    // 1. CallScreen manual start + Close X under StrictMode
    const manualCtx = createTestContext({ callsAllowed: true });
    manualCtx.progressStore.seedUnlockedWords(20);
    const { unmount: unmountManual } = render(
      <StrictMode>
        <NocheRoot>
          <CoquiProvider services={manualCtx.services}>
            <SpeakingProvider options={manualCtx.speakingOptions}>
              <CallScreen placeId="casa" />
            </SpeakingProvider>
          </CoquiProvider>
        </NocheRoot>
      </StrictMode>,
    );

    await waitFor(() => {
      expect(within(screen.getByTestId('call-mic-stage')).getByRole('button')).toBeEnabled();
    });
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    expect(manualCtx.callSession.startCalls).toHaveLength(1);
    fireEvent.click(within(screen.getByTestId('call-close')).getByRole('button'));
    expect(manualCtx.navigator.backs).toBe(1);
    unmountManual();

    // 2. CallScreen + requestCallLaunch auto-starts session.start exactly once under StrictMode
    const autoCtx = createTestContext({ callsAllowed: true });
    autoCtx.progressStore.seedUnlockedWords(20);
    requestCallLaunch(
      autoCtx.callSession,
      autoCtx.navigator,
      autoCtx.host.clock,
      autoCtx.progressStore,
      { type: 'callRoute', placeId: 'casa', callId: null },
    );
    const { unmount: unmountAuto } = render(
      <StrictMode>
        <NocheRoot>
          <CoquiProvider services={autoCtx.services}>
            <SpeakingProvider options={autoCtx.speakingOptions}>
              <CallScreen placeId="casa" />
            </SpeakingProvider>
          </CoquiProvider>
        </NocheRoot>
      </StrictMode>,
    );

    await waitFor(() => {
      expect(autoCtx.callSession.startCalls).toHaveLength(1);
    });
    expect(autoCtx.callSession.endCount).toBe(0);
    unmountAuto();

    // 3. VoiceTestScreen under StrictMode reaches ready and completes a voice turn
    const voiceCtx = createTestContext();
    voiceCtx.host.speechListener.outcomes.push({
      alternatives: ['hola'],
      error: null,
      msToSound: 90,
      confidence: 0.95,
    });
    render(
      <StrictMode>
        <NocheRoot>
          <CoquiProvider services={voiceCtx.services}>
            <SpeakingProvider options={voiceCtx.speakingOptions}>
              <VoiceTestScreen content={VOICE_CONTENT} />
            </SpeakingProvider>
          </CoquiProvider>
        </NocheRoot>
      </StrictMode>,
    );

    await waitFor(() => {
      expect(within(screen.getByTestId('voice-test-mic')).getByRole('button')).toBeEnabled();
    });
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('voice-test-mic')).getByRole('button'));
      await Promise.resolve();
    });
    expect(screen.getByTestId('voice-test-next')).toBeInTheDocument();
  });

  it('shows Failed instead of Ready in AudioDiagnosticsPanel when clipCheckPassed is false', async () => {
    const ctx = createTestContext({ callsAllowed: false, isWeb: true });
    ctx.host.clipPlayer.muted = false;
    ctx.host.clipPlayer.play = () => Promise.resolve(false);

    render(
      <NocheRoot>
        <AudioDiagnosticsPanel
          diagnosticsOptions={{
            clock: ctx.host.clock,
            appInfo: ctx.appInfo,
            language: ctx.courseCatalog.language,
            entitlements: ctx.entitlements,
            speechListener: ctx.host.speechListener,
            phoneVoice: ctx.host.phoneVoice,
            clipPlayer: ctx.host.clipPlayer,
            callSession: ctx.callSession,
          }}
          host={{ testClipId: 'clip_fail' }}
        />
      </NocheRoot>,
    );

    await waitFor(() => {
      expect(screen.getByText('Failed')).toBeInTheDocument();
    });
  });
});

const PHONE_PATH_START = 'M22 16.92';
const ARROW_PATH = 'M5 12h14M13 6l6 6-6 6';

function pathsOf(element: Element): string[] {
  return Array.from(element.querySelectorAll('path')).map((path) => path.getAttribute('d') ?? '');
}

function mountHablar(ctx: ReturnType<typeof createTestContext>) {
  return render(
    <NocheRoot>
      <CoquiProvider services={ctx.services}>
        <SpeakingProvider options={ctx.speakingOptions}>
          <HablarTab />
        </SpeakingProvider>
      </CoquiProvider>
    </NocheRoot>,
  );
}

function mountCall(ctx: ReturnType<typeof createTestContext>) {
  return render(
    <NocheRoot>
      <CoquiProvider services={ctx.services}>
        <SpeakingProvider options={ctx.speakingOptions}>
          <CallScreen placeId="casa" />
        </SpeakingProvider>
      </CoquiProvider>
    </NocheRoot>,
  );
}

describe('Speak and call visual parity (#1789)', () => {
  it('draws a leading phone on the call action and a trailing arrow on every other action', () => {
    const locked = createTestContext();
    locked.progressStore.seedUnlockedWords(5);
    const { unmount } = mountHablar(locked);
    const town = screen.getByRole('button', { name: 'Play in the Town' });
    expect(pathsOf(town)).toEqual([ARROW_PATH]);
    expect(town.lastElementChild?.getAttribute('data-mirror')).toBe('true');
    expect(town.firstElementChild?.tagName.toLowerCase()).toBe('span');
    unmount();

    const live = createTestContext({ callsAllowed: true });
    live.progressStore.seedUnlockedWords(20);
    live.progressStore.seedWord('agua', { openForSpeaking: true, dueMouth: true });
    mountHablar(live);
    const call = screen.getByTestId('speak-call-disc');
    expect(pathsOf(call).map((d) => d.slice(0, PHONE_PATH_START.length))).toEqual([PHONE_PATH_START]);
    expect(call.firstElementChild?.tagName.toLowerCase()).toBe('svg');
    expect(call.lastElementChild?.tagName.toLowerCase()).toBe('span');
    expect(call.querySelector('[data-mirror]')).toBeNull();
    expect(document.querySelectorAll('.coqui-speak-action-button')).toHaveLength(1);
  });

  it('keeps the locked gate, its count and its progress inside the fill area', () => {
    const ctx = createTestContext();
    ctx.progressStore.seedUnlockedWords(12);
    mountHablar(ctx);
    const fill = screen.getByTestId('speak-fill');
    expect(fill).toHaveAttribute('data-open', 'false');
    expect(within(fill).getByTestId('speak-next-call-card')).toBeInTheDocument();
    expect(within(fill).getByText('12 of 20')).toBeInTheDocument();
    expect(within(fill).getByTestId('speaking-progress')).toHaveStyle({ inlineSize: '60%' });
    expect(within(fill).getByText('words you can say')).toBeInTheDocument();
    expect(screen.queryByTestId('minutes-pill')).not.toBeInTheDocument();
  });

  it('marks the minutes pill low at five minutes or fewer', () => {
    const low = createTestContext({ callsAllowed: true });
    low.progressStore.seedUnlockedWords(20);
    low.entitlements.minutesAllowance = 3;
    const { unmount } = mountHablar(low);
    expect(screen.getByTestId('minutes-pill')).toHaveAttribute('data-low', 'true');
    expect(screen.getByTestId('minutes-pill')).toHaveTextContent('3 min left');
    unmount();

    const plenty = createTestContext({ callsAllowed: true });
    plenty.progressStore.seedUnlockedWords(20);
    mountHablar(plenty);
    expect(screen.getByTestId('minutes-pill')).toHaveAttribute('data-low', 'false');
  });

  it('shows the open dashboard with an empty fill spacer and the review word row', async () => {
    const ctx = createTestContext({ callsAllowed: true });
    ctx.progressStore.seedUnlockedWords(20);
    ctx.progressStore.seedWord('agua', { openForSpeaking: true, dueMouth: true });
    mountHablar(ctx);
    expect(screen.getByTestId('speak-fill')).toHaveAttribute('data-open', 'true');
    expect(screen.getByTestId('speak-fill')).toBeEmptyDOMElement();
    await waitFor(() => {
      expect(screen.getByText('agua')).toBeInTheDocument();
    });
    expect(screen.getByText('agua').closest('.coqui-speak-word-row')).toHaveAttribute(
      'data-more',
      'false',
    );
  });

  it('renders the live call without a timer, picture chip or help note, with Help held back until connected', async () => {
    const ctx = createTestContext({ callsAllowed: true });
    ctx.progressStore.seedUnlockedWords(20);
    ctx.progressStore.seedWord('agua', { openForSpeaking: true, dueEar: true });
    const { container } = mountCall(ctx);

    const help = screen.getByTestId('call-help');
    expect(help).toHaveAttribute('data-visible', 'false');
    expect(within(help).getByRole('button', { hidden: true })).toBeDisabled();

    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      ctx.callSession.emit({ type: 'connected' });
      ctx.callSession.emit({ type: 'mode', mode: 'speaking' });
      ctx.callSession.emit({ type: 'agentLine', text: '¿Quieres agua?' });
      ctx.callSession.emit({ type: 'mode', mode: 'listening' });
    });

    expect(screen.getByText('¿Quieres agua?')).toBeInTheDocument();
    expect(screen.getByTestId('call-help')).toHaveAttribute('data-visible', 'true');
    expect(within(screen.getByTestId('call-help')).getByRole('button')).toBeEnabled();
    expect(screen.queryByTestId('call-picture')).not.toBeInTheDocument();
    expect(container.querySelector('.coqui-call-timer')).toBeNull();
    expect(container.querySelector('.coqui-call-note')).toBeNull();
    expect(container.querySelector('.coqui-call-picture')).toBeNull();
    expect(screen.getByTestId('call-close')).toBeInTheDocument();
  });

  it('keeps the heard line in place and restarts the rise when a new line arrives', async () => {
    const ctx = createTestContext({ callsAllowed: true });
    ctx.progressStore.seedUnlockedWords(20);
    const { container } = mountCall(ctx);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      ctx.callSession.emit({ type: 'connected' });
      ctx.callSession.emit({ type: 'agentLine', text: 'Hola' });
    });
    const rises = () => Array.from(container.querySelectorAll('.coqui-call-rise'));
    expect(rises()).toHaveLength(2);
    const first = rises()[0];
    expect(first).toHaveAttribute('data-rise', 'true');
    expect(rises()[1]).toHaveAttribute('data-rise', 'false');
    act(() => {
      ctx.callSession.emit({ type: 'agentLine', text: 'Adiós' });
    });
    expect(rises()[0]).not.toBe(first);
    expect(rises()[0]).toHaveTextContent('Adiós');
  });

  it('marks the call shell when the service asks for reduced motion', () => {
    const ctx = createTestContext({
      callsAllowed: true,
      speakingOptions: { reduceMotion: true },
    });
    ctx.progressStore.seedUnlockedWords(20);
    mountCall(ctx);
    expect(screen.getByTestId('call-screen')).toHaveAttribute('data-reduce', 'true');
  });

  it('lists said and Coming back soon words as lesson chips on the done summary', async () => {
    const ctx = createTestContext({ callsAllowed: true });
    ctx.progressStore.seedUnlockedWords(20);
    ctx.progressStore.seedWord('agua', { openForSpeaking: true, dueEar: true });
    const { container } = mountCall(ctx);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      ctx.callSession.emit({ type: 'connected' });
      ctx.callSession.emit({ type: 'agentLine', text: '¿Quieres agua?' });
      ctx.callSession.emit({ type: 'mode', mode: 'listening' });
    });
    fireEvent.click(screen.getByRole('button', { name: CALL_TEXTS.help }));
    act(() => {
      ctx.callSession.emit({ type: 'heard', text: 'agua' });
      ctx.callSession.emit({ type: 'ended', reason: 'user' });
    });
    expect(screen.getByText(CALL_TEXTS.done)).toBeInTheDocument();
    expect(screen.getByText('Coming back soon')).toBeInTheDocument();
    const groups = container.querySelectorAll('.coqui-call-words');
    expect(groups).toHaveLength(2);
    for (const group of groups) {
      expect(group.querySelector('[data-lesson="true"]')).not.toBeNull();
    }
    expect(within(screen.getByTestId('call-end-back')).getByRole('button')).toBeInTheDocument();
  });

  it('never shows the name Danny, only the course partner name', async () => {
    const locked = createTestContext();
    locked.progressStore.seedUnlockedWords(5);
    const lockedView = mountHablar(locked);
    expect(document.body).not.toHaveTextContent(/danny/i);
    lockedView.unmount();

    const live = createTestContext({ callsAllowed: true });
    live.progressStore.seedUnlockedWords(20);
    live.progressStore.seedWord('agua', { openForSpeaking: true, dueMouth: true });
    const tab = mountHablar(live);
    expect(screen.getByRole('button', { name: `Call ${SPANISH.partnerName}` })).toBeInTheDocument();
    expect(document.body).not.toHaveTextContent(/danny/i);
    tab.unmount();

    const call = createTestContext({ callsAllowed: true });
    call.progressStore.seedUnlockedWords(20);
    mountCall(call);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      call.callSession.emit({ type: 'connected' });
      call.callSession.emit({ type: 'agentLine', text: 'Hola' });
    });
    expect(document.body).not.toHaveTextContent(/danny/i);
    expect(screen.getByTestId('call-screen')).toHaveAccessibleName(
      CALL_TEXTS.callPartner(SPANISH.partnerName),
    );
  });
});

function mockReducedMotionMedia(reduced: boolean): () => void {
  const original = Object.getOwnPropertyDescriptor(window, 'matchMedia');
  const matchMedia = vi.fn((query: string): MediaQueryList =>
    ({
      matches: query === '(prefers-reduced-motion: reduce)' ? reduced : false,
      media: query,
      onchange: null,
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(() => false),
    }) as unknown as MediaQueryList,
  );
  Object.defineProperty(window, 'matchMedia', {
    configurable: true,
    writable: true,
    value: matchMedia,
  });
  return () => {
    if (original !== undefined) {
      Object.defineProperty(window, 'matchMedia', original);
    } else {
      Reflect.deleteProperty(window, 'matchMedia');
    }
  };
}

function readSpeakingCss(): string {
  return readFileSync(path.resolve(import.meta.dirname, '../src/speaking.css'), 'utf8');
}

describe('Speak and call follow-ups (#1798)', () => {
  let restoreMatchMedia: (() => void) | null = null;

  afterEach(() => {
    restoreMatchMedia?.();
    restoreMatchMedia = null;
  });

  it('propagates service reduceMotion separately from OS reduced-motion on HablarTab and CallScreen', async () => {
    // OS motion allowed (matches: false) + service reduceMotion: true
    restoreMatchMedia = mockReducedMotionMedia(false);

    const tabReduced = createTestContext({ speakingOptions: { reduceMotion: true } });
    tabReduced.progressStore.seedUnlockedWords(5);
    const { container: tabReducedContainer, unmount: unmountTabReduced } = mountHablar(tabReduced);
    expect(tabReducedContainer.querySelector('.coqui-speak-shell')).toHaveAttribute('data-reduce', 'true');
    unmountTabReduced();

    const tabNormal = createTestContext({ speakingOptions: { reduceMotion: false } });
    tabNormal.progressStore.seedUnlockedWords(5);
    const { container: tabNormalContainer, unmount: unmountTabNormal } = mountHablar(tabNormal);
    expect(tabNormalContainer.querySelector('.coqui-speak-shell')).toHaveAttribute('data-reduce', 'false');
    unmountTabNormal();

    // CallScreen connecting (thinking) & live (danny / listening) with service reduceMotion: true
    const callReduced = createTestContext({
      callsAllowed: true,
      speakingOptions: { reduceMotion: true },
    });
    callReduced.progressStore.seedUnlockedWords(20);
    callReduced.callSession.startDeferred = new Promise<void>(() => {});
    const { container: callReducedContainer, unmount: unmountCallReduced } = mountCall(callReduced);

    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    // Connecting -> thinking state
    expect(screen.getByTestId('call-screen')).toHaveAttribute('data-reduce', 'true');
    expect(screen.getByTestId('call-mic-stage')).toHaveAttribute('data-reduce', 'true');
    expect(callReducedContainer.querySelector('.noche-mic')).toHaveAttribute('data-state', 'thinking');
    unmountCallReduced();

    // Live speaking (danny) & listening states keep level = 0 on mic bars
    const liveReduced = createTestContext({
      callsAllowed: true,
      speakingOptions: { reduceMotion: true },
    });
    liveReduced.progressStore.seedUnlockedWords(20);
    const { container: liveReducedContainer, unmount: unmountLiveReduced } = mountCall(liveReduced);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      liveReduced.callSession.emit({ type: 'connected' });
      liveReduced.callSession.emit({ type: 'mode', mode: 'speaking' });
    });
    expect(screen.getByTestId('call-screen')).toHaveAttribute('data-reduce', 'true');
    expect(screen.getByTestId('call-mic-stage')).toHaveAttribute('data-reduce', 'true');
    expect(liveReducedContainer.querySelector('.noche-mic')).toHaveAttribute('data-state', 'theySpeak');
    const speakingBars = Array.from(liveReducedContainer.querySelectorAll<HTMLElement>('.noche-mic__bar'));
    expect(speakingBars.length).toBeGreaterThan(0);
    for (const bar of speakingBars) {
      expect(bar.style.getPropertyValue('--bar-lo')).toBe('8px');
      expect(bar.style.getPropertyValue('--bar-delay')).toBe('0ms');
    }

    act(() => {
      liveReduced.callSession.emit({ type: 'mode', mode: 'listening' });
    });
    expect(liveReducedContainer.querySelector('.noche-mic')).toHaveAttribute('data-state', 'listening');
    const listeningBars = Array.from(liveReducedContainer.querySelectorAll<HTMLElement>('.noche-mic__bar'));
    expect(listeningBars.length).toBeGreaterThan(0);
    for (const bar of listeningBars) {
      expect(bar.style.getPropertyValue('--bar-lo')).toBe('8px');
      expect(bar.style.getPropertyValue('--bar-delay')).toBe('0ms');
    }
    unmountLiveReduced();

    // Contrast: OS reduced-motion (matches: true) with service reduceMotion: false
    restoreMatchMedia();
    restoreMatchMedia = mockReducedMotionMedia(true);
    const osReduced = createTestContext({
      callsAllowed: true,
      speakingOptions: { reduceMotion: false },
    });
    osReduced.progressStore.seedUnlockedWords(20);
    const { container: osContainer } = mountCall(osReduced);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      osReduced.callSession.emit({ type: 'connected' });
      osReduced.callSession.emit({ type: 'mode', mode: 'speaking' });
    });
    expect(screen.getByTestId('call-screen')).toHaveAttribute('data-reduce', 'false');
    expect(screen.getByTestId('call-mic-stage')).toHaveAttribute('data-reduce', 'true');
    for (const bar of osContainer.querySelectorAll<HTMLElement>('.noche-mic__bar')) {
      expect(bar.style.getPropertyValue('--bar-lo')).toBe('8px');
    }
  });

  it('scopes reduced-motion transitions and NocheMic animation suppression in speaking.css', () => {
    const css = readSpeakingCss();
    expect(css).toContain('.coqui-speak-shell[data-reduce="false"] .coqui-speak-gate__fill');
    expect(css).not.toMatch(/@media\s*\(prefers-reduced-motion:\s*no-preference\)\s*\{\s*\.coqui-speak-gate__fill/);
    expect(css).toContain('.coqui-call-shell[data-reduce="false"] .coqui-call-help');
    expect(css).toContain('.coqui-call-shell[data-reduce="true"] .noche-mic__bar');
    expect(css).toContain('.coqui-call-shell[data-reduce="true"] .noche-mic__dot');
    expect(css).toContain('.coqui-call-mic-stage[data-reduce="true"] .noche-mic__bar');
    expect(css).toContain('.coqui-call-mic-stage[data-reduce="true"] .noche-mic__dot');
    expect(css).toContain('animation: none;');
  });

  it('exposes a named Call region landmark and Close call button across call states', async () => {
    // 1. Unavailable state (callsAllowed: false)
    const unavailCtx = createTestContext({ callsAllowed: false });
    const { unmount: unmountUnavail } = mountCall(unavailCtx);
    expect(screen.getByRole('region', { name: 'Call Juan' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: CALL_TEXTS.closeCall })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Close story' })).not.toBeInTheDocument();
    unmountUnavail();

    // 2. Live -> Done states (Spanish: Call Juan)
    const liveCtx = createTestContext({ callsAllowed: true });
    liveCtx.progressStore.seedUnlockedWords(20);
    const { unmount: unmountLive } = mountCall(liveCtx);
    expect(screen.getByRole('region', { name: 'Call Juan' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: CALL_TEXTS.closeCall })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Close story' })).not.toBeInTheDocument();

    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    act(() => {
      liveCtx.callSession.emit({ type: 'connected' });
      liveCtx.callSession.emit({ type: 'ended', reason: 'user' });
    });
    expect(screen.getByRole('region', { name: 'Call Juan' })).toBeInTheDocument();
    unmountLive();

    // 3. Error state
    const errCtx = createTestContext({ callsAllowed: true });
    errCtx.progressStore.seedUnlockedWords(20);
    errCtx.callSession.startError = new CallStartError('serviceBusy', '503');
    const { unmount: unmountErr } = mountCall(errCtx);
    await act(async () => {
      fireEvent.click(within(screen.getByTestId('call-mic-stage')).getByRole('button'));
      await Promise.resolve();
    });
    expect(screen.getByRole('region', { name: 'Call Juan' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: CALL_TEXTS.closeCall })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Close story' })).not.toBeInTheDocument();
    unmountErr();

    // 4. Arabic RTL (Call Layla)
    const arCtx = createTestContext({
      callsAllowed: true,
      courseCatalog: new FakeCourseCatalog({ language: ARABIC }),
    });
    arCtx.progressStore.seedUnlockedWords(20);
    mountCall(arCtx);
    const arRegion = screen.getByRole('region', { name: 'Call Layla' });
    expect(arRegion).toBeInTheDocument();
    expect(arRegion).toHaveAttribute('dir', 'rtl');
  });

  it('enforces call layout height constraints and top-aligned error CSS invariants', () => {
    const css = readSpeakingCss();
    expect(css).toMatch(/\.coqui-call-screen\s*\{[^}]*block-size:\s*100dvh;[^}]*overflow:\s*hidden;/s);
    expect(css).not.toMatch(/\.coqui-call-shell\s*\{[^}]*min-block-size:\s*100dvh;/s);
    expect(css).toMatch(/\.coqui-call-error\s*\{[^}]*justify-content:\s*flex-start;/s);
  });
});
