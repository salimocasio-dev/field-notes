import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DEFAULT_LIMITS } from '../src/wire.ts';
import {
  GOOD_BODY,
  START_MS,
  callToken,
  makeRig,
  mintTicketFor,
  seedUsers,
  slotCount,
  waitFor,
  startCall,
  type Rig,
} from './fakes.ts';

const MIDNIGHT = Date.UTC(2026, 11, 18);
const USERS = ['alice', 'bob', 'carol', 'dave', 'erin', 'frank', 'gina', 'hugo', 'ivan', 'jane'];

async function errorOf(response: Response): Promise<{ code: string; [key: string]: unknown }> {
  const body = (await response.json()) as { error: { code: string } };
  return body.error;
}

function rigWith(limits = DEFAULT_LIMITS): Rig {
  const rig = makeRig({ limits });
  seedUsers(rig, ...USERS);
  return rig;
}

async function fullCall(rig: Rig, name: string): Promise<void> {
  const socket = await startCall(rig, name);
  socket.clientClose();
  await waitFor(() => slotCount(rig.store) === 0, 'lease released');
}

void test('the 4th call of the day is 429 daily_limit_reached, then resets at 00:00 UTC', async () => {
  const rig = rigWith();
  for (let i = 0; i < 3; i += 1) await fullCall(rig, 'alice');
  const response = await callToken(rig, { bearer: 'idtoken-alice' });
  assert.equal(response.status, 429);
  assert.equal(response.headers.get('Retry-After'), String((MIDNIGHT - START_MS) / 1000));
  const error = await errorOf(response);
  assert.equal(error.code, 'daily_limit_reached');
  assert.equal(error['resetsAt'], new Date(MIDNIGHT).toISOString());
  assert.equal(error['dailyLimit'], 3);
  assert.equal(error['remainingToday'], 0);
  rig.clock.t = MIDNIGHT + 1000;
  assert.equal((await callToken(rig, { bearer: 'idtoken-alice' })).status, 200);
});

void test('a second ticket while one is reserved or active is 429 concurrent_call_active', async () => {
  const rig = rigWith();
  await mintTicketFor(rig, 'alice');
  const second = await callToken(rig, { bearer: 'idtoken-alice' });
  assert.equal(second.status, 429);
  assert.equal((await errorOf(second)).code, 'concurrent_call_active');
  const rig2 = rigWith();
  await startCall(rig2, 'alice');
  const active = await callToken(rig2, { bearer: 'idtoken-alice' });
  assert.equal((await errorOf(active)).code, 'concurrent_call_active');
});

void test('12 calls a day for everyone is 503 service_busy', async () => {
  const rig = rigWith();
  for (const name of ['alice', 'bob', 'carol', 'dave']) {
    for (let i = 0; i < 3; i += 1) await fullCall(rig, name);
  }
  const response = await callToken(rig, { bearer: 'idtoken-erin' });
  assert.equal(response.status, 503);
  assert.equal((await errorOf(response)).code, 'service_busy');
  assert.equal(response.headers.get('Retry-After'), String((MIDNIGHT - START_MS) / 1000));
});

void test('2 calls at once for everyone is 503 service_busy', async () => {
  const rig = rigWith();
  await mintTicketFor(rig, 'alice');
  await startCall(rig, 'bob');
  const response = await callToken(rig, { bearer: 'idtoken-carol' });
  assert.equal(response.status, 503);
  assert.equal((await errorOf(response)).code, 'service_busy');
  assert.equal(response.headers.get('Retry-After'), '60');
});

void test('the 11th token request is 429 and refused requests count', async () => {
  const rig = rigWith();
  for (let i = 0; i < 10; i += 1) {
    const response = await callToken(rig, { bearer: 'idtoken-alice', body: { ...GOOD_BODY, prompt: 'x' } });
    assert.equal(response.status, 400);
  }
  const eleventh = await callToken(rig, { bearer: 'idtoken-alice' });
  assert.equal(eleventh.status, 429);
  assert.equal((await errorOf(eleventh)).code, 'too_many_requests');
  assert.ok(eleventh.headers.get('Retry-After') !== null);
  rig.clock.t = MIDNIGHT + 1;
  assert.equal((await callToken(rig, { bearer: 'idtoken-alice' })).status, 200);
});

void test('an unused ticket expires after 60 s, frees the slot and counts no call', async () => {
  const rig = rigWith();
  await mintTicketFor(rig, 'alice');
  assert.equal((await callToken(rig, { bearer: 'idtoken-alice' })).status, 429);
  await rig.scheduler.advance(60_000);
  assert.equal((await callToken(rig, { bearer: 'idtoken-alice' })).status, 200);
  const doc = rig.store.peek('days/2026-12-17/callers/user:alice') as { calls: number };
  assert.equal(doc.calls, 0);
  assert.equal(rig.store.peek('days/2026-12-17/global'), undefined);
});

void test('race: ten users for the last concurrent slot give exactly one 200', async () => {
  const rig = rigWith({ ...DEFAULT_LIMITS, globalConcurrent: 1 });
  const responses = await Promise.all(USERS.map((name) => callToken(rig, { bearer: `idtoken-${name}` })));
  const statuses = responses.map((r) => r.status).sort();
  assert.deepEqual(statuses, [200, 503, 503, 503, 503, 503, 503, 503, 503, 503]);
});

void test('race: ten users for the last daily slot give exactly one 200', async () => {
  const rig = rigWith({ ...DEFAULT_LIMITS, globalConcurrent: 50 });
  await rig.store.runTransaction((tx) => {
    tx.set('days/2026-12-17/global', { calls: 11 });
    return Promise.resolve();
  });
  const responses = await Promise.all(USERS.map((name) => callToken(rig, { bearer: `idtoken-${name}` })));
  assert.equal(responses.filter((r) => r.status === 200).length, 1);
  assert.equal(responses.filter((r) => r.status === 503).length, 9);
});

void test('race: one user firing ten requests at once gets one ticket', async () => {
  const rig = rigWith();
  const responses = await Promise.all(Array.from({ length: 10 }, () => callToken(rig, { bearer: 'idtoken-alice' })));
  assert.equal(responses.filter((r) => r.status === 200).length, 1);
  assert.equal(responses.filter((r) => r.status === 429).length, 9);
});
