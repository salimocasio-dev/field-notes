import { makeCallBrief } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  CallStartError,
  LIBSAMPLERATE_WORKLET_ASSET,
  makeConversationCallToken,
  makeSignedUrlCallToken,
  mapConvStartError,
  UNAVAILABLE_CALL_SESSION,
  WebCallSession,
  type CallEvent,
  type CallTokenSource,
  type Conv,
  type ConvLibrary,
} from '../src/index.ts';
import { FakeConv, FakeConvLibrary } from './fakes.ts';

const BRIEF = makeCallBrief({
  id: 'casa_main',
  placeId: 'casa',
  minutes: 5,
  job: 'Offer a drink.',
  opening: '¡Hola!',
});

describe('WebCallSession & call contracts', () => {
  it('enforces UNAVAILABLE_CALL_SESSION and mobile callsAllowed=false without loading SDK', async () => {
    expect(UNAVAILABLE_CALL_SESSION.available).toBe(false);
    await expect(UNAVAILABLE_CALL_SESSION.start(BRIEF, {})).rejects.toMatchObject({
      kind: 'unavailable',
      name: 'NotAvailable',
    });

    const library = new FakeConvLibrary();
    const session = new WebCallSession({
      library,
      callsAllowed: false,
      isWeb: false,
    });
    expect(session.available).toBe(false);
    expect(library.loadCalls).toBe(0);

    await expect(session.start(BRIEF, {})).rejects.toMatchObject({
      kind: 'unavailable',
      name: 'NotAvailable',
    });
    expect(library.loadCalls).toBe(0);
    expect(library.startedOptions).toHaveLength(0);
  });

  it('rejects unlisted origins before loading SDK or calling startSession', async () => {
    const library = new FakeConvLibrary();
    const session = new WebCallSession({
      library,
      callsAllowed: true,
      isWeb: true,
      enforceOriginLock: true,
      origin: 'https://untrusted.example.com',
    });

    await expect(session.start(BRIEF, {})).rejects.toMatchObject({
      kind: 'authRequired',
      name: 'AuthRequiredError',
    });
    expect(library.loadCalls).toBe(0);
    expect(library.startedOptions).toHaveLength(0);
  });

  it('uses tokenSource without agentId, dynamicVariables, or conversation_config_override', async () => {
    const library = new FakeConvLibrary();
    let fetchedArgs: { readonly wordsOpen?: readonly string[]; readonly wordsHeard?: readonly string[] } | undefined;
    const tokenSource: CallTokenSource = {
      fetchToken(_brief, options) {
        fetchedArgs = options;
        return Promise.resolve(
          makeSignedUrlCallToken('wss://relay.example.com/v1/call/ws?ticket=abc', {
            maxDurationSeconds: 420,
          }),
        );
      },
    };

    const events: CallEvent[] = [];
    let beforeCalls = 0;
    let afterCalls = 0;

    const session = new WebCallSession({
      library,
      callsAllowed: true,
      isWeb: true,
      enforceOriginLock: true,
      origin: 'https://salimocasio-dev.github.io',
      tokenSource,
      beforeStart: () => {
        beforeCalls += 1;
      },
      afterCall: () => {
        afterCalls += 1;
      },
    });
    session.events.subscribe((event) => {
      events.push(event);
    });

    expect(session.available).toBe(true);
    await session.start(BRIEF, {
      words_open: 'hola, agua, hola',
      words_heard: 'café',
    });

    expect(beforeCalls).toBe(1);
    expect(afterCalls).toBe(0);
    expect(fetchedArgs).toEqual({
      wordsOpen: ['hola', 'agua'],
      wordsHeard: ['café'],
    });

    const opts = library.lastOptions;
    expect(opts).not.toBeNull();
    expect(opts?.signedUrl).toBe('wss://relay.example.com/v1/call/ws?ticket=abc');
    expect(opts?.connectionType).toBe('websocket');
    expect(opts?.libsampleratePath).toBe(LIBSAMPLERATE_WORKLET_ASSET);
    expect(opts?.agentId).toBeUndefined();
    expect(opts?.dynamicVariables).toBeUndefined();
    expect(Reflect.get(opts ?? {}, 'conversation_config_override')).toBeUndefined();

    opts?.onConnect(null);
    opts?.onModeChange({ mode: 'speaking' });
    opts?.onMessage({ role: 'assistant', message: '¡Hola!' });
    opts?.onMessage({ source: 'user', text: 'hola' });
    const toolResult = opts?.clientTools['show_picture']?.({ picture: 'agua' });
    expect(toolResult).toBe('shown');
    opts?.onError({ message: 'minor warning' });
    opts?.onDisconnect({ reason: 'agent' });

    expect(events).toEqual([
      { type: 'connected' },
      { type: 'mode', mode: 'speaking' },
      { type: 'agentLine', text: '¡Hola!' },
      { type: 'heard', text: 'hola' },
      { type: 'tool', name: 'show_picture', args: { picture: 'agua' } },
      { type: 'callError', message: 'minor warning' },
      { type: 'ended', reason: 'agent' },
    ]);
    expect(afterCalls).toBe(1);

    await session.end();
    expect(afterCalls).toBe(1);
  });

  it('fails closed by default on missing or unlisted web origins before preloading SDK or fetching tokens', async () => {
    const library = new FakeConvLibrary();
    let beforeCalls = 0;
    let tokenFetches = 0;
    const tokenSource: CallTokenSource = {
      fetchToken() {
        tokenFetches += 1;
        return Promise.resolve(makeConversationCallToken('tok_unexpected'));
      },
    };

    const missingOrigin = new WebCallSession({
      library,
      callsAllowed: true,
      isWeb: true,
      origin: null,
      tokenSource,
      beforeStart: () => {
        beforeCalls += 1;
      },
    });
    expect(missingOrigin.available).toBe(false);
    expect(library.loadCalls).toBe(0);
    await expect(missingOrigin.start(BRIEF, {})).rejects.toMatchObject({
      kind: 'authRequired',
      name: 'AuthRequiredError',
    });

    const unlistedOrigin = new WebCallSession({
      library,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://untrusted.example.com',
      tokenSource,
      beforeStart: () => {
        beforeCalls += 1;
      },
    });
    expect(unlistedOrigin.available).toBe(false);
    expect(library.loadCalls).toBe(0);
    await expect(unlistedOrigin.start(BRIEF, {})).rejects.toMatchObject({
      kind: 'authRequired',
      name: 'AuthRequiredError',
    });

    expect(beforeCalls).toBe(0);
    expect(tokenFetches).toBe(0);
    expect(library.loadCalls).toBe(0);
    expect(library.startedOptions).toHaveLength(0);
  });

  it('passes 6 dynamicVariables in legacy web mode and maps mic errors', async () => {
    const library = new FakeConvLibrary();
    const session = new WebCallSession({
      library,
      callsAllowed: true,
      isWeb: true,
      origin: 'https://salimocasio-dev.github.io',
    });

    await session.start(BRIEF, {
      place: 'La casa',
      words_open: 'hola, agua',
      words_heard: 'café',
      conversation_config_override: 'forbidden',
    });

    const opts = library.lastOptions;
    expect(opts?.agentId).toBe(BRIEF.agentId);
    expect(opts?.connectionType).toBe('websocket');
    expect(opts?.dynamicVariables).toEqual({
      place: 'La casa',
      job: 'Offer a drink.',
      words_open: 'hola, agua',
      words_heard: 'café',
      minutes: '5',
      opening: '¡Hola!',
    });
    expect(opts?.dynamicVariables?.['conversation_config_override']).toBeUndefined();

    const micErr = mapConvStartError('NotAllowedError', 'Permission denied');
    expect(micErr.kind).toBe('microphone');
    expect(micErr.name).toBe('NotAllowedError');

    const failLibrary = new FakeConvLibrary();
    let afterCount = 0;
    failLibrary.startError = new Error('NotAllowedError: microphone denied');
    const failingSession = new WebCallSession({
      library: failLibrary,
      callsAllowed: true,
      origin: 'https://salimocasio-dev.github.io',
      afterCall: () => {
        afterCount += 1;
      },
    });
    await expect(failingSession.start(BRIEF, {})).rejects.toBeInstanceOf(CallStartError);
    expect(afterCount).toBe(1);
  });

  it('cancels a late startSession answer if end() ran while calling', async () => {
    const library = new FakeConvLibrary();
    let resolveConv!: (conv: Conv) => void;
    library.startDeferred = new Promise<Conv>((resolve) => {
      resolveConv = resolve;
    });

    let afterCalls = 0;
    const session = new WebCallSession({
      library,
      callsAllowed: true,
      origin: 'https://salimocasio-dev.github.io',
      afterCall: () => {
        afterCalls += 1;
      },
    });

    const starting = session.start(BRIEF, {});
    await Promise.resolve();
    await session.end();
    expect(afterCalls).toBe(1);

    resolveConv(library.conv);
    await starting;
    expect(library.conv.ended).toBe(1);
  });

  it('supersedes overlapping active or pending WebCallSession.start() calls without orphans', async () => {
    const conv1 = new FakeConv();
    const conv2 = new FakeConv();
    let callNum = 0;
    const activeLib: ConvLibrary = {
      loaded: true,
      libsampleratePath: LIBSAMPLERATE_WORKLET_ASSET,
      load: () => Promise.resolve(true),
      startSession: () => {
        callNum += 1;
        return Promise.resolve(callNum === 1 ? conv1 : conv2);
      },
    };
    const activeSession = new WebCallSession({
      library: activeLib,
      callsAllowed: true,
      origin: 'https://salimocasio-dev.github.io',
    });

    await activeSession.start(BRIEF, {});
    expect(conv1.ended).toBe(0);
    await activeSession.start(BRIEF, {});
    expect(conv1.ended).toBe(1);
    expect(conv2.ended).toBe(0);
    await activeSession.end();
    expect(conv1.ended).toBe(1);
    expect(conv2.ended).toBe(1);

    const pendingConv1 = new FakeConv();
    const liveConv2 = new FakeConv();
    let resolveFirst!: (conv: Conv) => void;
    let pendingCallNum = 0;
    const pendingLib: ConvLibrary = {
      loaded: true,
      libsampleratePath: LIBSAMPLERATE_WORKLET_ASSET,
      load: () => Promise.resolve(true),
      startSession: () => {
        pendingCallNum += 1;
        if (pendingCallNum === 1) {
          return new Promise<Conv>((resolve) => {
            resolveFirst = resolve;
          });
        }
        return Promise.resolve(liveConv2);
      },
    };
    const pendingSession = new WebCallSession({
      library: pendingLib,
      callsAllowed: true,
      origin: 'https://salimocasio-dev.github.io',
    });

    const firstStart = pendingSession.start(BRIEF, {});
    await Promise.resolve();
    await pendingSession.start(BRIEF, {});
    resolveFirst(pendingConv1);
    await firstStart;

    expect(pendingConv1.ended).toBe(1);
    expect(liveConv2.ended).toBe(0);
    await pendingSession.end();
    expect(liveConv2.ended).toBe(1);
  });

  it('validates CallToken constructors strictly', () => {
    expect(() => makeSignedUrlCallToken('   ')).toThrow(TypeError);
    expect(() =>
      makeSignedUrlCallToken('wss://example.com', { connectionType: 'webrtc' }),
    ).toThrow(TypeError);
    const rtc = makeConversationCallToken('tok_123');
    expect(rtc.conversationToken).toBe('tok_123');
    expect(rtc.signedUrl).toBeNull();
    expect(rtc.connectionType).toBe('webrtc');
  });
});
