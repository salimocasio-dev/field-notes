import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  FakeSocket,
  MarkedRandom,
  START_MS,
  authMessage,
  callToken,
  makeRig,
  mintTicketFor,
  must,
  seedUsers,
  slotCount,
  socketActive,
  socketUrl,
  startCall,
  waitFor,
  type Rig,
} from './fakes.ts';

const SHORT = { language: 'es', placeId: 'casa', callId: 'casa_short' };

function rig(): Rig {
  const r = makeRig();
  seedUsers(r, 'alice', 'bob');
  return r;
}

function deferred(): { promise: Promise<void>; resolve: () => void } {
  let resolve: () => void = () => undefined;
  const promise = new Promise<void>((res) => {
    resolve = res;
  });
  return { promise, resolve };
}

function charged(r: Rig): { caller: number; global: number } {
  const caller = r.store.peek('days/2026-12-17/callers/user:alice') as { calls: number } | undefined;
  const global = r.store.peek('days/2026-12-17/global') as { calls: number } | undefined;
  return { caller: caller === undefined ? 0 : caller.calls, global: global === undefined ? 0 : global.calls };
}

// Holds the store at the start of the confirm transaction (it is the first one after ready).
function stallConfirm(r: Rig): { release: () => void } {
  const gate = deferred();
  r.pipeline.onStart = () => {
    r.store.gate = gate.promise;
  };
  return {
    release: () => {
      r.store.gate = undefined;
      gate.resolve();
    },
  };
}

async function openStalled(r: Rig, body?: unknown): Promise<FakeSocket> {
  const ticket = body === undefined ? await mintTicketFor(r) : await mintTicketFor(r, 'alice', body);
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  await waitFor(() => socketActive(socket), 'ready');
  return socket;
}

function peerOf(r: Rig): Rig {
  return makeRig({
    clock: r.clock,
    store: r.store.fork(),
    idTokens: r.idTokens,
    appCheck: r.appCheck,
    random: new MarkedRandom('', 7),
  });
}

void test('1: a confirm delayed past 10 s closes the call at 10 s and leaves no timers', async () => {
  const r = rig();
  const stall = stallConfirm(r);
  const socket = await openStalled(r);
  await r.scheduler.advance(9_999);
  assert.equal(socket.closeInfo, null);
  await r.scheduler.advance(1);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
  assert.equal(must(r.pipeline.controls[0]).signal.aborted, true);
  assert.equal(r.scheduler.timers.length, 0);
  assert.equal(await must(r.pipeline.controls[0]).confirmed, false);
  stall.release();
  await waitFor(() => slotCount(r.store) === 0 && r.store.core.inFlight === 0, 'settled');
  assert.deepEqual(charged(r), { caller: 1, global: 1 });
});

void test('1: a stalled confirm is closed by 10 s, long before the lease expires, and B waits', async () => {
  const r = rig();
  stallConfirm(r);
  const socket = await openStalled(r);
  await r.scheduler.advance(10_000);
  assert.equal(socket.closeInfo?.code, 1011);
  const b = peerOf(r);
  assert.equal((await callToken(b, { bearer: 'idtoken-alice' })).status, 429);
  await r.scheduler.advance(49_999);
  assert.equal((await callToken(b, { bearer: 'idtoken-alice' })).status, 429);
  await r.scheduler.advance(1);
  assert.equal((await callToken(b, { bearer: 'idtoken-alice' })).status, 200);
});

void test('1: a confirm that succeeds after 5 s does not extend the call', async () => {
  const r = rig();
  const stall = stallConfirm(r);
  const socket = await openStalled(r, SHORT);
  const readyAt = r.clock.t;
  assert.equal(readyAt, START_MS);
  await r.scheduler.advance(5_000);
  stall.release();
  await waitFor(() => charged(r).caller === 1, 'charged');
  await r.scheduler.advance(294_999);
  assert.equal(socket.sent.length, 1);
  await r.scheduler.advance(1);
  assert.equal(socket.sent.length, 2);
  await r.scheduler.advance(14_999);
  assert.equal(socket.closeInfo, null);
  await r.scheduler.advance(1);
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'time_limit' });
  assert.equal(r.clock.t, readyAt + 315_000);
});

void test('2: a disconnect during a delayed confirm still charges the connected call', async () => {
  const r = rig();
  for (let i = 0; i < 3; i += 1) {
    const stall = stallConfirm(r);
    const socket = await openStalled(r);
    const control = must(r.pipeline.controls[i]);
    for (let turn = 0; turn < 101; turn += 1) control.recordTurn();
    assert.equal(socket.closeInfo, null);
    await r.scheduler.advance(9_000);
    socket.clientClose();
    stall.release();
    await waitFor(() => slotCount(r.store) === 0 && r.store.core.inFlight === 0, 'released after confirm');
    assert.deepEqual(charged(r), { caller: i + 1, global: i + 1 });
  }
  const fourth = await callToken(r, { bearer: 'idtoken-alice' });
  assert.equal(fourth.status, 429);
  assert.equal(((await fourth.json()) as { error: { code: string } }).error.code, 'daily_limit_reached');
});

void test('3: a clock that throws right after confirm commits tears the call down without an unhandled rejection', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const seen: unknown[] = [];
  const spy = (reason: unknown): void => {
    seen.push(reason);
  };
  process.on('unhandledRejection', spy);
  try {
    r.store.core.onCommit = (paths) => {
      if (!paths.some((p) => p.startsWith('days/'))) return;
      r.clock.throwNext = true;
      r.store.core.onCommit = undefined;
    };
    const socket = new FakeSocket(r.pipeline.events);
    r.relay.openCallSocket(socketUrl(ticket), socket);
    socket.deliver(authMessage(r));
    await waitFor(() => socket.closeInfo !== null, 'teardown');
    assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
    assert.equal(must(r.pipeline.controls[0]).signal.aborted, true);
    await new Promise((resolve) => setTimeout(resolve, 30));
    assert.equal(r.scheduler.timers.length, 0);
    assert.equal(seen.length, 0);
  } finally {
    process.off('unhandledRejection', spy);
  }
});

void test('4: a rejecting stop with a scheduler that is down is observed and keeps the lease', async () => {
  const r = rig();
  await startCall(r);
  const seen: unknown[] = [];
  const spy = (reason: unknown): void => {
    seen.push(reason);
  };
  process.on('unhandledRejection', spy);
  try {
    r.pipeline.stopResult = () => Promise.reject(new Error('MARKERSTOP'));
    r.scheduler.throwOnSet = true;
    await r.scheduler.advance(20_000);
    await new Promise((resolve) => setTimeout(resolve, 30));
    assert.equal(r.pipeline.stops.length, 1);
    assert.equal(slotCount(r.store), 1);
    assert.equal(seen.length, 0);
    for (const line of r.logger.lines) assert.ok(!line.includes('MARKERSTOP'));
  } finally {
    process.off('unhandledRejection', spy);
  }
});

void test('5: a foreign thenable that never settles keeps the lease until it expires', async () => {
  const r = rig();
  await startCall(r);
  const never: unknown = {
    then(): void {
      return undefined;
    },
  };
  r.pipeline.stopResult = () => never as Promise<void>;
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 101; i += 1) control.recordTurn();
  await r.scheduler.advance(3_000);
  assert.equal(slotCount(r.store), 1);
  await r.scheduler.advance(56_000);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 429);
  await r.scheduler.advance(1_000);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
});
