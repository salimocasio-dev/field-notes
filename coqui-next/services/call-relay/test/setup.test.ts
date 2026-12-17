import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  FakeSocket,
  authMessage,
  makeRig,
  mintTicketFor,
  seedUsers,
  slotCount,
  socketActive,
  socketUrl,
  waitFor,
  type Rig,
} from './fakes.ts';

class QueuedSocket extends FakeSocket {
  queued = '';
  mode: 'deliver_then_throw' | 'listen_then_throw' | 'close_throws' | 'deliver_ok' = 'deliver_ok';
  override onMessage(fn: (text: string) => void): void {
    if (this.mode === 'close_throws') {
      super.onMessage(fn);
      return;
    }
    super.onMessage(fn);
    if (this.mode === 'deliver_then_throw' || this.mode === 'deliver_ok') fn(this.queued);
    if (this.mode !== 'deliver_ok') throw new Error('listener registration failed');
  }
  override onClose(fn: () => void): void {
    if (this.mode === 'close_throws') throw new Error('close registration failed');
    super.onClose(fn);
  }
}

function rig(): Rig {
  const r = makeRig();
  seedUsers(r, 'alice');
  return r;
}

function counts(r: Rig): { caller: number; global: number } {
  const caller = r.store.peek('days/2026-12-17/callers/user:alice') as { calls: number } | undefined;
  const global = r.store.peek('days/2026-12-17/global') as { calls: number } | undefined;
  return { caller: caller === undefined ? 0 : caller.calls, global: global === undefined ? 0 : global.calls };
}

async function assertFailedClosed(r: Rig, socket: FakeSocket, before: number): Promise<void> {
  await new Promise((resolve) => setTimeout(resolve, 30));
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'unavailable' });
  assert.equal(socket.sent.length, 0);
  assert.equal(r.store.transactions, before);
  assert.deepEqual(counts(r), { caller: 0, global: 0 });
  assert.equal(r.pipeline.started.length, 0);
  assert.equal(r.scheduler.timers.length, 0);
}

async function prepare(r: Rig, mode: QueuedSocket['mode']): Promise<{ socket: QueuedSocket; ticket: string }> {
  const ticket = await mintTicketFor(r);
  const socket = new QueuedSocket(r.pipeline.events);
  socket.mode = mode;
  socket.queued = authMessage(r);
  return { socket, ticket };
}

void test('a listener registration that delivers a valid frame and then throws fails closed', async () => {
  const r = rig();
  const { socket, ticket } = await prepare(r, 'deliver_then_throw');
  const before = r.store.transactions;
  assert.doesNotThrow(() => {
    r.relay.openCallSocket(socketUrl(ticket), socket);
  });
  await assertFailedClosed(r, socket, before);
});

void test('a valid frame arriving after a failed listener registration never starts a call', async () => {
  const r = rig();
  const { socket, ticket } = await prepare(r, 'listen_then_throw');
  const before = r.store.transactions;
  assert.doesNotThrow(() => {
    r.relay.openCallSocket(socketUrl(ticket), socket);
  });
  socket.deliver(authMessage(r));
  await assertFailedClosed(r, socket, before);
});

void test('a close registration that throws fails closed', async () => {
  const r = rig();
  const { socket, ticket } = await prepare(r, 'close_throws');
  const before = r.store.transactions;
  assert.doesNotThrow(() => {
    r.relay.openCallSocket(socketUrl(ticket), socket);
  });
  socket.deliver(authMessage(r));
  await assertFailedClosed(r, socket, before);
});

void test('a logger that throws on the open event fails closed', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  r.logger.throwOn = 'call_ws_open';
  const socket = new FakeSocket(r.pipeline.events);
  const before = r.store.transactions;
  assert.doesNotThrow(() => {
    r.relay.openCallSocket(socketUrl(ticket), socket);
  });
  socket.deliver(authMessage(r));
  await assertFailedClosed(r, socket, before);
});

void test('a logger that throws later does not break the call or its teardown', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  r.logger.throwOn = 'call_started';
  const socket = new FakeSocket(r.pipeline.events);
  r.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(r));
  await waitFor(() => socketActive(socket) && r.store.core.inFlight === 0, 'call');
  assert.equal(socket.closeInfo, null);
  r.logger.throwOn = 'call_ended';
  socket.clientClose();
  await waitFor(() => slotCount(r.store) === 0, 'released');
});

void test('a frame delivered during a successful registration starts the call normally', async () => {
  const r = rig();
  const { socket, ticket } = await prepare(r, 'deliver_ok');
  r.relay.openCallSocket(socketUrl(ticket), socket);
  await waitFor(() => socketActive(socket), 'ready');
  await waitFor(() => r.store.core.inFlight === 0 && counts(r).caller === 1, 'charged');
  assert.equal(socket.closeInfo, null);
  assert.deepEqual(JSON.parse(socket.sent[0] ?? '{}'), { type: 'ready', maxDurationSeconds: 420 });
  assert.deepEqual(counts(r), { caller: 1, global: 1 });
});

void test('a second frame delivered during registration is refused once setup completes', async () => {
  const r = rig();
  const ticket = await mintTicketFor(r);
  const socket = new QueuedSocket(r.pipeline.events);
  socket.mode = 'deliver_ok';
  socket.queued = authMessage(r);
  const original = socket.onMessage.bind(socket);
  socket.onMessage = (fn) => {
    original(fn);
    fn(authMessage(r));
  };
  r.relay.openCallSocket(socketUrl(ticket), socket);
  await waitFor(() => socket.closeInfo !== null, 'refused');
  assert.deepEqual(socket.closeInfo, { code: 4401, reason: 'auth_failed' });
  assert.equal(r.pipeline.started.length, 0);
});
