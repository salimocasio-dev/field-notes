// @vitest-environment jsdom
import type { TownStageEvent } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { getTownScene, worldPointToLayout } from '../src/index.ts';
import type { StageNavPortal } from '../src/nav-locomotion.ts';
import { DEFAULT_APPEARANCE, makeTestSceneDescriptor, makeTestSnapshot } from './helpers.ts';
import { makeLivingHarness } from './living-town-harness.ts';

function repliesOf(events: readonly TownStageEvent[], id: string): TownStageEvent[] {
  return events.filter((e) => 'requestId' in e && e.requestId === id);
}

describe('Codex P1 regressions (LT06)', () => {
  it('P1-1: a nav rebuild replans an active walk to its goal; it never completes short', async () => {
    const room = getTownScene('family_house_living');
    if (!room) throw new Error('no room');
    const lp = (x: number, z: number) => worldPointToLayout(room.floorSpace, { x, z });
    const player = (x: number, z: number) => ({
      id: 'player', kind: 'player' as const, position: lp(x, z), heading: 0, animation: 'idle' as const, appearance: DEFAULT_APPEARANCE,
    });
    const base = {
      sceneId: 'family_house_living', roomId: 'family_house_living', buildingId: room.buildingId,
      items: [], doorways: [],
    };
    const h = await makeLivingHarness({
      snapshot: { ...base, actors: [player(-2.45, 2.55)] },
      descriptor: (id) => getTownScene(id),
    });
    h.step(16, 3);
    h.stage.send({ type: 'walkTo', requestId: 'w', actorId: 'player', to: lp(-2.45, -0.6) });
    h.step(16, 4);
    h.stage.apply({
      ...h.internals.snapshot,
      actors: [
        player(-2.45, 2.55),
        { id: 'mama', kind: 'npc', position: lp(-2.45, 1.35), heading: 0, animation: 'idle', appearance: null },
      ],
    });
    h.step(16, 900);
    const replies = repliesOf(h.events, 'w');
    expect(replies).toHaveLength(1);
    const reply = replies[0];
    if (reply?.type === 'completed') {
      const p = h.internals.actors.get('player')?.position;
      expect(Math.hypot((p?.x ?? 0) + 2.45, (p?.z ?? 0) + 0.6)).toBeLessThan(0.1);
    } else {
      expect(reply).toEqual({ type: 'rejected', requestId: 'w', reason: 'unreachable' });
    }
    h.stage.dispose();
  });

  it('P1-2: a nav rebuild keeps a door the runtime unlocked unlocked', async () => {
    const portal: StageNavPortal = {
      doorId: 'gate', fromRoomId: 'obst_room', toRoomId: 'elsewhere',
      start: { x: -2, y: 0, z: -2.4 }, end: { x: -2, y: 0, z: -2.9 },
      traversal: 'bidirectional', locked: true,
    };
    const BOX = { id: 'mama_box', minX: 1.4, maxX: 2.6, minZ: 0.9, maxZ: 2.1, dynamicActorId: 'mama' } as const;
    const room = (id: string) =>
      makeTestSceneDescriptor(id, {
        obstacles: [BOX],
        npcs: [{
          id: 'npc_mama', npcId: 'mama', bodyModelId: 'body_adult_f', hairModelId: null, hairTokenId: 'hair_dark_brown',
          position: { x: 2, y: 0, z: 1.5 }, rotationY: 0, walkTo: { x: 2, y: 0, z: 0.6 }, spotId: 'spot_mama',
          obstacleId: 'mama_box', interactive: true,
        }],
        spots: { spot_mama: { id: 'spot_mama', position: { x: 2, y: 0, z: 1.5 }, layoutPoint: { x: 151, y: 318 } } },
      });
    const snap = makeTestSnapshot({
      sceneId: 'obst_room',
      actors: [
        makeTestSnapshot().actors[0] as never,
        { id: 'mama', kind: 'npc', position: { x: 151, y: 318 }, heading: 0, animation: 'idle', appearance: null, spotId: 'spot_mama' },
      ],
    });
    const h = await makeLivingHarness({ snapshot: snap, descriptor: room, config: { navPortals: [portal] } });
    h.step(16, 5);
    const nav = (): { isDoorLocked(id: string): boolean } => h.internals.navController as never;
    expect(nav().isDoorLocked('gate')).toBe(true);
    h.stage.setDoorLocked('gate', false);
    expect(nav().isDoorLocked('gate')).toBe(false);
    h.stage.send({ type: 'walkTo', requestId: 'm', actorId: 'mama', to: { x: 60, y: 236 } });
    let n = 0;
    while (repliesOf(h.events, 'm').length === 0 && n < 3000) { h.step(16); n += 1; }
    h.step(16, 3);
    expect(nav().isDoorLocked('gate')).toBe(false);
    h.stage.dispose();
  });

  it('P1-3: a command sent from a reply callback is never overwritten (A, B and C get one reply each)', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    const turn = (requestId: string) => ({
      type: 'turnTo' as const, requestId, actorId: 'mama', target: { kind: 'actor' as const, id: 'player' }, style: 'reactive' as const,
    });
    let sentC = false;
    h.stage.subscribe((e) => {
      if (e.type === 'completed' && e.requestId === 'A' && !sentC) {
        sentC = true;
        h.stage.send(turn('C'));
      }
    });
    h.stage.send(turn('A'));
    h.stage.send(turn('B'));
    h.step(16, 150);
    h.stage.dispose();
    for (const id of ['A', 'B', 'C']) expect(repliesOf(h.events, id), id).toHaveLength(1);
    expect(repliesOf(h.events, 'C')[0]).toEqual({ type: 'completed', requestId: 'C' });
  });

  for (const heading of [0.005, 5e-7]) {
    it(`P1-4/B: an apply that changes the heading to ${String(heading)} during a pending turn is honoured to 1e-6`, async () => {
      const h = await makeLivingHarness();
      h.step(16, 3);
      h.stage.send({ type: 'turnTo', requestId: 't', actorId: 'player', target: { kind: 'actor', id: 'mama' }, style: 'reactive' });
      h.step(16, 2);
      const snap = h.internals.snapshot;
      h.stage.apply({ ...snap, actors: snap.actors.map((a) => (a.id === 'player' ? { ...a, heading } : a)) });
      h.step(16, 20);
      const player = h.internals.actors.get('player');
      if (!player) throw new Error('no player');
      expect(repliesOf(h.events, 't')).toHaveLength(1);
      const expected = Math.PI / 2 + heading;
      expect(Math.abs(player.rig.root.rotation.y - expected)).toBeLessThan(1e-6);
      expect(Math.abs(player.yaw - expected)).toBeLessThan(1e-6);
      h.stage.dispose();
    });
  }

  it('P1-4/B: an unchanged-heading apply (HUD echo) keeps the yaw a settled turn gave', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.send({ type: 'turnTo', requestId: 't', actorId: 'player', target: { kind: 'actor', id: 'mama' }, style: 'reactive' });
    h.step(16, 2);
    h.stage.apply({ ...h.internals.snapshot });
    h.step(16, 20);
    const player = h.internals.actors.get('player');
    if (!player) throw new Error('no player');
    expect(Math.abs(player.rig.root.rotation.y - Math.PI / 2)).toBeGreaterThan(0.1);
    expect(repliesOf(h.events, 't')).toHaveLength(1);
    h.stage.dispose();
  });

  it('P1-A: a reply callback that targets a departing actor still gets one reply (snapshot removal)', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    let sentB = false;
    h.stage.subscribe((e) => {
      if (e.type === 'completed' && e.requestId === 'A' && !sentB) {
        sentB = true;
        h.stage.send({ type: 'turnTo', requestId: 'B', actorId: 'mama', target: { kind: 'actor', id: 'player' }, style: 'reactive' });
      }
    });
    h.stage.send({ type: 'turnTo', requestId: 'A', actorId: 'player', target: { kind: 'actor', id: 'mama' }, style: 'reactive' });
    h.step(16, 2);
    const snap = h.internals.snapshot;
    h.stage.apply({ ...snap, actors: snap.actors.filter((a) => a.id !== 'mama') });
    h.step(16, 150);
    h.stage.dispose();
    expect(repliesOf(h.events, 'A')).toHaveLength(1);
    expect(repliesOf(h.events, 'B')).toEqual([{ type: 'rejected', requestId: 'B', reason: 'unknownActor' }]);
  });

  it('P1-A: the same through a room change (B sent from the unknownActor rejection)', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    let sentB = false;
    h.stage.subscribe((e) => {
      if (e.type === 'rejected' && e.requestId === 'A' && !sentB) {
        sentB = true;
        h.stage.send({ type: 'turnTo', requestId: 'B', actorId: 'mama', target: { kind: 'actor', id: 'player' }, style: 'reactive' });
      }
    });
    h.stage.send({ type: 'turnTo', requestId: 'A', actorId: 'mama', target: { kind: 'actor', id: 'player' }, style: 'reactive' });
    h.step(16, 2);
    const snap = h.internals.snapshot;
    h.stage.apply({ ...snap, sceneId: 'other_room', roomId: 'other_room', actors: snap.actors.filter((a) => a.id !== 'mama') });
    await new Promise((r) => setTimeout(r, 100));
    h.step(16, 150);
    h.stage.dispose();
    expect(repliesOf(h.events, 'A')).toEqual([{ type: 'rejected', requestId: 'A', reason: 'unknownActor' }]);
    expect(repliesOf(h.events, 'B')).toHaveLength(1);
  });

  // --- Third review: events are delivered only after the stage state is consistent ---

  const turnCmd = (requestId: string, actorId: string, targetId: string) => ({
    type: 'turnTo' as const, requestId, actorId, target: { kind: 'actor' as const, id: targetId }, style: 'reactive' as const,
  });

  it('P1-3a: a reactive turn sent from a walk rejection during actor removal gets one reply', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    let sentB = false;
    h.stage.subscribe((e) => {
      if (e.type === 'rejected' && e.requestId === 'W' && !sentB) {
        sentB = true;
        h.stage.send(turnCmd('B', 'mama', 'player'));
      }
    });
    h.stage.send({ type: 'walkTo', requestId: 'W', actorId: 'mama', to: { x: 60, y: 236 } });
    h.step(16, 2);
    const snap = h.internals.snapshot;
    h.stage.apply({ ...snap, actors: snap.actors.filter((a) => a.id !== 'mama') });
    h.step(16, 150);
    h.stage.dispose();
    expect(repliesOf(h.events, 'W')).toHaveLength(1);
    expect(repliesOf(h.events, 'B')).toEqual([{ type: 'rejected', requestId: 'B', reason: 'unknownActor' }]);
  });

  describe('P1-3b: a room switch retires the outgoing turn at once', () => {
    const missing = (id: string) => (id === 'missing_room' ? null : makeTestSceneDescriptor(id));
    const cases: readonly { name: string; room: string; reduced: boolean; descriptor?: (id: string) => ReturnType<typeof makeTestSceneDescriptor> | null; hold?: boolean }[] = [
      { name: 'an immediate resolver', room: 'other_room', reduced: false },
      { name: 'a delayed nav resolver', room: 'other_room', reduced: false, hold: true },
      { name: 'a missing descriptor with reduced motion', room: 'missing_room', reduced: true, descriptor: missing },
    ];
    for (const c of cases) {
      it(`rejects unknownActor exactly once with ${c.name}, by the end of apply`, async () => {
        let release: () => void = () => undefined;
        const gate = new Promise<void>((resolve) => { release = resolve; });
        const h = await makeLivingHarness({
          ...(c.descriptor ? { descriptor: c.descriptor } : {}),
          config: c.hold ? { navMeshResolver: async (id: string) => { if (id === 'other_room') await gate; return null; } } : {},
        });
        h.step(16, 3);
        h.stage.send(turnCmd('A', 'mama', 'player'));
        h.step(16, 2);
        const snap = h.internals.snapshot;
        h.stage.apply({
          ...snap, sceneId: c.room, roomId: c.room, reducedMotion: c.reduced,
          actors: snap.actors.filter((a) => a.id !== 'mama'),
        });
        expect(repliesOf(h.events, 'A')).toEqual([{ type: 'rejected', requestId: 'A', reason: 'unknownActor' }]);
        h.step(16, 150);
        release();
        await new Promise((r) => setTimeout(r, 50));
        h.step(16, 20);
        h.stage.dispose();
        expect(repliesOf(h.events, 'A')).toHaveLength(1);
      });
    }
  });

  it('P1-3c: disposing from a turn\'s natural completed callback does not throw; other commands get rejected disposed', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    h.stage.subscribe((e) => {
      if (e.type === 'completed' && e.requestId === 'T') h.stage.dispose();
    });
    h.stage.send({ type: 'walkTo', requestId: 'P', actorId: 'player', to: { x: 190, y: 360 } });
    h.stage.send(turnCmd('T', 'mama', 'player'));
    expect(() => { h.step(16, 120); }).not.toThrow();
    expect(repliesOf(h.events, 'T')).toEqual([{ type: 'completed', requestId: 'T' }]);
    expect(repliesOf(h.events, 'P')).toEqual([{ type: 'rejected', requestId: 'P', reason: 'disposed' }]);
  });

  it('P2-4: walk A replaced by B, with C sent from A\'s rejection: A, B and C reply once each', async () => {
    const h = await makeLivingHarness();
    h.step(16, 3);
    let sentC = false;
    h.stage.subscribe((e) => {
      if (e.type === 'rejected' && e.requestId === 'A' && !sentC) {
        sentC = true;
        h.stage.send({ type: 'walkTo', requestId: 'C', actorId: 'mama', to: { x: 150, y: 330 } });
      }
    });
    h.stage.send({ type: 'walkTo', requestId: 'A', actorId: 'mama', to: { x: 60, y: 236 } });
    h.step(16, 2);
    h.stage.send({ type: 'walkTo', requestId: 'B', actorId: 'mama', to: { x: 100, y: 300 } });
    h.step(16, 900);
    h.stage.dispose();
    for (const id of ['A', 'B', 'C']) expect(repliesOf(h.events, id), id).toHaveLength(1);
  });
});
