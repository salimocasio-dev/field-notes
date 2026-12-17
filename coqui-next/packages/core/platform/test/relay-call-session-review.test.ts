// Regression tests for the review of the relay call session: each one is a probe of the review,
// written as the reviewer ran it. The finding number is in the test's name.
import { CallStartError, type CallEvent } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  CallAudioLoadError,
  createCallTokenSource,
  createRelayCallSession,
  createWebCallAudioEngine,
} from '../src/index';
import { drive } from './audio-fakes';
import {
  APP_CHECK,
  brief,
  CREDENTIAL,
  expectFailure,
  live,
  setup,
  step,
  TICKET,
  toSocket,
  type Env,
} from './relay-call-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const gate = () => {
  let release: () => void = () => undefined;
  const promise = new Promise<void>((resolve) => {
    release = resolve;
  });
  return { promise, release };
};

const types = (events: readonly CallEvent[]) => events.map((event) => event.type);

describe('1. a start that replaces a call', () => {
  it('is ended by a hang-up during the wait for the old call: nothing connects', async () => {
    const env = setup();
    env.fail.stopHangs = true;
    const first = await live(env);
    env.fail.stopHangs = false;
    const second = env.session.start(brief, {});
    await step(10);
    // the old call's end was announced at once, while it was still the current call
    expect(types(env.events)).toEqual(['connected', 'ended']);
    const ending = env.session.end();
    await step(3000);
    await ending;
    await second;
    expect(env.sockets).toHaveLength(1);
    expect(env.log.filter((entry) => entry === 'mic')).toHaveLength(1);
    expect(types(env.events)).toEqual(['connected', 'ended']);
    expect(first.socket.types).toEqual(['auth', 'end']);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('2. cancelling what is still pending', () => {
  it('an immediate end() never asks for the microphone', async () => {
    const env = setup();
    await step();
    const result = env.session.start(brief, {});
    const ending = env.session.end();
    await step(3000);
    await Promise.all([result, ending]);
    expect(env.h.media.constraints).toEqual([]);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.log).toEqual(['mic']);
  });

  it('a permission answer after the hang-up leaves the audio idle in playback within 1 s', async () => {
    const env = setup();
    env.h.media.delayMs = 1500;
    await step();
    const result = env.session.start(brief, {});
    await step(100);
    expect(env.h.media.constraints).toHaveLength(1);
    const ending = env.session.end();
    await step(1000);
    await Promise.all([result, ending]);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.h.session.modes.at(-1)).toBe('playback');
    // the answer comes late: the microphone it opened is stopped at once
    await step(1500);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.h.session.modes.at(-1)).toBe('playback');
    expect(await drive(env.h.coordinator.clips.play('c1'))).toBe(true);
  });

  it('every pending request is given an abort signal that the hang-up fires', async () => {
    const env = setup();
    const engineGate = gate();
    env.gates.engine = engineGate.promise;
    await step();
    const result = env.session.start(brief, {});
    await step(200);
    expect(env.signals.length).toBeGreaterThan(0);
    expect(env.signals.every((signal) => !signal.aborted)).toBe(true);
    const ending = env.session.end();
    expect(env.signals.every((signal) => signal.aborted)).toBe(true);
    await step(2000);
    await Promise.all([result, ending]);
    engineGate.release();
    await step(2000);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.runs.every((run) => run.stops === 1)).toBe(true);
  });

  it('a stalled engine start has its context closed after the hang-up', async () => {
    const closed = { count: 0 };
    const context = {
      currentTime: 0,
      state: 'running',
      destination: {},
      audioWorklet: { addModule: () => new Promise<void>(() => undefined) },
      resume: () => Promise.resolve(),
      close: () => {
        closed.count++;
        return Promise.resolve();
      },
    };
    const env = setup();
    const real = createWebCallAudioEngine({
      appBase: 'https://app.test/',
      makeContext: () => context as unknown as AudioContext,
    });
    const session = createRelayCallSession({
      tokenUrl: 'https://calls.test/v1/call-token',
      tokenSource: { fetchToken: () => Promise.reject(new Error('never')) },
      credentials: { credential: () => Promise.resolve(CREDENTIAL) },
      appCheck: { limitedUseToken: () => Promise.resolve(APP_CHECK) },
      audio: env.h.coordinator.call,
      engine: real,
    });
    await step();
    const result = session.start(brief, {});
    await step(5000);
    expect(closed.count).toBe(0);
    const ending = session.end();
    await step(2000);
    await Promise.all([result, ending]);
    expect(closed.count).toBe(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('3. audio that cannot be captured', () => {
  function noResamplerSession(onToken: () => void) {
    const env = setup();
    const context = {
      currentTime: 0,
      state: 'running',
      destination: {},
      closed: 0,
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
      audioWorklet: { addModule: () => Promise.resolve() },
      resume: () => Promise.resolve(),
      close() {
        this.closed++;
        return Promise.resolve();
      },
      createMediaStreamSource: () => ({ connect: () => undefined, disconnect: () => undefined }),
      createGain: () => ({ connect: () => undefined, disconnect: () => undefined, gain: {} }),
    };
    const engine = createWebCallAudioEngine({
      appBase: 'https://app.test/',
      makeContext: () => context as unknown as AudioContext,
      makeWorkletNode: () => {
        const node = {
          port: { onmessage: null as ((event: { data: unknown }) => void) | null },
          connect: () => undefined,
          disconnect: () => undefined,
        };
        queueMicrotask(() => node.port.onmessage?.({ data: { error: 'no-resampler' } }));
        return node as unknown as AudioWorkletNode;
      },
    });
    const session = createRelayCallSession({
      tokenUrl: 'https://calls.test/v1/call-token',
      tokenSource: {
        fetchToken: () => {
          onToken();
          return Promise.reject(new Error('never'));
        },
      },
      credentials: { credential: () => Promise.resolve(CREDENTIAL) },
      appCheck: { limitedUseToken: () => Promise.resolve(APP_CHECK) },
      audio: env.h.coordinator.call,
      engine,
    });
    return { env, session, context };
  }

  it('a no-resampler error before ready: no ticket is asked for, start rejects library', async () => {
    let asked = 0;
    const { env, session, context } = noResamplerSession(() => asked++);
    await step();
    await expectFailure('library', 'The call audio did not load.', drive(session.start(brief, {})));
    expect(asked).toBe(0);
    expect(context.closed).toBe(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it('a fatal capture error while starting is failed', async () => {
    const env = setup();
    const tokenGate = gate();
    env.gates.token = tokenGate.promise;
    await step();
    const result = env.session.start(brief, {});
    await step(200);
    env.fatals[0]?.();
    await expectFailure('failed', 'The call could not connect.', drive(result));
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });

  it('a fatal capture error while live ends the call with an end frame', async () => {
    const env = setup();
    const { socket } = await live(env);
    env.fatals[0]?.();
    await step(100);
    expect(socket.types).toEqual(['auth', 'end']);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'error' });
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('4. a terminal ended frame', () => {
  it('ends the call at once, whenever the socket closes', async () => {
    const env = setup();
    const { socket } = await live(env);
    socket.server({ type: 'ended', reason: 'completed' });
    // the close is delayed: what the server sends in the meantime is ignored
    socket.server({ type: 'audio', pcm: btoa('\u0001\u0000') });
    socket.server({ type: 'agent_line', text: 'too late' });
    env.chunks[0]?.(Int16Array.from([1, 2]));
    await step(100);
    expect(env.events).toEqual([{ type: 'connected' }, { type: 'ended', reason: 'completed' }]);
    expect(socket.types).toEqual(['auth']);
    expect(env.runs[0]?.played).toEqual([]);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(socket.closes).toEqual([[1000, 'done']]);
    await step(1500);
    socket.server({ type: 'agent_line', text: 'much too late' });
    socket.doClose(1000);
    expect(env.events).toHaveLength(2);
  });
});

describe('5. ownership before the socket', () => {
  it('an App Check token that arrives after the hang-up opens no socket', async () => {
    const env = setup();
    const appCheck = gate();
    env.gates.appCheck = appCheck.promise;
    await step();
    const result = env.session.start(brief, {});
    await step(200);
    expect(env.log).toContain('appcheck');
    const ending = env.session.end();
    appCheck.release();
    await step(12_000);
    await Promise.all([result, ending]);
    expect(env.sockets).toHaveLength(0);
    expect(env.log).not.toContain('socket');
  });

  it.each([0, 1, 2, 3, 4, 5, 6, 7, 8])('a hang-up %i microtasks after the answer leaves no socket open', async (ticks) => {
    const env = setup();
    const appCheck = gate();
    env.gates.appCheck = appCheck.promise;
    await step();
    const result = env.session.start(brief, {});
    await step(200);
    appCheck.release();
    for (let i = 0; i < ticks; i++) await Promise.resolve();
    const ending = env.session.end();
    await step(12_000);
    await Promise.all([result, ending]);
    for (const socket of env.sockets) expect(socket.closes.length).toBeGreaterThan(0);
    expect(env.events).toEqual([]);
  });
});

describe('6. listeners that call back in', () => {
  it('an ended listener that calls end() sees exactly one ended', async () => {
    const env = setup();
    const seen: CallEvent[] = [];
    env.session.events.subscribe((event) => {
      seen.push(event);
      if (event.type === 'ended') void env.session.end();
    });
    await live(env);
    const ending = env.session.end();
    await step(100);
    await ending;
    expect(seen.filter((event) => event.type === 'ended')).toHaveLength(1);
    expect(env.events.filter((event) => event.type === 'ended')).toHaveLength(1);
  });

  it('a connected listener that hangs up: later listeners never see connected after ended', async () => {
    const env = setup();
    env.session.events.subscribe((event) => {
      if (event.type === 'connected') void env.session.end();
    });
    const later: CallEvent[] = [];
    env.session.events.subscribe((event) => later.push(event));
    const { socket } = await toSocket(env);
    socket.doOpen();
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await step(2000);
    const ended = later.findIndex((event) => event.type === 'ended');
    const connected = later.findIndex((event) => event.type === 'connected');
    expect(ended).toBeGreaterThanOrEqual(0);
    expect(connected === -1 || connected < ended).toBe(true);
    expect(later.filter((event) => event.type === 'ended')).toHaveLength(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('7. only our own call server', () => {
  it('a provider token address is refused when the session is made', () => {
    const env = setup();
    expect(() =>
      createRelayCallSession({
        tokenUrl: 'https://api.elevenlabs.io/v1/call-token',
        tokenSource: { fetchToken: () => Promise.reject(new Error('never')) },
        credentials: { credential: () => Promise.resolve(CREDENTIAL) },
        appCheck: { limitedUseToken: () => Promise.resolve(APP_CHECK) },
        audio: env.h.coordinator.call,
        engine: { start: () => Promise.reject(new Error('never')) },
      }),
    ).toThrow(TypeError);
  });

  it('a socket on another host than the token address is refused before any credential is sent', async () => {
    const env = setup();
    env.tokenUrlOverride.value = `wss://evil.test/v1/call/ws?ticket=${TICKET}`;
    await step();
    await expectFailure('failed', 'The call could not connect.', drive(env.session.start(brief, {})));
    expect(env.log).not.toContain('appcheck');
    expect(env.sockets).toHaveLength(0);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });

  it('the provider is refused whatever the token source says, trailing dot included', async () => {
    for (const host of ['api.elevenlabs.io.', 'api.elevenlabs.io', 'calls.test.evil.test']) {
      const env = setup();
      env.tokenUrlOverride.value = `wss://${host}/v1/call/ws?ticket=${TICKET}`;
      await step();
      await expectFailure(
        'failed',
        'The call could not connect.',
        drive(env.session.start(brief, {})),
      );
      expect(env.sockets).toHaveLength(0);
    }
  });

  it('the same host with a trailing dot is the call server', async () => {
    const env = setup();
    env.tokenUrlOverride.value = `wss://Calls.Test./v1/call/ws?ticket=${TICKET}`;
    await live(env);
    expect(env.sockets).toHaveLength(1);
  });
});

describe('8. cancellation through the ticket request', () => {
  it('an App Check token that arrives after the hang-up sends no POST', async () => {
    const appCheck = gate();
    const posts: string[] = [];
    const tokenSource = createCallTokenSource({
      tokenUrl: 'https://calls.test/v1/call-token',
      language: 'es',
      credentials: { credential: () => Promise.resolve(CREDENTIAL) },
      appCheck: {
        limitedUseToken: async () => {
          await appCheck.promise;
          return APP_CHECK;
        },
      },
      fetch: ((url: string) => {
        posts.push(url);
        return Promise.reject(new Error('no network'));
      }) as unknown as typeof fetch,
    });
    const env = setup({ tokenSource });
    await step();
    const result = env.session.start(brief, {});
    await step(200);
    const ending = env.session.end();
    appCheck.release();
    await step(12_000);
    await Promise.all([result, ending]);
    expect(posts).toEqual([]);
    expect(env.sockets).toHaveLength(0);
  });
});

describe('9. only a deliberate cancellation is silent', () => {
  it('a synchronous throw from the engine is library', async () => {
    const env = setup();
    env.fail.engineSync = true;
    await step();
    await expectFailure(
      'library',
      'The call audio did not load.',
      drive(env.session.start(brief, {})),
    );
    expect(env.log).not.toContain('token');
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });

  it.each([
    ['dailyLimit', 'No calls left today.'],
    ['authRequired', 'Sign-in is needed for calls.'],
    ['serviceBusy', 'Calls are busy right now.'],
    ['failed', 'The call could not start.'],
  ] as const)('a %s from a foreign token source gets the fixed text', async (kind, message) => {
    const env = setup();
    env.fail.token = new CallStartError(kind, `server says ${TICKET} ${CREDENTIAL}`);
    await step();
    await expectFailure(kind, message, drive(env.session.start(brief, {})));
  });

  it('an unexpected error in a step is failed, not silence', async () => {
    const env = setup({ credential: () => Promise.reject(new TypeError(CREDENTIAL)) });
    await step();
    await expectFailure(
      'authRequired',
      'Sign-in is needed for calls.',
      drive(env.session.start(brief, {})),
    );
  });
});

describe('the audio engine rejection kind', () => {
  it('a CallAudioLoadError from the engine is library', async () => {
    const env: Env = setup();
    env.fail.engine = true;
    await step();
    await expectFailure(
      'library',
      'The call audio did not load.',
      drive(env.session.start(brief, {})),
    );
    expect(new CallAudioLoadError().message).toBe('The call audio did not load.');
  });
});
