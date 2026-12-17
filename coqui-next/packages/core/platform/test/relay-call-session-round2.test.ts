// Regression tests for the second review of the relay call session. Each is the probe of the
// review. The finding number is in the name.
import { CallStartError } from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createWebCallAudioEngine } from '../src/index';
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

// The real engine over a fake audio context and worklet node.
function realEngine(
  options: {
    posts?: unknown[];
    resume?: Promise<void>;
    hangModules?: boolean;
    hangClose?: boolean;
  } = {},
) {
  const node = {
    port: { onmessage: null as ((event: { data: unknown }) => void) | null },
    onprocessorerror: null as (() => void) | null,
    connect: () => undefined,
    disconnect: () => undefined,
  };
  const context = {
    currentTime: 0,
    state: 'running',
    destination: {},
    closed: 0,
    addEventListener: () => undefined,
    removeEventListener: () => undefined,
    audioWorklet: {
      addModule: () => (options.hangModules === true ? new Promise<void>(() => undefined) : Promise.resolve()),
    },
    resume: () => options.resume ?? Promise.resolve(),
    close() {
      this.closed++;
      return options.hangClose === true ? new Promise<void>(() => undefined) : Promise.resolve();
    },
    createMediaStreamSource: () => ({ connect: () => undefined, disconnect: () => undefined }),
    createGain: () => ({ connect: () => undefined, disconnect: () => undefined, gain: {} }),
  };
  const engine = createWebCallAudioEngine({
    appBase: 'https://app.test/',
    makeContext: () => context as unknown as AudioContext,
    makeWorkletNode: () => {
      queueMicrotask(() => {
        for (const data of options.posts ?? [{ ready: true }]) node.port.onmessage?.({ data });
      });
      return node as unknown as AudioWorkletNode;
    },
  });
  return { engine, context, node };
}

describe('1. a replacement that is started or ended from the old ended event', () => {
  it('a listener that calls end() ends the replacement: it never connects', async () => {
    const env = setup();
    await live(env);
    env.session.events.subscribe((event) => {
      if (event.type === 'ended') void env.session.end();
    });
    const second = env.session.start(brief, {});
    await step(3000);
    await second;
    expect(env.sockets).toHaveLength(1);
    expect(env.log.filter((entry) => entry === 'mic')).toHaveLength(1);
    expect(env.events.filter((event) => event.type === 'connected')).toHaveLength(1);
    expect(env.events.filter((event) => event.type === 'ended')).toHaveLength(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });

  it('a listener that calls start() replaces the replacement the same way', async () => {
    const env = setup();
    await live(env);
    const nested: Promise<void>[] = [];
    env.session.events.subscribe((event) => {
      if (event.type === 'ended' && nested.length === 0) nested.push(env.session.start(brief, {}));
    });
    const second = env.session.start(brief, {});
    await step(500);
    // the second start was replaced before it asked for anything
    expect(env.log.filter((entry) => entry === 'mic')).toHaveLength(2);
    env.sockets[1]?.doOpen();
    env.sockets[1]?.server({ type: 'ready', maxDurationSeconds: 60 });
    await step(10);
    await Promise.all([second, ...nested]);
    expect(env.sockets).toHaveLength(2);
    expect(env.events.filter((event) => event.type === 'connected')).toHaveLength(2);
    expect(env.h.coordinator.state).toBe('call');
  });
});

describe('3. a capture error at any time', () => {
  it('ready and then no-resampler while resume is pending: no ticket, library', async () => {
    const resume = gate();
    const { engine, node } = realEngine({
      posts: [],
      resume: resume.promise,
    });
    const env = setup({ engine });
    await step();
    const result = env.session.start(brief, {});
    const settled = expectFailure('library', 'The call audio did not load.', result);
    await step(200);
    node.port.onmessage?.({ data: { ready: true } });
    node.port.onmessage?.({ data: { error: 'no-resampler' } });
    resume.release();
    await step(2000);
    await settled;
    expect(env.log).not.toContain('token');
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it('a processor error while live ends the call', async () => {
    const { engine, node } = realEngine();
    const env = setup({ engine });
    const { socket } = await live(env);
    node.onprocessorerror?.();
    await step(100);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'error' });
    expect(socket.types).toEqual(['auth', 'end']);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('4. a microphone track that is lost', () => {
  it('ended during the engine start: no ticket, start rejects', async () => {
    const env = setup();
    const engineGate = gate();
    env.gates.engine = engineGate.promise;
    await step();
    const result = env.session.start(brief, {});
    const settled = expectFailure('failed', 'The call could not connect.', result);
    await step(200);
    env.h.media.tracks[0]?.endBySystem();
    engineGate.release();
    await step(2000);
    await settled;
    expect(env.log).not.toContain('token');
    expect(env.sockets).toHaveLength(0);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it('ended before the engine answers and the audio event is missed: no ticket either', async () => {
    const env = setup();
    env.h.media.openEnded = true;
    await step();
    await expectFailure('failed', 'The call could not connect.', drive(env.session.start(brief, {})));
    expect(env.log).not.toContain('token');
  });

  it('ended while live: the call ends interrupted', async () => {
    const env = setup();
    const { socket } = await live(env);
    env.h.media.tracks[0]?.endBySystem();
    await step(100);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(socket.types).toEqual(['auth', 'end']);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.runs[0]?.stops).toBe(1);
  });
});

describe('5. one startup deadline', () => {
  it('a stalled module load and a stalled close still release the microphone', async () => {
    const { engine, context } = realEngine({ hangModules: true, hangClose: true });
    const env = setup({ engine });
    await step();
    const result = env.session.start(brief, {});
    const settled = expectFailure('library', 'The call audio did not load.', result);
    await step(4900);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(1);
    // the 5 s deadline, then the cleanup bounded at 500 ms
    await step(700);
    await settled;
    expect(context.closed).toBe(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.log).not.toContain('token');
  });
});

describe('6. nothing is started for a run that is over, nothing is left unobserved', () => {
  it.each([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])(
    'the engine answers, %i microtasks pass, the hang-up: the ticket is never asked for',
    async (ticks) => {
      const unhandled: unknown[] = [];
      const listener = (reason: unknown): void => {
        unhandled.push(reason);
      };
      process.on('unhandledRejection', listener);
      try {
        let hungUp = false;
        let askedAfterHangup = 0;
        const env = setup({
          tokenSource: {
            fetchToken: () => {
              if (hungUp) askedAfterHangup++;
              return Promise.reject(
                new CallStartError('failed', `server says ${TICKET} ${CREDENTIAL} ${APP_CHECK}`),
              );
            },
          },
        });
        const engineGate = gate();
        env.gates.engine = engineGate.promise;
        await step();
        const result = env.session.start(brief, {});
        await step(200);
        engineGate.release();
        for (let i = 0; i < ticks; i++) await Promise.resolve();
        const ending = env.session.end();
        hungUp = true;
        await step(3000);
        await Promise.all([result, ending]);
        expect(env.sockets).toHaveLength(0);
        expect(askedAfterHangup).toBe(0);
        await step(100);
        expect(unhandled).toEqual([]);
      } finally {
        process.off('unhandledRejection', listener);
      }
    },
  );

  it('a token source that throws at once, while the run ends, leaves no raw rejection', async () => {
    const unhandled: unknown[] = [];
    const listener = (reason: unknown): void => {
      unhandled.push(reason);
    };
    process.on('unhandledRejection', listener);
    try {
      const env = setup({
        tokenSource: { fetchToken: () => Promise.reject(new Error(`raw ${TICKET}`)) },
      });
      await step();
      const result = env.session.start(brief, {});
      const ending = env.session.end();
      await step(3000);
      await Promise.all([result, ending]);
      expect(unhandled).toEqual([]);
    } finally {
      process.off('unhandledRejection', listener);
    }
  });
});

