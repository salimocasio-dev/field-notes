// The relay call session, on the real audio coordinator and fakes of the socket, the engine and
// the token server. All time is fake.
import {
  CallStartError,
  makeCallBrief,
  makeSignedUrlCallToken,
  type CallEvent,
  type CallSession,
  type CallToken,
} from '@coqui/contracts';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  createRelayCallSession,
  type CallAudioEngine,
  type CallAudioRun,
  type CallSocketLike,
} from '../src/index';
import { drive } from './audio-fakes';
import { harness } from './audio-harness';

const CREDENTIAL = 'CRED-SECRET-VALUE';
const APP_CHECK = 'APPCHK-SECRET-VALUE';
const TICKET = 'TICKET-SECRET-VALUE';
const URL = `wss://calls.test/v1/call/ws?ticket=${TICKET}`;
const brief = makeCallBrief({ placeId: 'casa', minutes: 5, job: 'j', opening: 'o' });

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);

class FakeSocket implements CallSocketLike {
  readonly sent: string[] = [];
  closes: [number | undefined, string | undefined][] = [];
  private open: () => void = () => undefined;
  private message: (text: string) => void = () => undefined;
  private closed: (code: number) => void = () => undefined;
  private error: () => void = () => undefined;
  send(text: string): void {
    this.sent.push(text);
  }
  close(code?: number, reason?: string): void {
    this.closes.push([code, reason]);
  }
  onOpen(fn: () => void): void {
    this.open = fn;
  }
  onMessage(fn: (text: string) => void): void {
    this.message = fn;
  }
  onClose(fn: (code: number) => void): void {
    this.closed = fn;
  }
  onError(fn: () => void): void {
    this.error = fn;
  }
  doOpen = (): void => {
    this.open();
  };
  server = (value: unknown): void => {
    this.message(JSON.stringify(value));
  };
  serverText = (text: string): void => {
    this.message(text);
  };
  doClose = (code: number): void => {
    this.closed(code);
  };
  doError = (): void => {
    this.error();
  };
  get types(): string[] {
    return this.sent.map((frame) => (JSON.parse(frame) as { type: string }).type);
  }
}

class FakeRun implements CallAudioRun {
  played: Int16Array[] = [];
  stops = 0;
  volume: number | null = null;
  hang = false;
  play(pcm: Int16Array): void {
    this.played.push(pcm);
  }
  setVolume(volume: number): void {
    this.volume = volume;
  }
  inputLevel(): number {
    return 0.3;
  }
  outputLevel(): number {
    return 0.6;
  }
  stop(): Promise<void> {
    this.stops++;
    return this.hang ? new Promise<void>(() => undefined) : Promise.resolve();
  }
}

function setup(overrides: { credential?: () => Promise<string | null> } = {}) {
  const h = harness();
  const log: string[] = [];
  const sockets: FakeSocket[] = [];
  const urls: string[] = [];
  const runs: FakeRun[] = [];
  const chunks: ((pcm: Int16Array) => void)[] = [];
  const gates = { engine: null as Promise<void> | null, token: null as Promise<void> | null };
  const fail = {
    engine: false,
    token: null as Error | null,
    stopHangs: false,
    openThrows: false,
  };
  const engine: CallAudioEngine = {
    start: async (_stream, onChunk) => {
      log.push('engine');
      chunks.push(onChunk);
      await gates.engine;
      if (fail.engine) throw new Error(`engine ${CREDENTIAL}`);
      const run = new FakeRun();
      run.hang = fail.stopHangs;
      runs.push(run);
      return run;
    },
  };
  const tokens: CallToken[] = [];
  const fetchArgs: unknown[] = [];
  const session: CallSession = createRelayCallSession({
    tokenSource: {
      fetchToken: async (_brief, options) => {
        log.push('token');
        fetchArgs.push(options);
        await gates.token;
        if (fail.token !== null) throw fail.token;
        const token = makeSignedUrlCallToken(URL, { maxDurationSeconds: 420 });
        tokens.push(token);
        return token;
      },
    },
    credentials: { credential: overrides.credential ?? (() => Promise.resolve(CREDENTIAL)) },
    appCheck: {
      limitedUseToken: () => {
        log.push('appcheck');
        return Promise.resolve(APP_CHECK);
      },
    },
    audio: {
      start: () => {
        log.push('mic');
        return h.coordinator.call.start();
      },
    },
    engine,
    openSocket: (url) => {
      log.push('socket');
      urls.push(url);
      if (fail.openThrows) throw new Error(`socket ${TICKET}`);
      const socket = new FakeSocket();
      sockets.push(socket);
      return socket;
    },
  });
  const events: CallEvent[] = [];
  session.events.subscribe((event) => events.push(event));
  return { h, session, log, sockets, urls, runs, chunks, gates, fail, events, fetchArgs };
}

type Env = ReturnType<typeof setup>;

// Runs a start to the point where the socket exists and waits for `ready`.
async function toSocket(env: Env) {
  await step();
  const result = env.session.start(brief, { words_open: 'hola, casa,,' , words_heard: ' puerta ' });
  const settled = { done: false, error: null as unknown };
  result.then(
    () => {
      settled.done = true;
    },
    (error: unknown) => {
      settled.done = true;
      settled.error = error;
    },
  );
  await step(200);
  const socket = env.sockets[0];
  if (socket === undefined) throw new Error('no socket');
  return { socket, result, settled };
}

async function live(env: Env) {
  const started = await toSocket(env);
  started.socket.doOpen();
  started.socket.server({ type: 'ready', maxDurationSeconds: 420 });
  await step(10);
  expect(started.settled.done).toBe(true);
  return started;
}

async function expectFailure(kind: string, message: string, work: Promise<unknown>) {
  const error = await work.catch((caught: unknown) => caught);
  expect(error).toBeInstanceOf(CallStartError);
  const failure = error as CallStartError;
  expect([failure.kind, failure.message]).toEqual([kind, message]);
  for (const text of [String(failure), failure.message]) {
    for (const secret of [CREDENTIAL, APP_CHECK, TICKET]) expect(text).not.toContain(secret);
  }
}

describe('a call that works', () => {
  it('goes mic, engine, token, auth frame, ready, and sends audio only after ready', async () => {
    const env = setup();
    const { socket } = await toSocket(env);
    expect(env.log).toEqual(['mic', 'engine', 'token', 'appcheck', 'socket']);
    expect(env.fetchArgs).toEqual([{ wordsOpen: ['hola', 'casa'], wordsHeard: ['puerta'] }]);
    expect(env.h.session.modes[0]).toBe('duplex');
    expect(env.h.coordinator.state).toBe('call');
    expect(env.urls).toEqual([URL]);
    // before the socket opens and before ready: no audio
    env.chunks[0]?.(Int16Array.from([1, 2]));
    expect(socket.sent).toEqual([]);
    socket.doOpen();
    expect(socket.sent).toHaveLength(1);
    expect(JSON.parse(socket.sent[0] ?? '')).toEqual({
      type: 'auth',
      credential: CREDENTIAL,
      appCheck: APP_CHECK,
    });
    env.chunks[0]?.(Int16Array.from([1, 2]));
    socket.server({ type: 'agent_line', text: 'ignored before ready' });
    expect(socket.types).toEqual(['auth']);
    expect(env.events).toEqual([]);
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await step(10);
    expect(env.events).toEqual([{ type: 'connected' }]);
    env.chunks[0]?.(Int16Array.from([1, 2]));
    expect(socket.types).toEqual(['auth', 'audio']);
    expect(env.session.available).toBe(true);
  });

  it('maps the live messages', async () => {
    const env = setup();
    const { socket } = await live(env);
    socket.server({ type: 'agent_line', text: 'Hola' });
    socket.server({ type: 'heard', text: 'casa' });
    socket.server({ type: 'mode', mode: 'speaking' });
    socket.server({ type: 'show_picture', picture: 'casa' });
    socket.server({ type: 'goodbye' });
    socket.server({ type: 'error', message: 'SERVER TEXT' });
    socket.serverText('not json');
    socket.server({ type: 'audio', pcm: btoa('\u0001\u0000ÿÿ') });
    expect(env.events).toEqual([
      { type: 'connected' },
      { type: 'agentLine', text: 'Hola' },
      { type: 'heard', text: 'casa' },
      { type: 'mode', mode: 'speaking' },
      { type: 'tool', name: 'show_picture', args: { picture: 'casa' } },
      { type: 'callError', message: 'The call had a problem.' },
    ]);
    expect(env.runs[0]?.played).toEqual([Int16Array.from([1, -1])]);
  });

  it('send, volume and levels', async () => {
    const env = setup();
    env.session.send('before');
    expect(env.session.inputVolume()).toBe(0);
    const { socket } = await toSocket(env);
    env.session.send('too early');
    socket.doOpen();
    env.session.send('still early');
    socket.server({ type: 'ready', maxDurationSeconds: 60 });
    await step(10);
    env.session.send('  hola  ');
    env.session.send('   ');
    expect(socket.sent.slice(1).map((f) => JSON.parse(f) as unknown)).toEqual([
      { type: 'user_text', text: 'hola' },
    ]);
    env.session.setVolume(0.5);
    expect(env.runs[0]?.volume).toBe(0.5);
    expect([env.session.inputVolume(), env.session.outputVolume()]).toEqual([0.3, 0.6]);
  });

  it('end sends the end frame, closes, says ended user once, and frees the audio', async () => {
    const env = setup();
    const { socket } = await live(env);
    const ending = env.session.end();
    await step(100);
    await ending;
    await env.session.end();
    expect(socket.types).toEqual(['auth', 'end']);
    expect(socket.closes).toEqual([[1000, 'user']]);
    expect(env.events).toEqual([{ type: 'connected' }, { type: 'ended', reason: 'user' }]);
    expect(env.runs[0]?.stops).toBe(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
    socket.server({ type: 'agent_line', text: 'late' });
    expect(env.events).toHaveLength(2);
  });

  it('a server ended message and the close give that reason', async () => {
    for (const [sent, expected] of [
      ['completed', 'completed'],
      ['learner_left', 'learner_left'],
      ['time_limit', 'time_limit'],
      ['turn_limit', 'turn_limit'],
      ['day_changed', 'day_changed'],
      ['weird', 'agent'],
    ] as const) {
      const env = setup();
      const { socket } = await live(env);
      socket.server({ type: 'ended', reason: sent });
      socket.doClose(1000);
      await step(100);
      expect(env.events.at(-1)).toEqual({ type: 'ended', reason: expected });
      expect(socket.types).toEqual(['auth']);
      expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    }
  });

  it('a close with no reason is agent for 1000 and error otherwise', async () => {
    for (const [code, expected] of [
      [1000, 'agent'],
      [1011, 'error'],
    ] as const) {
      const env = setup();
      const { socket } = await live(env);
      socket.doClose(code);
      await step(100);
      expect(env.events.at(-1)).toEqual({ type: 'ended', reason: expected });
    }
  });

  it('the app going to the background ends the call as interrupted', async () => {
    const env = setup();
    const { socket } = await live(env);
    env.h.lifecycle.emit('background');
    await step(100);
    expect(socket.types).toEqual(['auth', 'end']);
    expect(socket.closes).toEqual([[1000, 'done']]);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(env.runs[0]?.stops).toBe(1);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });

  it('a call that outlives its length plus 20 seconds is ended as time_limit', async () => {
    const env = setup();
    const { socket } = await live(env);
    await step(439_000);
    expect(env.events.at(-1)).toEqual({ type: 'connected' });
    await step(2000);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'time_limit' });
    expect(socket.types).toEqual(['auth', 'end']);
  });
});

describe('a call that cannot start', () => {
  it('times out without ready', async () => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    socket.doOpen();
    const failure = expectFailure('failed', 'The call could not connect.', result);
    await step(8000);
    await failure;
    expect(socket.closes).toEqual([[1000, 'done']]);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.runs[0]?.stops).toBe(1);
    expect(env.events).toEqual([]);
  });

  it.each([4400, 4401, 4403, 1011])('close code %i before ready is failed', async (code) => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    socket.doOpen();
    socket.doClose(code);
    await expectFailure('failed', 'The call could not connect.', drive(result));
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it.each(['error', 'ended'] as const)('a server %s before ready is failed', async (type) => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    socket.doOpen();
    socket.server({ type, reason: 'x' });
    await expectFailure('failed', 'The call could not connect.', drive(result));
  });

  it('a socket error before ready is failed', async () => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    socket.doError();
    await expectFailure('failed', 'The call could not connect.', drive(result));
  });

  it('a socket that cannot be made is failed and frees everything', async () => {
    const env = setup();
    env.fail.openThrows = true;
    await step();
    await expectFailure('failed', 'The call could not connect.', drive(env.session.start(brief, {})));
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.runs[0]?.stops).toBe(1);
  });

  it('a refused microphone never reaches the engine or the token server', async () => {
    const env = setup();
    env.h.permissions.refuse = true;
    await step();
    await expectFailure(
      'microphone',
      'The microphone was refused.',
      drive(env.session.start(brief, {})),
    );
    expect(env.log).toEqual(['mic']);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it('a microphone that cannot open is failed', async () => {
    const env = setup();
    env.h.media.error = Object.assign(new Error('x'), { name: 'NotFoundError' });
    await step();
    await expectFailure(
      'failed',
      'The microphone could not open.',
      drive(env.session.start(brief, {})),
    );
    expect(env.log).toEqual(['mic']);
  });

  it('an engine that fails never reaches the token server and frees the mic', async () => {
    const env = setup();
    env.fail.engine = true;
    await step();
    await expectFailure(
      'library',
      'The call audio did not load.',
      drive(env.session.start(brief, {})),
    );
    expect(env.log).toEqual(['mic', 'engine']);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
  });

  it.each([
    ['dailyLimit', 'No calls left today.'],
    ['authRequired', 'Sign-in is needed for calls.'],
    ['serviceBusy', 'Calls are busy right now.'],
  ] as const)('a %s from the token server passes through, mic released', async (kind, message) => {
    const env = setup();
    env.fail.token = new CallStartError(kind, message);
    await step();
    await expectFailure(kind, message, drive(env.session.start(brief, {})));
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.runs[0]?.stops).toBe(1);
    expect(env.sockets).toHaveLength(0);
  });

  it('any other token error is failed with a fixed text', async () => {
    const env = setup();
    env.fail.token = new Error(`oops ${CREDENTIAL} ${TICKET}`);
    await step();
    await expectFailure(
      'failed',
      'The call could not start.',
      drive(env.session.start(brief, {})),
    );
  });

  it('no credential is authRequired before the socket opens', async () => {
    const env = setup({ credential: () => Promise.resolve(null) });
    await step();
    await expectFailure(
      'authRequired',
      'Sign-in is needed for calls.',
      drive(env.session.start(brief, {})),
    );
    expect(env.sockets).toHaveLength(0);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
  });
});

describe('end() while starting', () => {
  const points = ['mic', 'engine', 'token', 'socket'] as const;
  it.each(points)('during the %s step nothing is left open and nothing is said', async (point) => {
    const env = setup();
    await step();
    let release: () => void = () => undefined;
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    if (point === 'engine') env.gates.engine = gate;
    if (point === 'token') env.gates.token = gate;
    if (point === 'mic') env.h.media.delayMs = 300;
    let settled = false;
    const result = env.session.start(brief, {}).then(() => {
      settled = true;
    });
    if (point === 'socket') {
      await step(200);
      env.sockets[0]?.doOpen();
    } else {
      await step(point === 'mic' ? 100 : 200);
    }
    const ending = env.session.end();
    release();
    await step(2000);
    await ending;
    await result;
    expect(settled).toBe(true);
    expect(env.events).toEqual([]);
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.coordinator.state).toBe('idle');
    for (const run of env.runs) expect(run.stops).toBe(1);
    for (const socket of env.sockets) expect(socket.closes.length).toBeGreaterThan(0);
    if (point === 'mic' || point === 'engine') expect(env.sockets).toHaveLength(0);
  });
});

describe('the one second recovery', () => {
  it('end() with a stop that never settles still frees the audio by 1000 ms', async () => {
    const env = setup();
    env.fail.stopHangs = true;
    const { socket } = await live(env);
    let done = false;
    void env.session.end().then(() => {
      done = true;
    });
    await step(900);
    expect(done).toBe(false);
    await step(100);
    expect(done).toBe(true);
    expect(socket.closes).toHaveLength(1);
    expect(env.h.coordinator.state).toBe('idle');
    expect(env.h.coordinator.stats.liveMicTracks).toBe(0);
    expect(env.h.session.modes.at(-1)).toBe('playback');
    expect(await drive(env.h.coordinator.clips.play('c1'))).toBe(true);
  });
});

describe('what the fakes saw', () => {
  it('no address names ElevenLabs and no error text holds a secret', async () => {
    const env = setup();
    const { socket } = await live(env);
    for (const url of env.urls) expect(url).not.toContain('elevenlabs');
    for (const frame of socket.sent.slice(1)) expect(frame).not.toContain('elevenlabs');
    const ending = env.session.end();
    await step(100);
    await ending;
    // a second call on the same session works
    const again = env.session.start(brief, {});
    await step(200);
    env.sockets[1]?.doOpen();
    env.sockets[1]?.server({ type: 'ready', maxDurationSeconds: 30 });
    await step(10);
    await again;
    expect(env.sockets).toHaveLength(2);
    for (const url of env.urls) expect(url).toBe(URL);
  });

  it('start while a call runs ends the old one first', async () => {
    const env = setup();
    const { socket } = await live(env);
    const second = env.session.start(brief, {});
    await step(300);
    expect(socket.types).toEqual(['auth', 'end']);
    expect(env.events.filter((event) => event.type === 'ended')).toEqual([
      { type: 'ended', reason: 'user' },
    ]);
    env.sockets[1]?.doOpen();
    env.sockets[1]?.server({ type: 'ready', maxDurationSeconds: 30 });
    await step(10);
    await second;
    expect(env.h.coordinator.state).toBe('call');
  });
});
