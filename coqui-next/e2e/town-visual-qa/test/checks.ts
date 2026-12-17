import assert from 'node:assert/strict';
import type { Page } from 'playwright';
import { pickCorner, send, settle, snapshot, switchRoom, waitReady } from './browser.ts';
import { HIT_LIMIT, RESOURCE_ROOMS, RESOURCE_SWAP_COUNT, type CORNERS } from './cases.ts';
import type { Observation } from './host.ts';

type Corner = typeof CORNERS[number];
type Probe = Observation['probes'][number];
type Door = Observation['canonicalDoors'][number];
type Marker = Observation['markers'][number];
export type Angles = { corner: Corner; probes: readonly Probe[] }[];
export interface Finding {
  code: string;
  sceneId: string;
  targetId?: string;
  message: string;
}

export function checkAngles(
  sceneId: string, angles: Angles, markers: readonly Marker[] = [], requirePick = true,
): Finding[] {
  const groups = new Map<string, { corner: Corner; probe: Probe }[]>();
  for (const { corner, probes } of angles) {
    assert(probes.length, `${sceneId}/${corner} reported no targets`);
    for (const probe of probes) {
      const id = `${probe.target.kind}:${probe.target.id}`;
      const previous = groups.get(id) ?? [];
      previous.push({ corner, probe });
      groups.set(id, previous);
    }
  }
  return [...groups].flatMap(([targetId, samples]) => {
    const findings: Finding[] = [];
    if (samples.length !== angles.length || samples.some(({ probe }) =>
      probe.drift === null || !Number.isFinite(probe.drift))) {
      findings.push({ code: 'E_TARGET_MISSING', sceneId, targetId, message: 'Missing rendered proxy or angle sample' });
      return findings;
    }
    for (const { corner, probe } of samples) {
      if (probe.drift !== null && probe.drift > HIT_LIMIT) {
        findings.push({
          code: 'E_HITBOX_DRIFT', sceneId, targetId,
          message: `${corner}: ${probe.drift.toFixed(2)} CSS px (max ${String(HIT_LIMIT)}), expected ${JSON.stringify(probe.expected)}, proxy ${JSON.stringify(probe.proxy)}`,
        });
      }
    }
    const marker = targetId.startsWith('item:') ? markers.find((entry) => `item:${entry.targetId}` === targetId) : undefined;
    if (marker && requirePick && marker.occupantRole !== marker.expectedRole) {
      findings.push({
        code: 'E_NPC_MARKER_IDENTITY', sceneId, targetId,
        message: `${marker.itemId} teaches "${marker.lemma}" (role ${marker.expectedRole ?? 'unmapped'}) ` +
          `but its hidden marker resolves to actor "${marker.occupant}" (role ${marker.occupantRole})`,
      });
    }
    if (requirePick && !samples.some(({ probe }) => {
      const hit = marker ? probe.occupantHit : probe.hit;
      return hit !== null && hit.distance <= HIT_LIMIT;
    })) {
      findings.push({
        code: 'E_PICK_MISMATCH', sceneId, targetId,
        message: `No matching production pick within ${String(HIT_LIMIT)} CSS px of canonical center or faces. ` +
          samples.map(({ corner, probe }) => `${corner} ${probe.expected.visible ? JSON.stringify(probe.centerPick) : 'offscreen'}`).join('; '),
      });
    }
    return findings;
  });
}

export async function inspect(page: Page, corner: Corner) {
  await pickCorner(page, corner);
  await send(page, { kind: 'inspect' });
  return snapshot(page);
}

function hits(angles: Angles) {
  return angles.flatMap(({ corner, probes }) => probes.flatMap(({ target, hit }) =>
    hit ? [{ corner, target, hit }] : []));
}

function tapCount(state: Observation) {
  return state.events.filter(({ type }) => type === 'tap').length;
}

export async function checkPointer(page: Page, state: Observation) {
  const sample = state.probes.find(({ target, hit }) => target.kind === 'item' && hit !== null &&
    hit.x >= 25 && hit.x < state.canvas.width && hit.y >= 0 && hit.y < state.canvas.height);
  assert(sample?.hit, 'No independently picked target for pointer control');
  const { hit, target } = sample;
  const before = tapCount(await snapshot(page));
  await page.mouse.click(hit.x, hit.y);
  const tapped = await snapshot(page);
  assert.equal(tapCount(tapped), before + 1, 'Positive mouse tap was lost or duplicated');
  const tap = tapped.events.findLast((event) => event.type === 'tap');
  assert.deepEqual(tap?.target, target);

  const drags = [8, 25];
  for (const distance of drags) {
    // End on the independently verified target. Even a drag that releases over
    // a valid target must produce no tap, including at the 8 CSS px threshold.
    await page.mouse.move(hit.x - distance, hit.y);
    await page.mouse.down();
    await page.mouse.move(hit.x, hit.y, { steps: 4 });
    await page.mouse.up();
    await settle(page, 2);
    assert.equal(tapCount(await snapshot(page)), before + 1, `${String(distance)}px drag produced a tap`);
  }
  return { target, point: hit, drags };
}

function expectedDestination(door: Door) {
  if (door.targetKind === 'townMap') return 'townMap';
  assert(door.targetRoomId, `${door.id} has no canonical room destination`);
  return door.targetRoomId;
}

async function checkDestination(
  page: Page, start: Observation, door: Door, via: 'tap' | 'walk',
) {
  const from = start.roomId;
  const walkTarget = start.stageDoors.find(({ id }) => id === door.id)?.walkTo;
  assert(from && walkTarget, 'Missing source or canonical walkTo');
  const destination = expectedDestination(door);
  await page.waitForFunction((after) => window.__COQUI_QA__?.events.slice(after)
    .some(({ type }) => type === 'completed' || type === 'rejected'), start.events.length, { timeout: 25_000 });
  const completed = await snapshot(page);
  assert(completed.walkArrival, `Door walk failed: ${JSON.stringify(completed.events.slice(start.events.length))}`);
  const { player, requestId, requested } = completed.walkArrival;
  const replies = completed.events.slice(start.events.length).filter((event) =>
    (event.type === 'completed' || event.type === 'rejected') && event.requestId === requestId);
  assert.deepEqual(replies, [{ type: 'completed', requestId }]);
  assert.deepEqual(requested, walkTarget, 'Walk command was sent to the wrong point');
  assert(Math.hypot(player.x - walkTarget.x, player.z - walkTarget.z) <= 0.05,
    `Player missed canonical ${door.id} walkTo: ${JSON.stringify(completed.walkArrival)}`);
  assert.deepEqual(completed.transition, { doorId: door.id, from, destination, via });
  assert.equal(tapCount(completed), tapCount(start) + Number(via === 'tap'));
  if (via === 'tap') {
    const tap = completed.events.findLast((event) => event.type === 'tap');
    assert.deepEqual(tap?.target, { kind: 'doorway', id: door.id });
  }

  if (destination === 'townMap') {
    assert.equal(completed.roomId, null);
    await switchRoom(page, from);
    const reentry = await snapshot(page);
    assert.equal(reentry.readySerial, completed.readySerial, 'Same-room re-entry rebuilt the room');
    assert.equal(reentry.stats.roomSwitches, completed.stats.roomSwitches);
    return { destination, walkArrival: completed.walkArrival, sameRoomReentry: true };
  }
  await waitReady(page, destination);
  const state = await snapshot(page);
  assert.equal(state.roomId, destination);
  const reciprocal = state.canonicalDoors.filter((candidate) => candidate.targetRoomId === from);
  assert.equal(reciprocal.length, 1, `${destination} must have one canonical reciprocal doorway to ${from}`);
  const entry = state.stageDoors.find(({ id }) => id === reciprocal[0]?.id);
  assert(entry && state.player, 'Missing canonical reciprocal entry or destination player');
  assert(Math.hypot(state.player.x - entry.arrival.x, state.player.z - entry.arrival.z) <= 0.05,
    `Destination player missed reciprocal ${entry.id} arrival`);
  return { destination, walkArrival: completed.walkArrival, reciprocal: { id: entry.id, arrival: entry.arrival, player: state.player } };
}

export async function checkDoorTap(page: Page, room: string, door: Door, angles: Angles) {
  await switchRoom(page, room);
  await send(page, { kind: 'inspect' });
  const current = await snapshot(page);
  const doorHit = (state: Observation) =>
    state.probes.find(({ target }) => target.kind === 'doorway' && target.id === door.id)?.hit;
  let point = doorHit(current);
  if (!point && current.supportsCornerTurn) {
    for (const { corner } of hits(angles).filter(({ target }) => target.kind === 'doorway' && target.id === door.id)) {
      point = doorHit(await inspect(page, corner));
      if (point) break;
    }
  }
  assert(point, `No verified raycast sample for ${door.id} with production camera controls`);
  const start = await snapshot(page);
  await page.mouse.click(point.x, point.y);
  const clicked = await snapshot(page);
  const tap = clicked.events.slice(start.events.length).find((event) => event.type === 'tap');
  assert.deepEqual(tap?.target, { kind: 'doorway', id: door.id }, 'Browser doorway tap did not hit its target');
  const result = await checkDestination(page, start, door, 'tap');
  return { doorId: door.id, point, corner: start.camera.corner, ...result };
}

export async function checkWalk(page: Page, room: string, door: Door) {
  await switchRoom(page, room);
  const start = await snapshot(page);
  const point = start.stageDoors.find(({ id }) => id === door.id)?.walkTo;
  assert(point && start.player, 'Missing canonical walkTo or player');
  assert(Math.hypot(start.player.x - point.x, start.player.z - point.z) > 0.1, 'Walk-in control already at destination');
  await send(page, { kind: 'walk', doorId: door.id, point });
  const result = await checkDestination(page, start, door, 'walk');
  return { doorId: door.id, ...result };
}

export async function checkContext(page: Page, room: string) {
  await switchRoom(page, room);
  await send(page, { kind: 'inspect' });
  const before = await snapshot(page);
  const target = before.probes.find((probe) => probe.hit !== null)?.target;
  assert(target, 'No pre-loss raycast control');
  await send(page, { kind: 'lose' });
  await page.waitForFunction(() => {
    const qa = window.__COQUI_QA__;
    return qa?.context.lost && qa.context.currentlyLost && qa.events.some(({ type }) => type === 'contextLost');
  }, null, { timeout: 12_000 });
  const lost = await snapshot(page);
  assert.equal(lost.stats.contextLostCount, before.stats.contextLostCount + 1);
  await settle(page);
  assert.equal((await snapshot(page)).frames, lost.frames, 'Stage drew into a lost context');
  await send(page, { kind: 'restore' });
  await page.waitForFunction((frames) => {
    const qa = window.__COQUI_QA__;
    return qa?.context.restored && qa.context.currentlyLost === false && qa.frames > frames &&
      qa.stats.draws > 0 && qa.events.some(({ type }) => type === 'contextRestored');
  }, lost.frames, { timeout: 15_000 });
  await send(page, { kind: 'inspect' });
  const restored = await snapshot(page);
  assert.equal(restored.stats.currentSceneId, room);
  assert(restored.probes.some((probe) => probe.target.kind === target.kind &&
    probe.target.id === target.id && probe.hit !== null && probe.drift !== null && probe.drift <= HIT_LIMIT),
  'Restored context did not draw and pick the pre-loss target');
  return { room, target, lostFrames: lost.frames, restoredFrames: restored.frames };
}

function resourceCounts({ stats }: Observation) {
  return { geometries: stats.geometries, textures: stats.textures };
}

export async function checkResources(page: Page) {
  const [home, other] = RESOURCE_ROOMS;
  await switchRoom(page, other);
  await switchRoom(page, home);
  const original = await snapshot(page);
  const baseline = resourceCounts(original);
  assert(baseline.geometries > 0 && baseline.textures > 0, 'No real allocated room resources');
  const samples = [];
  for (let index = 0; index < RESOURCE_SWAP_COUNT; index += 1) {
    const id = index % 2 === 0 ? other : home;
    await switchRoom(page, id);
    const state = await snapshot(page);
    assert.equal(state.stats.roomSwitches, original.stats.roomSwitches + index + 1, 'Room switch did not rebuild the stage');
    const counts = resourceCounts(state);
    if (id === home) {
      assert.deepEqual(counts, baseline, `Same-room resource counts changed after switch ${String(index + 1)}`);
      samples.push({ index: index + 1, ...counts });
    }
  }
  await send(page, { kind: 'dispose' });
  await settle(page);
  const end = await snapshot(page);
  assert.equal(end.disposed, 1);
  assert.equal(end.canvas.attached, false);
  assert.equal(end.frames, end.disposedAtFrame, 'Renderer drew after disposal');
  assert.deepEqual(resourceCounts(end), { geometries: 0, textures: 0 });
  assert(end.events.some((event) => event.type === 'rejected' && event.requestId === 'after-dispose' &&
    event.reason === 'disposed'), 'Disposed renderer still accepted commands');
  return { baseline, samples, disposed: true, switches: RESOURCE_SWAP_COUNT };
}
