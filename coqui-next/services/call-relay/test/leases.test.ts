import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createQuota } from '../src/quota.ts';
import { DEFAULT_LIMITS } from '../src/wire.ts';
import {
  FakeAppCheck,
  FakeIdTokens,
  FakeScheduler,
  MarkedRandom,
  MemoryStore,
  callToken,
  makeRig,
  must,
  seedUsers,
  settle,
  startCall,
} from './fakes.ts';

interface Slots {
  entries: Array<{ kind: string; id: string; expiresAtMs: number; callerId: string }>;
}

void test('store offline mid-call: closed 5 s before the confirmed expiry, new call only after it', async () => {
  const rig = makeRig();
  seedUsers(rig, 'alice');
  const socket = await startCall(rig);
  const start = rig.clock.t;
  await rig.scheduler.advance(20_000);
  const confirmed = (rig.store.peek('slots') as Slots).entries[0];
  const expiry = must(confirmed).expiresAtMs;
  assert.equal(expiry, start + 80_000);
  rig.store.offline = true;
  let closedAt = -1;
  for (let i = 0; i < 70 && closedAt < 0; i += 1) {
    await rig.scheduler.advance(1_000);
    if (socket.closeInfo !== null) closedAt = rig.clock.t;
  }
  assert.equal(closedAt, expiry - 5_000);
  assert.ok(closedAt < expiry);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'lease_unconfirmed' });
  assert.deepEqual(rig.pipeline.events, ['pipeline-stop', 'socket-close']);
  rig.store.offline = false;
  const early = await callToken(rig, { bearer: 'idtoken-alice' });
  assert.equal(early.status, 429);
  await rig.scheduler.advance(expiry - rig.clock.t);
  assert.equal((await callToken(rig, { bearer: 'idtoken-alice' })).status, 200);
});

void test('a failed renewal keeps the call until the last confirmed expiry minus 5 s', async () => {
  const rig = makeRig();
  seedUsers(rig, 'alice');
  const socket = await startCall(rig);
  rig.store.offline = true;
  await rig.scheduler.advance(54_000);
  assert.equal(socket.closeInfo, null);
  await rig.scheduler.advance(1_000);
  assert.equal(socket.closeReason(), 'lease_unconfirmed');
});

void test('a lost lease stops the call at once', async () => {
  const rig = makeRig();
  seedUsers(rig, 'alice');
  const socket = await startCall(rig);
  await rig.store.runTransaction((tx) => {
    tx.set('slots', { entries: [] });
    return Promise.resolve();
  });
  await rig.scheduler.advance(20_000);
  assert.deepEqual(socket.closeInfo, { code: 1011, reason: 'lease_lost' });
  assert.deepEqual(rig.pipeline.stops, ['lease_lost']);
});

void test('two instances: a late renew and release from the old call never touch the new lease', async () => {
  const clockRig = makeRig();
  const idTokens = new FakeIdTokens();
  const appCheck = new FakeAppCheck();
  const storeA = new MemoryStore();
  const storeB = storeA.fork();
  const schedulerA = new FakeScheduler(clockRig.clock);
  const schedulerB = new FakeScheduler(clockRig.clock);
  const a = makeRig({ clock: clockRig.clock, scheduler: schedulerA, store: storeA, idTokens, appCheck, random: new MarkedRandom('', 1) });
  const b = makeRig({ clock: clockRig.clock, scheduler: schedulerB, store: storeB, idTokens, appCheck, random: new MarkedRandom('', 2) });
  seedUsers(a, 'alice');
  const socketA = await startCall(a);
  const leaseA = must((storeA.peek('slots') as Slots).entries[0]);
  storeA.offline = true;
  await schedulerB.advance(61_000);
  assert.equal(socketA.closeInfo, null);
  const socketB = await startCall(b);
  assert.equal(socketB.closeInfo, null);
  const leaseB = must((storeB.peek('slots') as Slots).entries[0]);
  assert.notEqual(leaseB.id, leaseA.id);
  storeA.offline = false;
  await schedulerA.advance(1);
  assert.equal(socketA.closeReason(), 'lease_lost');
  const after = (storeB.peek('slots') as Slots).entries;
  assert.equal(after.length, 1);
  assert.deepEqual(must(after[0]), leaseB);
  const quota = createQuota(storeA, DEFAULT_LIMITS, new MarkedRandom());
  assert.deepEqual(await quota.renewLease(leaseA.id, 'user:alice', rig2Now(b)), { kind: 'lost' });
  assert.deepEqual(await quota.renewLease(leaseB.id, 'user:bob', rig2Now(b)), { kind: 'lost' });
  await quota.releaseLease(leaseA.id, 'user:alice', rig2Now(b));
  await quota.releaseLease(leaseB.id, 'user:bob', rig2Now(b));
  assert.deepEqual(must((storeB.peek('slots') as Slots).entries[0]), leaseB);
  await settle();
});

function rig2Now(rig: { clock: { now(): number } }): number {
  return rig.clock.now();
}
