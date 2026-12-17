import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  APP_IDS,
  FakeClock,
  FakeSocket,
  WEB_ORIGIN,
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

const DAY = '2026-12-17';

function rig(): Rig {
  const r = makeRig();
  seedUsers(r, 'alice', 'bob');
  return r;
}

function charged(r: Rig, day = DAY): { caller: number; global: number } {
  const caller = r.store.peek(`days/${day}/callers/user:alice`) as { calls: number } | undefined;
  const global = r.store.peek(`days/${day}/global`) as { calls: number } | undefined;
  return { caller: caller === undefined ? 0 : caller.calls, global: global === undefined ? 0 : global.calls };
}

async function seed(r: Rig, path: string, value: unknown): Promise<void> {
  await r.store.runTransaction((tx) => {
    tx.set(path, value);
    return Promise.resolve();
  });
}

async function openAndAuth(r: Rig, ticket: string): Promise<FakeSocket> {
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  await waitFor(() => socketActive(socket), 'socket outcome');
  await waitFor(() => r.store.core.inFlight === 0, 'store idle');
  return socket;
}

void test('a pipeline that throws on start refunds the call and frees the slot', async () => {
  const r = rig();
  r.pipeline.throwOnStart = true;
  const socket = await startCall(r);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'pipeline_error' });
  assert.equal(socket.sent.length, 0);
  await waitFor(() => slotCount(r.store) === 0, 'abort');
  assert.deepEqual(charged(r), { caller: 0, global: 0 });
  r.pipeline.throwOnStart = false;
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
});

void test('an auth timeout while the start transaction is in flight refunds it', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  let release: () => void = () => undefined;
  r.store.core.gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  await waitFor(() => r.store.core.inFlight > 0, 'transaction started');
  await r.scheduler.advance(5_000);
  assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_timeout' });
  r.store.core.gate = undefined;
  release();
  await waitFor(() => slotCount(r.store) === 0 && r.store.core.inFlight === 0, 'refund');
  assert.deepEqual(charged(r), { caller: 0, global: 0 });
  assert.equal(r.pipeline.started.length, 0);
});

void test('a catalog miss refunds the call', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const path = must([...r.store.core.data.keys()].find((k) => k.startsWith('reservations/')));
  const doc = r.store.peek(path) as Record<string, unknown>;
  await seed(r, path, { ...doc, callId: 'gone' });
  const socket = await openAndAuth(r, ticket);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
  await waitFor(() => slotCount(r.store) === 0, 'abort');
  assert.deepEqual(charged(r), { caller: 0, global: 0 });
});

void test('a pipeline that ends itself during start is stopped, refunded and never ready', async () => {
  const r = rig();
  r.pipeline.endDuringStart = 'completed';
  const socket = await startCall(r);
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'completed' });
  assert.equal(socket.sent.length, 0);
  assert.deepEqual(r.pipeline.stops, ['completed']);
  assert.deepEqual(r.pipeline.events, ['pipeline-stop', 'socket-close']);
  assert.equal(r.scheduler.timers.length, 0);
  await waitFor(() => slotCount(r.store) === 0, 'abort');
  assert.deepEqual(charged(r), { caller: 0, global: 0 });
});

void test('pipeline end reasons are mapped to fixed values', async () => {
  const r = rig();
  const socket = await startCall(r);
  must(r.pipeline.controls[0]).end('MARKERREASON');
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'pipeline_ended' });
  assert.deepEqual(r.pipeline.stops, ['pipeline_ended']);
  for (const line of r.logger.lines) assert.ok(!line.includes('MARKERREASON'));
  const r2 = rig();
  const s2 = await startCall(r2);
  must(r2.pipeline.controls[0]).end('learner_left');
  assert.deepEqual(s2.closeInfo, { code: 1000, reason: 'learner_left' });
});

void test('a stop that throws at the lease cutoff still closes and keeps the lease until it expires', async () => {
  const r = rig();
  const socket = await startCall(r);
  r.pipeline.throwOnStop = true;
  r.store.offline = true;
  await r.scheduler.advance(55_000);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'lease_unconfirmed' });
  assert.equal(r.scheduler.timers.length, 0);
  r.store.offline = false;
  assert.equal(slotCount(r.store), 1);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 429);
  await r.scheduler.advance(5_000);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
});

void test('a socket close that throws still releases the lease', async () => {
  const r = rig();
  const socket = await startCall(r);
  socket.throwOnClose = true;
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 101; i += 1) control.recordTurn();
  assert.deepEqual(r.pipeline.stops, ['turn_limit']);
  await waitFor(() => slotCount(r.store) === 0, 'release');
});

void test('a start transaction that finishes after the ticket expired is refused', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  r.clock.t += 59_000;
  r.store.core.onRead = () => {
    r.clock.t += 1_500;
    r.store.core.onRead = undefined;
  };
  const socket = await openAndAuth(r, ticket);
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal(socket.sent.length, 0);
  assert.equal(r.pipeline.started.length, 0);
  assert.equal(slotCount(r.store), 0);
  assert.deepEqual(charged(r), { caller: 0, global: 0 });
});

async function midnightRig(): Promise<Rig> {
  const clock = new FakeClock();
  clock.t = Date.UTC(2026, 11, 17, 23, 59, 59);
  const r = makeRig({ clock });
  seedUsers(r, 'alice');
  await seed(r, `days/${DAY}/callers/user:alice`, { calls: 2, tokenRequests: 0 });
  return r;
}

void test('a ticket redeemed after midnight is charged to the new day', async () => {
  const r = await midnightRig();
  const ticket = await mintTicketFor(r);
  r.clock.t += 2_000;
  const socket = await openAndAuth(r, ticket);
  assert.equal(socket.closeInfo, null);
  assert.deepEqual(charged(r), { caller: 2, global: 0 });
  assert.deepEqual(charged(r, '2026-12-18'), { caller: 1, global: 1 });
});

void test('a ticket redeemed after midnight is refused when the new day is full', async () => {
  const r = await midnightRig();
  const ticket = await mintTicketFor(r);
  await seed(r, 'days/2026-12-18/callers/user:alice', { calls: 3, tokenRequests: 0 });
  r.clock.t += 2_000;
  const socket = await openAndAuth(r, ticket);
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.deepEqual(charged(r), { caller: 2, global: 0 });
  assert.deepEqual(charged(r, '2026-12-18'), { caller: 3, global: 0 });
  assert.equal(slotCount(r.store), 0);
  const r2 = await midnightRig();
  const t2 = await mintTicketFor(r2);
  await seed(r2, 'days/2026-12-18/global', { calls: 12 });
  r2.clock.t += 2_000;
  const s2 = await openAndAuth(r2, t2);
  assert.deepEqual(s2.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.deepEqual(charged(r2, '2026-12-18'), { caller: 0, global: 12 });
});

void test('requests missing App Check still count toward the daily request limit', async () => {
  const r = rig();
  for (let i = 0; i < 10; i += 1) {
    const response = await callToken(r, { bearer: 'idtoken-alice', appCheck: null });
    assert.equal(response.status, 401);
  }
  const eleventh = await callToken(r, { bearer: 'idtoken-alice' });
  assert.equal(eleventh.status, 429);
  const body = (await eleventh.json()) as { error: { code: string } };
  assert.equal(body.error.code, 'too_many_requests');
});

void test('a streamed body over the cap is refused without being fully read', async () => {
  const r = rig();
  let pulled = 0;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      pulled += 1;
      if (pulled > 50) controller.close();
      else controller.enqueue(new TextEncoder().encode('x'.repeat(4096)));
    },
  });
  const init: RequestInit & { duplex: 'half' } = {
    method: 'POST',
    duplex: 'half',
    body: stream,
    headers: {
      Origin: WEB_ORIGIN,
      Authorization: 'Bearer idtoken-alice',
      'X-Firebase-AppCheck': r.appCheck.mint(APP_IDS.web),
    },
  };
  const response = await r.relay.handleHttp(new Request('https://calls.example.test/v1/call-token', init));
  assert.equal(response.status, 400);
  assert.ok(pulled < 20);
});

void test('an oversized first socket message is refused without parsing', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new FakeSocket();
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(JSON.stringify({ type: 'auth', credential: 'x'.repeat(9_000), appCheck: 'a' }));
  await waitFor(() => socket.closeInfo !== null, 'close');
  assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_failed' });
  assert.equal(r.pipeline.started.length, 0);
});
