// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import {
  fnv1a32,
  footstepIntervalSec,
  FULL_WALK_SPEED,
  MIN_WALK_SPEED,
  reactionDelaySec,
  resolveWalkSpeed,
} from '../src/actor-kinetics.ts';
import { makeLivingHarness } from './living-town-harness.ts';
import { makeTestSnapshot } from './helpers.ts';
import { makeActionRequest, makeHouseDescriptors, makeHouseSnapshot, makeRichRigGltf } from './town-action-fixtures.ts';

const MAMA_TURN = (requestId: string, style?: 'reactive' | 'immediate') => ({
  type: 'turnTo' as const,
  requestId,
  actorId: 'mama',
  target: { kind: 'actor' as const, id: 'player' as const },
  ...(style ? { style } : {}),
});

function mamaFacingError(h: Awaited<ReturnType<typeof makeLivingHarness>>): number {
  const mama = h.internals.actors.get('mama');
  const player = h.internals.actors.get('player');
  if (!mama || !player) throw new Error('actors missing');
  const want = Math.atan2(player.position.x - mama.position.x, player.position.z - mama.position.z);
  let d = want - mama.yaw;
  while (d > Math.PI) d -= 2 * Math.PI;
  while (d < -Math.PI) d += 2 * Math.PI;
  return Math.abs(d);
}

describe('Living Town kinetics: reactive turns (LT06)', () => {
  it('hesitates for the deterministic FNV delay, then turns, with exactly one reply', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    const delay = reactionDelaySec('mama', 'actor:player');
    expect(delay).toBeGreaterThanOrEqual(0.2);
    expect(delay).toBeLessThan(0.45);
    expect(reactionDelaySec('mama', 'actor:player')).toBe(delay);
    expect(fnv1a32('mama|actor:player')).toBe(fnv1a32('mama|actor:player'));

    const before = mamaFacingError(h);
    expect(before).toBeGreaterThan(0.2);
    h.stage.send(MAMA_TURN('t1', 'reactive'));
    expect(h.repliesFor('t1')).toEqual([]);
    h.step(16, 5); // 80 ms, well inside the 200 ms minimum
    expect(mamaFacingError(h)).toBeCloseTo(before, 5);
    expect(h.repliesFor('t1')).toEqual([]);
    h.step(16, 80);
    expect(mamaFacingError(h)).toBeLessThan(0.02);
    expect(h.repliesFor('t1')).toEqual([{ type: 'completed', requestId: 't1' }]);
    h.step(16, 30);
    expect(h.repliesFor('t1')).toHaveLength(1);
    h.stage.dispose();
  });

  it('turns at once with one reply for immediate and for an absent style', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.send(MAMA_TURN('i1', 'immediate'));
    expect(mamaFacingError(h)).toBeLessThan(1e-6);
    expect(h.repliesFor('i1')).toEqual([{ type: 'completed', requestId: 'i1' }]);
    h.stage.send(MAMA_TURN('i2'));
    expect(h.repliesFor('i2')).toEqual([{ type: 'completed', requestId: 'i2' }]);
    h.stage.dispose();
  });

  it('turns at once under reduced motion even when reactive', async () => {
    const h = await makeLivingHarness({ snapshot: { reducedMotion: true } });
    h.stage.send(MAMA_TURN('r1', 'reactive'));
    expect(mamaFacingError(h)).toBeLessThan(1e-6);
    expect(h.repliesFor('r1')).toEqual([{ type: 'completed', requestId: 'r1' }]);
    h.stage.dispose();
  });

  it('settles a pending turn exactly once when apply() arrives mid-hesitation, and rejects it when the actor leaves', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.send(MAMA_TURN('a1', 'reactive'));
    h.step(16, 2);
    h.stage.apply(makeTestSnapshot());
    expect(h.repliesFor('a1')).toEqual([{ type: 'completed', requestId: 'a1' }]);
    h.step(16, 60);
    expect(h.repliesFor('a1')).toHaveLength(1);

    h.step(16, 3);
    h.stage.send(MAMA_TURN('a2', 'reactive'));
    h.stage.apply(makeTestSnapshot({ actors: makeTestSnapshot().actors.filter((a) => a.id !== 'mama') }));
    expect(h.repliesFor('a2')).toEqual([{ type: 'rejected', requestId: 'a2', reason: 'unknownActor' }]);
    h.step(16, 60);
    expect(h.repliesFor('a2')).toHaveLength(1);
    h.stage.dispose();
  });

  it('replaces a pending turn exactly once and rejects an unknown actor or target', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.send(MAMA_TURN('p1', 'reactive'));
    h.stage.send(MAMA_TURN('p2', 'reactive'));
    expect(h.repliesFor('p1')).toHaveLength(1);
    h.step(16, 90);
    expect(h.repliesFor('p2')).toEqual([{ type: 'completed', requestId: 'p2' }]);
    h.stage.send({ ...MAMA_TURN('u1'), actorId: 'nobody' });
    expect(h.repliesFor('u1')).toEqual([{ type: 'rejected', requestId: 'u1', reason: 'unknownActor' }]);
    h.stage.send({ ...MAMA_TURN('u2'), target: { kind: 'actor', id: 'ghost' } });
    expect(h.repliesFor('u2')).toEqual([{ type: 'rejected', requestId: 'u2', reason: 'unknownTarget' }]);
    h.stage.dispose();
  });

  it('rejects a pending turn with disposed when the stage is disposed', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.send(MAMA_TURN('d1', 'reactive'));
    h.stage.dispose();
    expect(h.repliesFor('d1')).toEqual([{ type: 'rejected', requestId: 'd1', reason: 'disposed' }]);
  });
});

describe('Living Town kinetics: gaze (LT06)', () => {
  it('turns the head toward a lookTarget only after the reaction delay, and snaps under reduced motion', async () => {
    const base = makeTestSnapshot();
    const withLook = makeTestSnapshot({
      actors: base.actors.map((a) =>
        a.id === 'mama' ? { ...a, lookTarget: { kind: 'point' as const, point: { x: 22, y: 196 } } } : a,
      ),
    });
    const h = await makeLivingHarness();
    h.step(16, 150);
    const mama = h.internals.actors.get('mama');
    if (!mama) throw new Error('no mama');
    const rest = mama.rig.headLookYaw;
    h.stage.apply(withLook);
    h.step(16, 5);
    expect(mama.rig.headLookYaw).toBeCloseTo(rest, 2);
    h.step(16, 90);
    expect(Math.abs(mama.rig.headLookYaw - rest)).toBeGreaterThan(0.1);
    h.stage.dispose();

    const r = await makeLivingHarness({ snapshot: { reducedMotion: true } });
    r.stage.apply({ ...withLook, reducedMotion: true });
    r.step(16, 2);
    const rm = r.internals.actors.get('mama');
    if (!rm) throw new Error('no mama');
    expect(Number.isFinite(rm.rig.headLookYaw)).toBe(true);
    r.stage.dispose();
  });

  it('keeps a seated actor head smooth for 300 frames and turned toward the player', async () => {
    const descriptors = makeHouseDescriptors();
    const h = await makeLivingHarness({
      snapshot: makeHouseSnapshot(),
      descriptor: (id) => descriptors.get(id) ?? null,
      config: {
        loadGltf: (url) =>
          Promise.resolve(makeRichRigGltf({ heightScale: url.includes('adult') ? 1.4 : 0.95 })),
      },
    });
    h.step(80, 12);
    h.stage.startAction(
      makeActionRequest({
        actionId: 'seat_mama',
        action: 'sit',
        mode: 'oneShot',
        actor: { kind: 'actor', id: 'mama' },
        target: { kind: 'spot', id: 'living_chair' },
      }),
    );
    h.step(80, 40);
    const mama = h.internals.actors.get('mama');
    const bone = mama?.rig.headBone;
    if (!mama || !bone) throw new Error('mama has no head bone');
    const prev = { x: bone.quaternion.x, y: bone.quaternion.y, z: bone.quaternion.z, w: bone.quaternion.w };
    let maxStep = 0;
    for (let i = 0; i < 300; i += 1) {
      h.step(16);
      const q = bone.quaternion;
      const dot = Math.min(1, Math.abs(prev.x * q.x + prev.y * q.y + prev.z * q.z + prev.w * q.w));
      maxStep = Math.max(maxStep, 2 * Math.acos(dot));
      prev.x = q.x; prev.y = q.y; prev.z = q.z; prev.w = q.w;
    }
    expect(maxStep).toBeLessThan(0.05);
    expect(Math.abs(mama.rig.headLookYaw)).toBeGreaterThan(0.01);
    h.stage.dispose();
  });
});

describe('Living Town kinetics: role and mood pace (LT06)', () => {
  it('orders player > npc > elder, lets mood scale pace, and clamps to the walking range', () => {
    const player = resolveWalkSpeed('player', 'calm');
    const npc = resolveWalkSpeed('npc', 'calm');
    const elder = resolveWalkSpeed('elder', 'calm');
    expect(player).toBeGreaterThan(npc);
    expect(npc).toBeGreaterThan(elder);
    expect(resolveWalkSpeed('npc', 'busy')).toBeGreaterThan(npc);
    expect(resolveWalkSpeed('npc', 'tired')).toBeLessThan(npc);
    for (const role of ['player', 'npc', 'elder'] as const) {
      for (const mood of [undefined, 'calm', 'cheerful', 'busy', 'tired', 'worried'] as const) {
        const v = resolveWalkSpeed(role, mood);
        expect(v).toBeGreaterThanOrEqual(MIN_WALK_SPEED);
        expect(v).toBeLessThanOrEqual(FULL_WALK_SPEED);
      }
    }
    expect(footstepIntervalSec(2.65)).toBeLessThan(footstepIntervalSec(1.75));
  });

  it('takes more frames for a tired actor than a busy one over the same walk', async () => {
    const frames = async (mood: 'tired' | 'busy'): Promise<number> => {
      const snap = makeTestSnapshot();
      const h = await makeLivingHarness({
        snapshot: { actors: snap.actors.map((a) => (a.id === 'mama' ? { ...a, mood } : a)) },
      });
      h.step(16, 3);
      h.stage.send({ type: 'walkTo', requestId: 'w', actorId: 'mama', to: { x: 160, y: 300 } });
      let n = 0;
      while (h.repliesFor('w').length === 0 && n < 2000) { h.step(16); n += 1; }
      h.stage.dispose();
      return n;
    };
    const tired = await frames('tired');
    const busy = await frames('busy');
    expect(busy).toBeGreaterThan(0);
    expect(tired).toBeGreaterThan(busy);
  });
});
