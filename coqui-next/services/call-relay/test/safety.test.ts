import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  FakeClock,
  FakeSocket,
  MarkedRandom,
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

const D1 = '2026-12-17';
const D2 = '2026-12-18';

function rig(): Rig {
  const r = makeRig();
  seedUsers(r, 'alice', 'bob');
  return r;
}

function calls(r: Rig, day = D1): { caller: number; global: number } {
  const caller = r.store.peek(`days/${day}/callers/user:alice`) as { calls: number } | undefined;
  const global = r.store.peek(`days/${day}/global`) as { calls: number } | undefined;
  return { caller: caller === undefined ? 0 : caller.calls, global: global === undefined ? 0 : global.calls };
}

async function open(r: Rig, socket: FakeSocket, ticket: string): Promise<void> {
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  await waitFor(() => socketActive(socket) || r.pipeline.stops.length > 0, 'outcome');
  await waitFor(() => r.store.core.inFlight === 0, 'store idle');
}

function deferred(): { promise: Promise<void>; resolve: () => void } {
  let resolve: () => void = () => undefined;
  const promise = new Promise<void>((res) => {
    resolve = res;
  });
  return { promise, resolve };
}

function midnightRig(): Rig {
  const clock = new FakeClock();
  clock.t = Date.UTC(2026, 11, 17, 23, 59, 58);
  const r = makeRig({ clock });
  seedUsers(r, 'alice');
  return r;
}

void test('A: a first send that throws charges nothing and frees the lease', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new FakeSocket(r.pipeline.events);
  socket.throwOnSend = true;
  await open(r, socket, ticket);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
  assert.deepEqual(r.pipeline.stops, ['unavailable']);
  assert.equal(r.scheduler.timers.length, 0);
  await waitFor(() => slotCount(r.store) === 0, 'abort');
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
});

void test('B: a failed start with the store offline never charges, even after the lease is pruned', async () => {
  const r = rig();
  r.pipeline.throwOnStart = true;
  r.pipeline.onStart = () => {
    r.store.offline = true;
  };
  const socket = await startCall(r);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'pipeline_error' });
  r.store.offline = false;
  assert.equal(slotCount(r.store), 1);
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
  r.pipeline.throwOnStart = false;
  r.pipeline.onStart = undefined;
  await r.scheduler.advance(61_000);
  const peer = makeRig({
    clock: r.clock,
    store: r.store.fork(),
    idTokens: r.idTokens,
    appCheck: r.appCheck,
    random: new MarkedRandom('', 9),
  });
  assert.equal((await callToken(peer, { bearer: 'idtoken-alice' })).status, 200);
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
});

void test('C: a close fired inside pipeline.start stops the handle, never sends ready, holds the slot until stop confirms', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new FakeSocket(r.pipeline.events);
  const stop = deferred();
  r.pipeline.stopResult = () => stop.promise;
  r.pipeline.onStart = () => {
    socket.clientClose();
  };
  await open(r, socket, ticket);
  assert.deepEqual(r.pipeline.stops, ['client_closed']);
  assert.equal(socket.sent.length, 0);
  assert.equal(socket.closeInfo, null);
  assert.equal(r.scheduler.timers.length, 1);
  assert.equal(slotCount(r.store), 1);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 429);
  stop.resolve();
  await waitFor(() => slotCount(r.store) === 0, 'abort after stop');
  assert.equal(r.scheduler.timers.length, 0);
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
});

void test('D: an async stop that resolves releases the lease only afterwards', async () => {
  const r = rig();
  const socket = await startCall(r);
  const stop = deferred();
  r.pipeline.stopResult = () => stop.promise;
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 101; i += 1) control.recordTurn();
  assert.equal(socket.closeInfo?.reason, 'turn_limit');
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(slotCount(r.store), 1);
  stop.resolve();
  await waitFor(() => slotCount(r.store) === 0, 'release after stop');
});

void test('D: an async stop that never resolves blocks the next call until the lease expires', async () => {
  const r = rig();
  await startCall(r);
  r.pipeline.stopResult = () => new Promise<void>(() => undefined);
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 101; i += 1) control.recordTurn();
  await r.scheduler.advance(3_000);
  assert.equal(slotCount(r.store), 1);
  await r.scheduler.advance(56_000);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 429);
  await r.scheduler.advance(1_000);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
});

void test('D: a rejected stop does not release the lease', async () => {
  const r = rig();
  await startCall(r);
  r.pipeline.stopResult = () => Promise.reject(new Error('stop failed'));
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 101; i += 1) control.recordTurn();
  await new Promise((resolve) => setTimeout(resolve, 30));
  assert.equal(slotCount(r.store), 1);
});

void test('D: the cancellation signal is aborted before stop on every teardown path', async () => {
  const paths: Array<(r: Rig) => Promise<void> | void> = [
    (r) => {
      for (let i = 0; i < 101; i += 1) must(r.pipeline.controls[0]).recordTurn();
    },
    (r) => {
      must(r.pipeline.controls[0]).end('completed');
    },
    () => undefined,
    async (r) => {
      r.store.offline = true;
      await r.scheduler.advance(55_000);
    },
    async (r) => {
      await r.scheduler.advance(435_000);
    },
  ];
  for (const [index, trigger] of paths.entries()) {
    const r = rig();
    const socket = await startCall(r);
    if (index === 2) socket.clientClose();
    else await trigger(r);
    await waitFor(() => r.pipeline.stops.length > 0, 'stop');
    assert.deepEqual(r.pipeline.abortedAtStop, [true], `path ${String(index)}`);
    assert.equal(must(r.pipeline.controls[0]).signal.aborted, true);
  }
  const failing = rig();
  failing.pipeline.throwOnStart = true;
  await startCall(failing);
  assert.equal(must(failing.pipeline.controls[0]).signal.aborted, true);
});

void test('E: a ticket that expires between the start read and its commit is refused', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  r.clock.t += 59_000;
  r.store.core.onCommit = (paths) => {
    if (!paths.includes('slots')) return;
    r.clock.t += 1_500;
    r.store.core.onCommit = undefined;
  };
  const socket = new FakeSocket(r.pipeline.events);
  await open(r, socket, ticket);
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal(socket.sent.length, 0);
  assert.equal(r.pipeline.started.length, 0);
  await waitFor(() => slotCount(r.store) === 0, 'abort');
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
});

void test('F: a start that commits after midnight is refused and charges nothing', async () => {
  const r = midnightRig();
  const ticket = await mintTicketFor(r);
  r.clock.t += 1_000;
  r.store.core.onCommit = (paths) => {
    if (!paths.includes('slots')) return;
    r.clock.t += 2_000;
    r.store.core.onCommit = undefined;
  };
  const socket = new FakeSocket(r.pipeline.events);
  await open(r, socket, ticket);
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.deepEqual(calls(r), { caller: 0, global: 0 });
  assert.deepEqual(calls(r, D2), { caller: 0, global: 0 });
});

void test('F: a confirm that commits after midnight ends the call and leaves today untouched', async () => {
  const r = midnightRig();
  const ticket = await mintTicketFor(r);
  r.clock.t += 1_000;
  r.store.core.onCommit = (paths) => {
    if (!paths.some((p) => p.startsWith('days/'))) return;
    r.clock.t += 2_000;
    r.store.core.onCommit = undefined;
  };
  const socket = new FakeSocket(r.pipeline.events);
  await open(r, socket, ticket);
  await waitFor(() => socket.closeInfo !== null, 'day change close');
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'day_changed' });
  assert.deepEqual(r.pipeline.stops, ['day_changed']);
  assert.deepEqual(calls(r, D2), { caller: 0, global: 0 });
  assert.deepEqual(calls(r), { caller: 1, global: 1 });
  await waitFor(() => slotCount(r.store) === 0, 'release');
  for (let i = 0; i < 3; i += 1) {
    const live = await startCall(r);
    assert.equal(live.closeInfo, null);
    live.clientClose();
    await waitFor(() => slotCount(r.store) === 0, 'release');
  }
  assert.deepEqual(calls(r, D2), { caller: 3, global: 3 });
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 429);
});

void test('G: a timer that cannot be scheduled ends the call at once', async () => {
  const r = rig();
  const socket = await startCall(r);
  r.scheduler.throwOnSet = true;
  await r.scheduler.advance(20_000);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
  assert.deepEqual(r.pipeline.stops, ['unavailable']);
  assert.equal(r.scheduler.timers.length, 0);
});

void test('P2: the advertised ticket expiry is the stored one', async () => {
  const r = rig();
  r.store.core.onCommit = (paths) => {
    if (!paths.some((p) => p.startsWith('reservations/'))) return;
    r.clock.t += 2_500;
    r.store.core.onCommit = undefined;
  };
  const start = r.clock.t;
  const response = await callToken(r, { bearer: 'idtoken-alice' });
  const body = (await response.json()) as { expiresAt: string };
  const key = must([...r.store.core.data.keys()].find((k) => k.startsWith('reservations/')));
  const stored = r.store.peek(key) as { expiresAtMs: number };
  assert.equal(stored.expiresAtMs, start + 60_000);
  assert.equal(body.expiresAt, new Date(stored.expiresAtMs).toISOString());
});
