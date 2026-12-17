// Fakes for the relay call session tests: the real audio coordinator, a fake socket, engine and
// token server. All time is fake (the tests turn on vitest's fake timers).
import {
  CallStartError,
  makeCallBrief,
  makeSignedUrlCallToken,
  type CallEvent,
  type CallSession,
  type CallToken,
} from '@coqui/contracts';
import { expect, vi } from 'vitest';
import {
  createRelayCallSession,
  type CallAudioEngine,
  type CallAudioRun,
  type CancellableCallTokenSource,
  type CallSocketLike,
} from '../src/index';
import { harness } from './audio-harness';

export const CREDENTIAL = 'CRED-SECRET-VALUE';
export const APP_CHECK = 'APPCHK-SECRET-VALUE';
export const TICKET = 'TICKET-SECRET-VALUE';
export const TOKEN_URL = 'https://calls.test/v1/call-token';
export const URL = `wss://calls.test/v1/call/ws?ticket=${TICKET}`;
export const brief = makeCallBrief({ placeId: 'casa', minutes: 5, job: 'j', opening: 'o' });

export const step = (ms = 1) => vi.advanceTimersByTimeAsync(ms);

export class FakeSocket implements CallSocketLike {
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

export class FakeRun implements CallAudioRun {
  played: Int16Array[] = [];
  stops = 0;
  volume: number | null = null;
  hang = false;
  running = true;
  resumes = 0;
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
  resume(): Promise<void> {
    this.resumes++;
    return Promise.resolve();
  }
  isRunning(): boolean {
    return this.running && this.stops === 0;
  }
  stop(): Promise<void> {
    this.stops++;
    return this.hang ? new Promise<void>(() => undefined) : Promise.resolve();
  }
}

export function setup(
  overrides: {
    credential?: () => Promise<string | null>;
    tokenSource?: CancellableCallTokenSource;
    engine?: CallAudioEngine;
  } = {},
) {
  const h = harness();
  const log: string[] = [];
  const sockets: FakeSocket[] = [];
  const urls: string[] = [];
  const runs: FakeRun[] = [];
  const chunks: ((pcm: Int16Array) => void)[] = [];
  const gates = {
    engine: null as Promise<void> | null,
    token: null as Promise<void> | null,
    appCheck: null as Promise<void> | null,
  };
  const signals: AbortSignal[] = [];
  const fatals: (() => void)[] = [];
  const stateLosts: (() => void)[] = [];
  const stateChanges: (() => void)[] = [];
  const fail = {
    engine: false,
    engineSync: false,
    engineMessage: null as string | null,
    token: null as Error | null,
    stopHangs: false,
    openThrows: false,
  };
  const engine: CallAudioEngine = {
    start: (_stream, onChunk, options) => {
      log.push('engine');
      chunks.push(onChunk);
      if (options?.signal !== undefined) signals.push(options.signal);
      if (options?.onFatal !== undefined) fatals.push(options.onFatal);
      if (options?.onStateLost !== undefined) stateLosts.push(options.onStateLost);
      if (options?.onStateChange !== undefined) stateChanges.push(options.onStateChange);
      if (fail.engineSync) throw new Error(`engine ${CREDENTIAL}`);
      return (async () => {
        await gates.engine;
        if (fail.engine) throw new Error(`engine ${CREDENTIAL}`);
        const run = new FakeRun();
        run.hang = fail.stopHangs;
        runs.push(run);
        return run;
      })();
    },
  };
  const tokens: CallToken[] = [];
  const tokenUrlOverride: { value: string | null } = { value: null };
  const tokenExpiresInMs: { value: number | null } = { value: null };
  const fetchArgs: unknown[] = [];
  const session: CallSession = createRelayCallSession({
    tokenUrl: TOKEN_URL,
    tokenSource: overrides.tokenSource ?? {
      fetchToken: async (_brief, options) => {
        log.push('token');
        fetchArgs.push({ ...options, signal: undefined });
        if (options?.signal !== undefined) signals.push(options.signal);
        await gates.token;
        if (fail.token !== null) throw fail.token;
        const token = makeSignedUrlCallToken(tokenUrlOverride.value ?? URL, {
          maxDurationSeconds: 420,
          ...(tokenExpiresInMs.value === null ? {} : { expiresAtMs: Date.now() + tokenExpiresInMs.value }),
        });
        tokens.push(token);
        return token;
      },
    },
    credentials: { credential: overrides.credential ?? (() => Promise.resolve(CREDENTIAL)) },
    appCheck: {
      limitedUseToken: async () => {
        log.push('appcheck');
        await gates.appCheck;
        return APP_CHECK;
      },
    },
    audio: {
      start: (signal) => {
        log.push('mic');
        signals.push(...(signal === undefined ? [] : [signal]));
        return h.coordinator.call.start(signal);
      },
    },
    engine: overrides.engine ?? engine,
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
  return {
    h,
    session,
    log,
    sockets,
    urls,
    runs,
    chunks,
    gates,
    fail,
    events,
    fetchArgs,
    signals,
    fatals,
    stateLosts,
    stateChanges,
    tokenUrlOverride,
    tokenExpiresInMs,
  };
}

export type Env = ReturnType<typeof setup>;

// Runs a start to the point where the socket exists and waits for `ready`.
export async function toSocket(env: Env) {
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

export async function live(env: Env) {
  const started = await toSocket(env);
  started.socket.doOpen();
  started.socket.server({ type: 'ready', maxDurationSeconds: 420 });
  await step(10);
  expect(started.settled.done).toBe(true);
  return started;
}

export async function expectFailure(kind: string, message: string, work: Promise<unknown>) {
  const error = await work.catch((caught: unknown) => caught);
  expect(error).toBeInstanceOf(CallStartError);
  const failure = error as CallStartError;
  expect([failure.kind, failure.message]).toEqual([kind, message]);
  for (const text of [String(failure), failure.message]) {
    for (const secret of [CREDENTIAL, APP_CHECK, TICKET]) expect(text).not.toContain(secret);
  }
}
