// Regression tests for the fourth review: one call-health watch from the auth frame on, through
// `ready` and the live call. Each is the probe of the review.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { brief, expectFailure, live, setup, step, toSocket, type Env } from './relay-call-fakes';

beforeEach(() => {
  vi.useFakeTimers();
});
afterEach(() => {
  vi.useRealTimers();
});

const COULD_NOT_CONNECT = 'The call could not connect.';
const types = (env: Env) => env.events.map((event) => event.type);

// The start runs to the auth frame: the socket is open and `auth` is sent, `ready` is not.
async function authed(env: Env) {
  const started = await toSocket(env);
  started.socket.doOpen();
  expect(started.socket.types).toEqual(['auth']);
  return started;
}

const track = (env: Env) => {
  const found = env.h.media.tracks[0];
  if (found === undefined) throw new Error('no track');
  return found;
};
const firstRun = (env: Env) => {
  const found = env.runs[0];
  if (found === undefined) throw new Error('no run');
  return found;
};

describe('P1 a muted mic after the auth frame, with ready delayed', () => {
  it('muted 50 ms after auth: the start fails 3 s after the mute began, with an end frame', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    await step(50);
    track(env).setMuted(true);
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    await step(2900);
    expect(socket.closes).toEqual([]);
    await step(150);
    await failed;
    expect(socket.types).toEqual(['auth', 'end']);
    expect(socket.closes.length).toBeGreaterThan(0);
    // a late ready is not processed
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await step(10);
    expect(types(env)).not.toContain('connected');
    expect(track(env).allListeners).toBe(0);
    expect(firstRun(env).stops).toBe(1);
  });

  it('muted for 2.5 s after auth and then unmuted: the call connects when ready comes', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    track(env).setMuted(true);
    await step(2500);
    track(env).setMuted(false);
    await step(2000);
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await result;
    expect(types(env)).toEqual(['connected']);
    await step(10_000);
    expect(types(env)).toEqual(['connected']);
    expect(socket.types).toEqual(['auth']);
  });

  it('an outage on when ready arrives keeps its deadline: ended at 3 s from its start', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    track(env).setMuted(true);
    await step(1000);
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await result;
    expect(types(env)).toEqual(['connected']);
    await step(1900);
    expect(types(env)).toEqual(['connected']);
    await step(200);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(socket.types).toEqual(['auth', 'end']);
  });
});

describe('P1 a context that stops after the auth frame', () => {
  it('suspended 100 ms before a delayed ready and resumed within 1 s: it connects and audio flows', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    const run = firstRun(env);
    await step(100);
    run.running = false;
    env.stateLosts[0]?.();
    env.stateChanges[0]?.();
    // the state loss alone does not fail the start
    await step(900);
    run.running = true;
    env.stateChanges[0]?.();
    await step(1000);
    socket.server({ type: 'ready', maxDurationSeconds: 420 });
    await result;
    expect(types(env)).toEqual(['connected']);
    expect(run.resumes).toBe(1);
    socket.server({ type: 'audio', pcm: new Int16Array(320).fill(5).buffer.slice(0) });
    await step(10);
    await step(10_000);
    expect(types(env)).toEqual(['connected']);
  });

  it('a lost context before ready that never returns fails the start at 3 s, with an end frame', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    const run = firstRun(env);
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    run.running = false;
    env.stateLosts[0]?.();
    env.stateChanges[0]?.();
    await step(2900);
    expect(socket.closes).toEqual([]);
    await step(200);
    await failed;
    expect(socket.types).toEqual(['auth', 'end']);
    expect(run.resumes).toBe(1);
  });

  it('interrupted then suspended at 2.5 s, never recovering: ends at 3.0 s with one resume', async () => {
    const env = setup();
    const { socket } = await live(env);
    const run = firstRun(env);
    run.running = false;
    env.stateLosts[0]?.();
    env.stateChanges[0]?.();
    await step(2500);
    // interrupted -> suspended: another change, the outage goes on
    env.stateLosts[0]?.();
    env.stateChanges[0]?.();
    await step(450);
    expect(types(env)).toEqual(['connected']);
    await step(100);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(socket.types).toEqual(['auth', 'end']);
    expect(run.resumes).toBe(1);
  });

  it('a mute and a context loss overlapping are one outage with one deadline', async () => {
    const env = setup();
    const { socket } = await live(env);
    const run = firstRun(env);
    track(env).setMuted(true);
    await step(1500);
    run.running = false;
    env.stateChanges[0]?.();
    await step(1000);
    track(env).setMuted(false);
    // the context part is still on: the deadline from the mute is not restarted
    await step(400);
    expect(types(env)).toEqual(['connected']);
    await step(200);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    expect(run.resumes).toBe(1);
    expect(socket.types).toEqual(['auth', 'end']);
  });

  it('a state loss before the auth frame still fails the start at once', async () => {
    const env = setup();
    const { socket, result } = await toSocket(env);
    firstRun(env).running = false;
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    env.stateLosts[0]?.();
    await step(50);
    await failed;
    expect(socket.sent).toEqual([]);
  });
});

describe('no leftover listeners or timers on any exit', () => {
  const outage = (env: Env) => {
    track(env).setMuted(true);
  };
  const clean = async (env: Env) => {
    await step(20_000);
    expect(track(env).allListeners).toBe(0);
    expect(vi.getTimerCount()).toBe(0);
  };

  it('end()', async () => {
    const env = setup();
    await live(env);
    outage(env);
    const ending = env.session.end();
    await step(50);
    await ending;
    await clean(env);
  });

  it('a replacement start', async () => {
    const env = setup();
    await live(env);
    outage(env);
    const old = track(env);
    void env.session.start(brief, {});
    await step(50);
    expect(old.allListeners).toBe(0);
    const ending = env.session.end();
    await step(50);
    await ending;
    await step(20_000);
  });

  it('the terminal ended frame', async () => {
    const env = setup();
    const { socket } = await live(env);
    outage(env);
    socket.server({ type: 'ended', reason: 'completed' });
    await clean(env);
  });

  it('the hard stop', async () => {
    const env = setup();
    await live(env);
    await step(500_000);
    expect(types(env)).toContain('ended');
    expect(track(env).allListeners).toBe(0);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('a failed start (the socket closes before ready)', async () => {
    const env = setup();
    const { socket, result } = await authed(env);
    outage(env);
    const failed = expectFailure('failed', COULD_NOT_CONNECT, result);
    socket.doClose(1006);
    await step(50);
    await failed;
    await clean(env);
  });

  it('the outage deadline itself', async () => {
    const env = setup();
    await live(env);
    outage(env);
    await step(3500);
    expect(env.events.at(-1)).toEqual({ type: 'ended', reason: 'interrupted' });
    await clean(env);
  });
});
