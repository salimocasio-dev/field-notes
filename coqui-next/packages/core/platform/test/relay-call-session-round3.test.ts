// Regression tests for the third review of the relay call session: a muted microphone, an audio
// context that stops, and a stalled sign-in. Each is the probe of the review; the finding is in
// the name.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { brief, expectFailure, live, setup, step, toSocket } from './relay-call-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const COULD_NOT_OPEN = 'The microphone could not open.';
const COULD_NOT_CONNECT = 'The call could not connect.';

describe('P1 a muted microphone does not reach the ticket or the auth frame', () => {
  it('muted throughout startup: no ticket, no auth, no connected', async () => {
    const env = setup();
    env.h.media.openMuted = true;
    await step();
    const result = env.session.start(brief, {});
    const failed = expectFailure('failed', COULD_NOT_OPEN, result);
    await step(3500);
    await failed;
    expect(env.log).not.toContain('token');
    expect(env.log).not.toContain('socket');
    expect(env.events.map((event) => event.type)).not.toContain('connected');
    // everything is released
    expect(env.h.media.tracks[0]?.readyState).toBe('ended');
    expect(env.h.media.tracks[0]?.allListeners).toBe(0);
  });

  it('unmuted after 1 s: the call goes on', async () => {
    const env = setup();
    env.h.media.openMuted = true;
    await step();
    const result = env.session.start(brief, {});
    await step(1000);
    expect(env.log).not.toContain('token');
    env.h.media.tracks[0]?.setMuted(false);
    await step(200);
    const socket = env.sockets[0];
    expect(socket).toBeDefined();
    socket?.doOpen();
    expect(socket?.types).toEqual(['auth']);
    socket?.server({ type: 'ready', maxDurationSeconds: 420 });
    await result;
    expect(env.events.map((event) => event.type)).toContain('connected');
    expect(env.h.media.tracks[0]?.allListeners).toBeGreaterThan(0);
  });

  it('muted at socket open: no auth frame, the start fails and the socket is closed', async () => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    env.h.media.tracks[0]?.setMuted(true);
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    socket.doOpen();
    await step(50);
    await failed;
    expect(socket.sent).toEqual([]);
    expect(socket.closes.length).toBeGreaterThan(0);
    expect(env.events.map((event) => event.type)).not.toContain('connected');
  });

  it('muted for 3 s while live: ended interrupted, with the end frame', async () => {
    const env = setup();
    const { socket } = await live(env);
    env.h.media.tracks[0]?.setMuted(true);
    await step(2900);
    expect(env.events.at(-1)?.type).toBe('connected');
    await step(200);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(socket.types).toEqual(['auth', 'end']);
    expect(env.h.media.tracks[0]?.allListeners).toBe(0);
  });

  it('muted for 2 s and then unmuted: the call goes on', async () => {
    const env = setup();
    const { socket } = await live(env);
    const track = env.h.media.tracks[0];
    track?.setMuted(true);
    await step(2000);
    track?.setMuted(false);
    await step(10_000);
    expect(env.events.map((event) => event.type)).toEqual(['connected']);
    expect(socket.closes).toEqual([]);
    expect(socket.types).toEqual(['auth']);
  });

  it('two short mutes with a gap do not add up', async () => {
    const env = setup();
    await live(env);
    const track = env.h.media.tracks[0];
    for (let i = 0; i < 3; i++) {
      track?.setMuted(true);
      await step(2000);
      track?.setMuted(false);
      await step(500);
    }
    expect(env.events.map((event) => event.type)).toEqual(['connected']);
  });
});

describe('P1 the audio context stays running', () => {
  it('interrupted while the ticket response is pending: no auth, no connected', async () => {
    const env = setup();
    let release: () => void = () => undefined;
    env.gates.token = new Promise<void>((resolve) => {
      release = resolve;
    });
    await step();
    const result = env.session.start(brief, {});
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    await step(200);
    expect(env.log).toContain('token');
    const run = env.runs[0];
    if (run === undefined) throw new Error('no run');
    run.running = false;
    env.stateLosts[0]?.();
    release();
    await step(50);
    await failed;
    expect(env.sockets).toHaveLength(0);
    expect(env.events.map((event) => event.type)).not.toContain('connected');
    expect(run.stops).toBe(1);
  });

  it('stopped before the auth frame without a signal: the auth frame is not sent', async () => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    const run = env.runs[0];
    if (run === undefined) throw new Error('no run');
    run.running = false;
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    socket.doOpen();
    await step(50);
    await failed;
    expect(socket.sent).toEqual([]);
  });

  it('interrupted live and running again in 1 s: the call goes on', async () => {
    const env = setup();
    const { socket } = await live(env);
    const run = env.runs[0];
    if (run === undefined) throw new Error('no run');
    run.running = false;
    env.stateChanges[0]?.();
    await step(1000);
    run.running = true;
    env.stateChanges[0]?.();
    await step(10_000);
    expect(env.events.map((event) => event.type)).toEqual(['connected']);
    expect(socket.closes).toEqual([]);
  });

  it('interrupted live for 3 s: ended interrupted, with the end frame', async () => {
    const env = setup();
    const { socket } = await live(env);
    const run = env.runs[0];
    if (run === undefined) throw new Error('no run');
    run.running = false;
    env.stateChanges[0]?.();
    await step(2900);
    expect(env.events.at(-1)?.type).toBe('connected');
    await step(200);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(socket.types).toEqual(['auth', 'end']);
    expect(run.stops).toBe(1);
  });
});

describe('P2 the sign-in after the ticket is bounded', () => {
  it('a stalled App Check ends the start by 10 s and the mic is released', async () => {
    const env = setup();
    env.gates.appCheck = new Promise<void>(() => undefined);
    await step();
    const result = env.session.start(brief, {});
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    await step(9000);
    let settled = false;
    result.then(
      () => (settled = true),
      () => (settled = true),
    );
    await step(0);
    expect(settled).toBe(false);
    await step(1500);
    await failed;
    expect(env.sockets).toHaveLength(0);
    expect(env.h.media.tracks[0]?.readyState).toBe('ended');
    expect(env.runs[0]?.stops).toBe(1);
  });

  it('a stalled credential ends the start by 10 s too', async () => {
    const env = setup({ credential: () => new Promise<string | null>(() => undefined) });
    await step();
    const result = env.session.start(brief, {});
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    await step(10_500);
    await failed;
    expect(env.sockets).toHaveLength(0);
    expect(env.h.media.tracks[0]?.readyState).toBe('ended');
  });

  it('a ticket that expires in 2 s bounds the wait to 2 s', async () => {
    const env = setup();
    env.gates.appCheck = new Promise<void>(() => undefined);
    env.tokenExpiresInMs.value = 2000;
    await step();
    const result = env.session.start(brief, {});
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    await step(2600);
    await failed;
    expect(env.sockets).toHaveLength(0);
  });
});
