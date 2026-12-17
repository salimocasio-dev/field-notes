import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  APP_IDS,
  FakeSocket,
  GOOD_BODY,
  authMessage,
  callToken,
  makeRig,
  mintTicketFor,
  must,
  seedUsers,
  settle,
  slotCount,
  socketActive,
  waitFor,
  socketUrl,
  startCall,
  type Rig,
} from './fakes.ts';

function rig(): Rig {
  const r = makeRig();
  seedUsers(r, 'alice', 'bob', 'carol');
  return r;
}

const FAKE_TICKET = 'Z'.repeat(43);

async function openWith(r: Rig, ticket: string, message: string | null): Promise<FakeSocket> {
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  if (message !== null) socket.deliver(message);
  if (message !== null) await waitFor(() => socketActive(socket), 'socket outcome');
  await waitFor(() => r.store.core.inFlight === 0, 'store idle');
  return socket;
}

void test('malformed tickets close 4400 with no store access', async () => {
  const r = rig();
  for (const url of [
    'wss://calls.example.test/v1/call/ws',
    'wss://calls.example.test/v1/call/ws?ticket=short',
    `wss://calls.example.test/v1/call/ws?ticket=${FAKE_TICKET}&x=1`,
    `wss://calls.example.test/v1/call/ws?ticket=${FAKE_TICKET}&ticket=${FAKE_TICKET}`,
  ]) {
    const socket = new FakeSocket();
    r.relay.openCallSocket(url, socket);
    socket.deliver(authMessage(r));
    await waitFor(() => socket.closeInfo !== null, 'bad ticket close');
    assert.deepEqual(socket.closeInfo, { code: 4400, reason: 'bad_ticket' });
  }
  await settle();
  assert.equal(r.store.transactions, 0);
});

void test('an unknown ticket closes 4403', async () => {
  const r = rig();
  const socket = await openWith(r, FAKE_TICKET, authMessage(r));
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal(r.pipeline.started.length, 0);
});

void test('a reused ticket closes 4403', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const first = await openWith(r, ticket, authMessage(r));
  assert.equal(first.closeInfo, null);
  first.clientClose();
  await waitFor(() => slotCount(r.store) === 0, 'lease released');
  const second = await openWith(r, ticket, authMessage(r));
  assert.deepEqual(second.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal(r.pipeline.started.length, 1);
});

void test('a ticket used at 61 s closes 4403 and the slot is free', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  await r.scheduler.advance(61_000);
  const socket = await openWith(r, ticket, authMessage(r));
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
  const doc = r.store.peek('days/2026-12-17/callers/user:alice') as { calls: number };
  assert.equal(doc.calls, 0);
});

void test('no first message in 5 s closes 4401', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new FakeSocket();
  r.relay.openCallSocket(socketUrl(ticket), socket);
  await r.scheduler.advance(4_999);
  assert.equal(socket.closeInfo, null);
  await r.scheduler.advance(1);
  assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_timeout' });
  assert.equal(r.scheduler.timers.length, 0);
});

void test('wrong first messages close 4401', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const good = JSON.parse(authMessage(r)) as Record<string, unknown>;
  const bad = [
    '{not json',
    '[]',
    JSON.stringify({ ...good, type: 'hello' }),
    JSON.stringify({ ...good, extra: 1 }),
    JSON.stringify({ type: 'auth', credential: 'idtoken-alice' }),
    JSON.stringify({ ...good, credential: 5 }),
    JSON.stringify({ ...good, appCheck: '' }),
  ];
  for (const message of bad) {
    const socket = await openWith(r, ticket, message);
    assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_failed' }, message);
  }
  assert.equal(r.pipeline.started.length, 0);
  const ok = await openWith(r, ticket, authMessage(r));
  assert.equal(ok.closeInfo, null);
});

void test('a second message before auth finishes closes 4401', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  socket.deliver(authMessage(r));
  await waitFor(() => socket.closeInfo !== null, 'second message close');
  await settle();
  assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_failed' });
  assert.equal(r.pipeline.started.length, 0);
  socket.deliver(authMessage(r));
  await settle();
  assert.equal(socket.sent.length, 0);
});

void test('another caller is refused 4403 and the owner can still use the ticket', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r, 'alice');
  const thief = await openWith(r, ticket, authMessage(r, 'bob'));
  assert.deepEqual(thief.closeInfo, { code: 4403, reason: 'ticket_refused' });
  assert.equal(r.pipeline.started.length, 0);
  const owner = await openWith(r, ticket, authMessage(r, 'alice'));
  assert.equal(owner.closeInfo, null);
  assert.equal(r.pipeline.started.length, 1);
});

void test('a different app id with the owner credential is refused 4403', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r, 'alice');
  const socket = await openWith(r, ticket, authMessage(r, 'alice', APP_IDS.ios));
  assert.deepEqual(socket.closeInfo, { code: 4403, reason: 'ticket_refused' });
});

void test('bad credential, reused App Check token and provider outage', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const consumed = must([...r.appCheck.consumed][0]);
  const reused = await openWith(r, ticket, JSON.stringify({ type: 'auth', credential: 'idtoken-alice', appCheck: consumed }));
  assert.deepEqual(reused.closeInfo, { code: 4401, reason: 'auth_failed' });
  const badCred = await openWith(r, ticket, JSON.stringify({ type: 'auth', credential: 'nope', appCheck: r.appCheck.mint(APP_IDS.web) }));
  assert.deepEqual(badCred.closeInfo, { code: 4401, reason: 'auth_failed' });
  r.appCheck.throwing = true;
  const down = await openWith(r, ticket, authMessage(r));
  assert.deepEqual(down.closeInfo, { code: 1011, reason: 'unavailable' });
  r.appCheck.throwing = false;
  const store = rig();
  const t2 = await mintTicketFor(store);
  store.store.offline = true;
  const offline = await openWith(store, t2, authMessage(store));
  assert.deepEqual(offline.closeInfo, { code: 1011, reason: 'unavailable' });
});

void test('success: ready, one counted call, a lease, server-side job and words', async () => {
  const r = rig();
  const socket = await startCall(r, 'alice', { language: 'es', placeId: 'casa', callId: 'casa_main', wordsHeard: ['HOLA'] });
  assert.equal(socket.closeInfo, null);
  assert.deepEqual(socket.sent.map((s) => JSON.parse(s) as unknown), [{ type: 'ready', maxDurationSeconds: 420 }]);
  const started = must(r.pipeline.started[0]);
  assert.equal(started.callerId, 'user:alice');
  assert.equal(started.appId, APP_IDS.web);
  assert.equal(started.job, 'Ask Danny for help at home');
  assert.equal(started.opening, 'Hola, soy Danny');
  assert.equal(started.maxDurationSeconds, 420);
  assert.deepEqual(started.wordsHeard, ['Hola']);
  assert.equal(started.wordsOpen.length, 7);
  const caller = r.store.peek('days/2026-12-17/callers/user:alice') as { calls: number };
  assert.equal(caller.calls, 1);
  assert.deepEqual(r.store.peek('days/2026-12-17/global'), { calls: 1 });
  const slots = r.store.peek('slots') as { entries: Array<{ kind: string; callerId: string }> };
  assert.equal(slots.entries.length, 1);
  assert.equal(must(slots.entries[0]).kind, 'lease');
});

void test('time limit: goodbye at the limit, close 15 s later, pipeline stopped first', async () => {
  const r = rig();
  const socket = await startCall(r, 'alice', { ...GOOD_BODY, callId: 'casa_short' });
  await r.scheduler.advance(299_000);
  assert.equal(socket.sent.length, 1);
  await r.scheduler.advance(1_000);
  assert.deepEqual(JSON.parse(must(socket.sent[1])), { type: 'goodbye' });
  assert.equal(socket.closeInfo, null);
  await r.scheduler.advance(14_999);
  assert.equal(socket.closeInfo, null);
  await r.scheduler.advance(1);
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'time_limit' });
  assert.deepEqual(r.pipeline.events, ['pipeline-stop', 'socket-close']);
  assert.deepEqual(r.pipeline.stops, ['time_limit']);
  assert.equal(r.scheduler.timers.length, 0);
  const slots = r.store.peek('slots') as { entries: unknown[] };
  assert.equal(slots.entries.length, 0);
});

void test('turn 101 ends the call; end is idempotent', async () => {
  const r = rig();
  const socket = await startCall(r);
  const control = must(r.pipeline.controls[0]);
  for (let i = 0; i < 100; i += 1) control.recordTurn();
  assert.equal(socket.closeInfo, null);
  control.recordTurn();
  assert.deepEqual(socket.closeInfo, { code: 1000, reason: 'turn_limit' });
  control.end('again');
  control.recordTurn();
  socket.clientClose();
  assert.deepEqual(r.pipeline.stops, ['turn_limit']);
});

void test('a client close stops the pipeline and releases the slot', async () => {
  const r = rig();
  const socket = await startCall(r);
  socket.clientClose();
  await waitFor(() => r.pipeline.stops.length > 0 && slotCount(r.store) === 0, 'client close handled');
  assert.deepEqual(r.pipeline.stops, ['client_closed']);
  assert.equal(socket.closeInfo, null);
  assert.equal((await callToken(r, { bearer: 'idtoken-alice' })).status, 200);
});

void test('the lease is renewed every 20 s', async () => {
  const r = rig();
  await startCall(r);
  const expiry = (): number => {
    const slots = r.store.peek('slots') as { entries: Array<{ expiresAtMs: number }> };
    return must(slots.entries[0]).expiresAtMs;
  };
  const first = expiry();
  await r.scheduler.advance(20_000);
  assert.equal(expiry(), first + 20_000);
  await r.scheduler.advance(20_000);
  assert.equal(expiry(), first + 40_000);
});
