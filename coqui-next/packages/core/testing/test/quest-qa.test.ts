import type { ExtendedDeclarativeQuestInput } from '@coqui/contracts';
import type { QuestEvent } from '@coqui/world';
import { expect, it } from 'vitest';
import {
  createQuestHarness, fuzzQuest, playQuest, QUEST_FUZZ_COMMANDS, QuestFuzzFailure, replayQuestFuzz,
  type QuestHarnessInput,
} from '../src/index.ts';
import { sameQuestEvent } from '../src/quest-bot.ts';
import { completionOracle, type QuestFuzzCommandName } from '../src/quest-fuzz.ts';
import { bake, brokenChapter, fixture, parallelChapter, point, seedProgress, takeKey } from './quest-fixture.ts';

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

// Allow headroom for the full simulation under parallel CI load.
it('fuzzes 256 nonempty sequences with all eight adversarial commands applied', { timeout: 60_000 }, () => {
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

type AuthoredStep = ExtendedDeclarativeQuestInput['steps'][number];
const chapterWith = (...steps: AuthoredStep[]): ExtendedDeclarativeQuestInput[] => [
  { questId: 'timed-quest', startRoomId: 'hall', prerequisites: [], steps },
];
const line = { speakerId: null, text: 'Ya está.', audioClipId: null, vocabIds: [] };
const night = 20 * 60 * 60 * 1000;
const day = 86_400_000;
const command = (name: QuestFuzzCommandName, choice = 0) => ({ name, choice });

it.each<{
  guard: NonNullable<AuthoredStep['preconditions']>[number];
  initial: Pick<QuestHarnessInput, 'fields' | 'draws'>;
  blocked: Pick<QuestHarnessInput, 'fields' | 'draws'>;
}>([
  { guard: { kind: 'stateEquals', key: 'ready', value: true },
    initial: { fields: { ready: true } }, blocked: { fields: { ready: false } } },
  { guard: { kind: 'drawIn', key: 'route', values: ['open'] },
    initial: { draws: { route: 'open' } }, blocked: { draws: { route: 'closed' } } },
])('isolates the completion cache for $guard.kind', ({ guard, initial, blocked }) => {
  const harness = createQuestHarness(fixture({
    ...initial, quests: chapterWith({ ...takeKey, preconditions: [guard] }),
  }));
  const reachable = harness.createSession();
  const unreachable = harness.createSession();
  const base = unreachable.snapshot();
  // Override only the oracle's starting context. Both proofs run the real compiled quest.
  unreachable.snapshot = () => ({ ...base, context: { ...base.context, ...blocked } });
  const check = completionOracle(harness, undefined);
  expect(() => { check(reachable); }).not.toThrow();
  expect(() => { check(unreachable); }).toThrow('quest completion is unreachable');
});

it('preserves solver budget failures in fuzz replay', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith(takeKey) }));
  expect(() => replayQuestFuzz(harness, [command('TapWrongProp')], 1))
    .toThrow('completion oracle exhausted its state budget');
});

it('replays a partial wait at 20:00, then opens its dialogue at the next 20:00', () => {
  const harness = createQuestHarness(fixture({
    startTimeMs: night - 50,
    quests: chapterWith({ ...takeKey, trigger: { kind: 'wait', milliseconds: 100 }, lines: [line] }),
  }));
  const toNight = command('AdvanceClockToNight');
  const partial = replayQuestFuzz(harness, [toNight]);
  expect(partial.trace).toEqual([toNight]);
  expect(partial.session.nowMs).toBe(night);
  expect(partial.session.snapshot().context.wait).toEqual({ questIndex: 0, remainingMs: 50 });
  const due = replayQuestFuzz(harness, [toNight, toNight]);
  expect(due.trace).toEqual([toNight, toNight]);
  expect(due.session.nowMs).toBe(day + night);
  expect(due.session.view().playback).toMatchObject({ questId: 'timed-quest', stepId: 'get-key', lineIndex: 0 });
  expect(due.session.snapshot().context.heldPropIds).toEqual([]);
  expect(replayQuestFuzz(harness, [toNight, toNight, command('TapActiveTarget')]).session.view().outcome)
    .toBe('completed');
});

it('keeps a wait paused at night while help is playing', () => {
  const harness = createQuestHarness(fixture({
    startTimeMs: night - 50,
    quests: chapterWith({ ...takeKey, trigger: { kind: 'wait', milliseconds: 25 }, helpLine: line }),
  }));
  const toNight = command('AdvanceClockToNight');
  const replay = replayQuestFuzz({ ...harness, createSession: () => {
    const session = harness.createSession();
    session.send({ type: 'idleTimeout' });
    return session;
  } }, [toNight]);
  expect(replay.trace).toEqual([toNight]);
  expect(replay.session.nowMs).toBe(night);
  expect(replay.session.snapshot().context.wait).toEqual({ questIndex: 0, remainingMs: 25 });
  expect(replay.session.view().playback?.kind).toBe('help');
});

it('does not tap a wrong prop that becomes the active target during the walk', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith({
    ...takeKey, stepId: 'wait-for-key', trigger: { kind: 'wait', milliseconds: 50 }, effects: [],
  }, takeKey) }));
  const wrong = command('TapWrongProp');
  const replay = replayQuestFuzz(harness, [wrong]);
  expect(replay.trace).toEqual([wrong]);
  expect(replay.session.pose.position).toMatchObject({ x: 10, z: 4 });
  expect(replay.session.view().quests[0]).toMatchObject({ status: 'active', stepId: 'get-key' });
  expect(replay.session.snapshot().context.heldPropIds).toEqual([]);
});

it('keeps a wait response intact when it opens during a walk to another quest’s tap', () => {
  const harness = createQuestHarness(fixture({ quests: [
    ...chapterWith({
      ...takeKey, stepId: 'wait-for-response', trigger: { kind: 'wait', milliseconds: 50 }, effects: [], lines: [line],
    }),
    { questId: 'key-quest', startRoomId: 'hall', prerequisites: [], steps: [takeKey] },
  ] }));
  const tap = command('TapActiveTarget');
  const waiting = replayQuestFuzz(harness, [tap]);
  expect(waiting.trace).toEqual([tap]);
  expect(waiting.session.pose.position).toMatchObject({ x: 10, z: 4 });
  expect(waiting.session.view().playback).toMatchObject({ questId: 'timed-quest', stepId: 'wait-for-response', lineIndex: 0 });
  expect(waiting.session.snapshot().context.heldPropIds).toEqual([]);

  const trace = [tap, tap, tap];
  const finished = replayQuestFuzz(harness, trace);
  expect(finished.trace).toEqual(trace);
  expect(finished.session.view().outcome).toBe('completed');
  expect(finished.session.snapshot().context.heldPropIds).toEqual(['key']);
});

it('stops at the door when a wait locks it during the walk', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith({
    ...takeKey, trigger: { kind: 'wait', milliseconds: 50 }, effects: [{ kind: 'lockDoor', doorId: 'hall-side' }],
  }) }));
  const walk = command('WalkThroughDoor');
  const replay = replayQuestFuzz(harness, [walk]);
  expect(replay.trace).toEqual([walk]);
  expect(replay.session.pose).toMatchObject({ roomId: 'hall', position: { x: 10, z: 6.5 } });
  expect(replay.session.snapshot().context.lockedDoorIds).toContain('hall-side');
  expect(replay.session.view().outcome).toBe('completed');
});

it('does not replay a completed tap that becomes active again during the walk', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith(takeKey, {
    ...takeKey, stepId: 'wait-for-lock', trigger: { kind: 'wait', milliseconds: 3_000 }, effects: [],
  }, { ...takeKey, stepId: 'take-key-again' }) }));
  const trace = [command('TapActiveTarget'), command('TapWrongProp', 1), command('RepeatCompletedTrigger')];
  const replay = replayQuestFuzz(harness, trace);
  expect(replay.trace).toEqual(trace);
  expect(replay.session.view().quests[0]).toMatchObject({ status: 'active', stepId: 'take-key-again' });
});

it('aborts dialogue without committing it and re-engages another quest’s wait', () => {
  const harness = createQuestHarness(fixture({ quests: [
    ...chapterWith({ ...takeKey, trigger: { kind: 'wait', milliseconds: 60_000 }, effects: [] }),
    { questId: 'key-quest', startRoomId: 'hall', prerequisites: [], steps: [{ ...takeKey, lines: [line] }] },
  ] }));
  const trace = [command('TapActiveTarget'), command('AbortDialogueMidLine')];
  const replay = replayQuestFuzz(harness, trace);
  expect(replay.trace).toEqual(trace);
  expect(replay.session.snapshot().context).toMatchObject({
    dialogue: null, heldPropIds: [], wait: { questIndex: 0, remainingMs: 60_000 },
  });
});

it('aborts an interruptible response and opens the next deferred prompt without advancing either quest', () => {
  const harness = createQuestHarness(fixture({
    resolveKnot: () => [line],
    quests: [
      ...chapterWith({ ...takeKey, inkKnot: 'first', interruptibleAudio: true, lines: [line] }),
      { questId: 'shelf-quest', startRoomId: 'hall', prerequisites: [], steps: [{
        ...takeKey, stepId: 'check-shelf', targetEntityId: 'shelf', trigger: { kind: 'tap', entityId: 'shelf' },
        inkKnot: 'second', interruptibleAudio: true, lines: [line],
      }] },
    ],
  }));
  const initial = harness.createSession().view();
  expect(initial.playback).toMatchObject({ kind: 'prompt', questId: 'timed-quest', lineIndex: 0 });
  const tap = command('TapActiveTarget');
  const response = replayQuestFuzz(harness, [tap]);
  expect(response.session.view().playback).toMatchObject({ kind: 'response', questId: 'timed-quest', lineIndex: 0 });

  const trace = [tap, command('AbortDialogueMidLine')];
  const aborted = replayQuestFuzz(harness, trace);
  expect(aborted.trace).toEqual(trace);
  expect(aborted.session.view().playback).toMatchObject({ kind: 'prompt', questId: 'shelf-quest', lineIndex: 0 });
  expect(aborted.session.view().quests).toEqual(initial.quests);
  expect(aborted.session.snapshot().context).toMatchObject({
    dialogue: null, heldPropIds: [], quests: [{ prompted: true }, { prompted: true }],
  });
});

it('replays a sleep tap, the same evening, and next-day completion', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith({
    ...takeKey, trigger: { kind: 'sleep', entityId: 'key' },
  }) }));
  const sleep = command('TapActiveTarget');
  const toNight = command('AdvanceClockToNight');
  const sameDay = replayQuestFuzz(harness, [sleep, toNight]);
  expect(sameDay.trace).toEqual([sleep, toNight]);
  expect(sameDay.session.nowMs).toBe(night);
  expect(sameDay.session.snapshot().context.sleep).toEqual({ questIndex: 0, roomId: 'hall', fromDay: 0 });
  expect(sameDay.session.view().outcome).toBe('active');
  const nextDay = replayQuestFuzz(harness, [sleep, toNight, toNight]);
  expect(nextDay.trace).toEqual([sleep, toNight, toNight]);
  expect(nextDay.session.nowMs).toBe(day + night);
  expect(nextDay.session.snapshot().context.sleep).toBeNull();
  expect(nextDay.session.snapshot().context.heldPropIds).toEqual(['key']);
  expect(nextDay.session.view().outcome).toBe('completed');
});

it('keeps sleep pending when night crosses its day boundary away from the bed', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith({
    ...takeKey, trigger: { kind: 'sleep', entityId: 'key' },
  }) }));
  const toNight = command('AdvanceClockToNight');
  const trace = [command('TapActiveTarget'), command('WalkThroughDoor'), toNight, toNight];
  const replay = replayQuestFuzz(harness, trace);
  expect(replay.trace).toEqual(trace);
  expect(replay.session.nowMs).toBe(day + night);
  expect(replay.session.view()).toMatchObject({ roomId: 'side', outcome: 'active' });
  expect(replay.session.snapshot().context.sleep).toEqual({ questIndex: 0, roomId: 'hall', fromDay: 0 });
});

it('stops at the door when next-day sleep locks it during the walk', () => {
  const harness = createQuestHarness(fixture({ quests: chapterWith({
    ...takeKey, trigger: { kind: 'sleep', entityId: 'key' }, effects: [{ kind: 'lockDoor', doorId: 'hall-side' }],
  }) }));
  const walk = command('WalkThroughDoor');
  const toNight = command('AdvanceClockToNight');
  const returnTrace = [command('TapActiveTarget'), walk, toNight, toNight, command('WalkThroughDoor', 1)];
  const returned = replayQuestFuzz(harness, returnTrace);
  expect(returned.trace).toEqual(returnTrace);
  expect(returned.session.view()).toMatchObject({ roomId: 'hall', outcome: 'active' });
  expect(returned.session.snapshot().context).toMatchObject({ sleep: { fromDay: 0 }, wait: null });
  expect(returned.session.snapshot().context.lockedDoorIds).not.toContain('hall-side');

  const trace = [...returnTrace, walk];
  const replay = replayQuestFuzz(harness, trace);
  expect(replay.trace).toEqual(trace);
  expect(replay.session.pose).toMatchObject({ roomId: 'hall', position: { x: 10, z: 6.5 } });
  expect(replay.session.snapshot().context.lockedDoorIds).toContain('hall-side');
  expect(replay.session.snapshot().context.sleep).toBeNull();
  expect(replay.session.view().outcome).toBe('completed');
});

it.each<[QuestEvent, QuestEvent]>([
  [{ type: 'useHeld', propId: 'key' }, { type: 'useHeld', propId: 'mug' }],
  [{ type: 'choice', optionId: 'one' }, { type: 'choice', optionId: 'two' }],
  [{ type: 'speechRecognized', turnSlotId: 'one' }, { type: 'speechRecognized', turnSlotId: 'two' }],
  [{ type: 'speechRecognized', turnSlotId: 'one', optionId: 'yes' }, { type: 'speechRecognized', turnSlotId: 'one' }],
  [{ type: 'speechUnavailable', turnSlotId: 'one' }, { type: 'speechUnavailable', turnSlotId: 'two' }],
  [{ type: 'speechCue', turnSlotId: 'one', cue: 'opening' }, { type: 'speechCue', turnSlotId: 'two', cue: 'opening' }],
  [{ type: 'speechCue', turnSlotId: 'one', cue: 'retry' }, { type: 'speechCue', turnSlotId: 'one', cue: 'firstMiss' }],
  [{ type: 'speechCue', turnSlotId: 'one', cue: { redirect: 1 } }, { type: 'speechCue', turnSlotId: 'one', cue: { redirect: 2 } }],
  [{ type: 'speechCue', turnSlotId: 'one', cue: { redirect: 1 } }, { type: 'speechCue', turnSlotId: 'one', cue: 'retry' }],
  [{ type: 'advanceDialogue' }, { type: 'abortDialogue' }],
  [{ type: 'idleTimeout' }, { type: 'drawRandom' }],
])('compares payloads and event types by value (%j, %j)', (event, other) => {
  expect(sameQuestEvent(event, structuredClone(event))).toBe(true);
  expect(sameQuestEvent(other, structuredClone(other))).toBe(true);
  expect(sameQuestEvent(event, other)).toBe(false);
  expect(sameQuestEvent(other, event)).toBe(false);
});
