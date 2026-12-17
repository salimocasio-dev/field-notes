import * as navcat from 'navcat';
import { expect, it, vi } from 'vitest';
import {
  createQuestHarness, fuzzQuest, playQuest, QUEST_FUZZ_COMMANDS, QuestFuzzFailure, replayQuestFuzz,
} from '../src/index.ts';
import { bake, brokenChapter, fixture, parallelChapter, point, seedProgress } from './quest-fixture.ts';

vi.mock('navcat', { spy: true });

it('plays a chapter through unlocked doors, a detour, dialogue, re-entry and a prerequisite', { timeout: 2_000 }, () => {
  const harness = createQuestHarness(fixture());
  const initial = harness.createSession();
  expect(initial.view().quests[1]?.status).toBe('locked');
  expect(harness.isWalkable('hall', point(5, 4))).toBe(false);
  expect(harness.isWalkable('hall', { ...point(2, 4), y: 2 })).toBe(false);

  const started = performance.now();
  const result = playQuest(harness);
  expect(performance.now() - started).toBeLessThan(2_000);
  expect(result.session.view().outcome).toBe('completed');
  expect(result.events.map((event) => event.type === 'useDoor' ? event.doorId : event.type)).toEqual([
    'tap', 'hall-side', 'side-kitchen', 'talkTo', 'advanceDialogue', 'advanceDialogue', 'giveProp',
    'side-kitchen', 'side-kitchen', 'side-kitchen', 'side-hall', 'talkTo',
  ]);
  expect(result.checkpoints.map(({ step }) => step?.stepId)).toEqual([
    'get-key', 'ask-cook', 'give-key', 'reenter-kitchen', 'use-return', 'thank-host',
  ]);
  const [key, talk, , entry, back] = result.checkpoints;
  expect(key?.movementTicks).toBeGreaterThan(8 / 0.25);
  expect(key?.virtualTimeMs).toBe(1_000 + (key?.movementTicks ?? 0) * 50);
  expect(talk?.pose).toMatchObject({ roomId: 'kitchen', spawnId: 'by-table' });
  expect(entry?.pose.roomId).toBe('side');
  expect(back?.pose).toMatchObject({ roomId: 'side', position: { x: 2, z: 6 } });
  expect(result.checkpoints.every(({ learnerProgress }) => learnerProgress === seedProgress)).toBe(true);
  expect(playQuest(harness).checkpoints).toEqual(result.checkpoints);
});

it('pursues a second visible quest when it can unlock the first route', () => {
  const harness = createQuestHarness(fixture({
    quests: parallelChapter(), lockedDoorIds: ['short-door', 'hall-side', 'side-fast'],
  }));
  const result = playQuest(harness);
  expect(result.session.view().outcome).toBe('completed');
  expect(result.checkpoints.map(({ step }) => step?.stepId)).toEqual(['get-key', 'ask-cook']);
  expect(result.events[1]).toEqual({ type: 'useDoor', doorId: 'short-door' });
});

it('restores dialogue, pose, progress, timer and the next RNG draw, then returns to the suspended line', () => {
  const harness = createQuestHarness(fixture());
  const talk = playQuest(harness).checkpoints.find(({ step }) => step?.stepId === 'ask-cook');
  if (talk === undefined) throw new Error('Fixture did not visit the cook');
  const session = harness.createSession(JSON.stringify(talk));
  session.send({ type: 'talkTo', npcId: 'cook' });
  session.send({ type: 'advanceDialogue' });
  const returningDoor = harness.portals.find(({ fromRoomId, doorId }) => fromRoomId === 'kitchen' && doorId === 'side-kitchen');
  if (returningDoor === undefined) throw new Error('Fixture has no synthesized return door');
  session.walkTo(returningDoor.position, returningDoor.doorId);
  session.send({ type: 'useDoor', doorId: returningDoor.doorId });
  expect(session.view().objectives[0]).toMatchObject({ kind: 'dialogue', lineIndex: 1, canAdvance: false });

  const saved = JSON.stringify({ ...session.checkpoint(), learnerProgress: '{"words":{"llave":{"heard":4}}}' });
  const resumed = harness.createSession(saved);
  expect(JSON.stringify(resumed.checkpoint())).toBe(saved);
  session.send({ type: 'drawRandom' });
  resumed.send({ type: 'drawRandom' });
  expect(resumed.snapshot().context.random).toEqual(session.snapshot().context.random);
  const result = playQuest(harness, { session: resumed });
  expect(result.events.slice(0, 2)).toEqual([
    { type: 'useDoor', doorId: 'side-kitchen' }, { type: 'advanceDialogue' },
  ]);
  expect(result.session.view().outcome).toBe('completed');
  expect(result.checkpoints[0]?.learnerProgress).toBe('{"words":{"llave":{"heard":4}}}');
});

it('rejects missing navmeshes, unavailable targets, virtual tick overruns and invalid teleport poses', () => {
  expect(() => createQuestHarness(fixture({ navmeshes: new Map() }))).toThrow('Room hall: missing baked navmesh');
  const hidden = createQuestHarness(fixture({
    entityOverrides: [{ roomId: 'hall', entityId: 'key', visible: false }],
  }));
  expect(() => playQuest(hidden)).toThrow(/Room hall, step key-quest\/get-key: target key is unavailable/u);
  const budget = createQuestHarness(fixture({ maxMovementTicks: 1 })).createSession();
  expect(() => { budget.walkTo(point(10, 4), 'key'); }).toThrow('movement tick budget exhausted on the way to key');
  expect(budget.movementTicks).toBe(1);
  const harness = createQuestHarness(fixture());
  const original = harness.createSession().checkpoint();
  expect(() => harness.createSession(JSON.stringify({
    ...original, pose: { ...original.pose, position: point(5, 4) },
  }))).toThrow('pose outside the baked navmesh');
});

it('rejects a partial route before taking any movement ticks', () => {
  const input = fixture();
  const navmeshes = new Map(input.navmeshes).set('rooms/hall.navmesh.json', bake('divider'));
  const session = createQuestHarness({ ...input, navmeshes }).createSession();
  expect(() => { session.walkTo(point(10, 4), 'key'); }).toThrow(/get-key: key: navcat returned no complete path/u);
  expect(session.movementTicks).toBe(0);
});

it('fails immediately if moveAlongSurface makes zero movement', () => {
  const session = createQuestHarness(fixture()).createSession();
  const move = vi.mocked(navcat.moveAlongSurface).mockClear().mockImplementationOnce((_mesh, nodeRef, position) =>
    ({ success: true, nodeRef, position, visited: [nodeRef] }));
  try {
    expect(() => { session.walkTo(point(10, 4), 'key'); }).toThrow(/get-key: key: navcat movement stalled/u);
    expect(move).toHaveBeenCalledTimes(1);
    expect(session.movementTicks).toBe(0);
    expect(session.nowMs).toBe(1_000);
  } finally {
    move.mockRestore();
  }
});

it('fuzzes 256 nonempty sequences with all eight adversarial commands applied', { timeout: 15_000 }, () => {
  const result = fuzzQuest(createQuestHarness(fixture()), {
    seed: 1767, numRuns: 256, requiredCommands: QUEST_FUZZ_COMMANDS,
  });
  expect(result.runs).toBe(256);
  expect([...result.coverage.values()].every((count) => count > 0)).toBe(true);
});

function fuzzFailure(run: () => unknown): QuestFuzzFailure {
  try {
    run();
  } catch (error) {
    if (error instanceof QuestFuzzFailure) return error;
    throw error;
  }
  throw new Error('Expected a failing fuzz run');
}

it('shrinks a real abandon-on-exit soft lock and replays it by seed/path and by named commands', () => {
  const harness = createQuestHarness(fixture({ quests: brokenChapter() }));
  const failure = fuzzFailure(() => fuzzQuest(harness, { seed: 1767, maxCommands: 12 }));
  expect(failure.numShrinks).toBeGreaterThan(0);
  expect(failure.trace).toHaveLength(3);
  expect(failure.trace.map(({ name }) => name)).toEqual(['TapActiveTarget', 'TapActiveTarget', 'WalkThroughDoor']);
  expect(failure.path).toBeTruthy();
  expect(failure.commandPath).toBeTruthy();
  expect(() => replayQuestFuzz(harness, failure.trace)).toThrow('quest completion is unreachable');
  for (const index of failure.trace.keys()) {
    expect(() => replayQuestFuzz(harness, failure.trace.filter((_, i) => i !== index))).not.toThrow();
  }
  const replayed = fuzzFailure(() => fuzzQuest(harness, {
    seed: failure.seed, maxCommands: 12, replay: { path: failure.path ?? '', commandPath: failure.commandPath },
  }));
  expect(replayed.trace).toEqual(failure.trace);
});
