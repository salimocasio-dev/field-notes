import type { ExtendedDeclarativeQuestInput } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  compileQuest, questProofKey, solveQuest, type CompiledQuest, type QuestEvent, type QuestSnapshot, type QuestTraceEvent,
} from '../src/index';
import { advance, cross, door, fixture, lines, point, quest, room, talk, talkEvent } from './quest-fixtures';

function singleStep(step: ExtendedDeclarativeQuestInput['steps'][number]): ExtendedDeclarativeQuestInput {
  return { ...quest([]), steps: [step] };
}

function expectCompletion(compiled: CompiledQuest, snapshot: QuestSnapshot, witness: readonly QuestTraceEvent[]): void {
  const proof = solveQuest({ ...compiled, initial: () => snapshot });
  expect(proof).toMatchObject({ ok: true, exhaustive: true, witness });
  expect(proof.completionStates).toBeGreaterThan(0);
  expect(compiled.view(compiled.replay(witness, snapshot)).outcome).toBe('completed');
}

function expectBlocked(compiled: CompiledQuest, completable: QuestSnapshot, blocked: QuestSnapshot): void {
  expect(questProofKey(blocked.context)).not.toBe(questProofKey(completable.context));
  expect(solveQuest({ ...compiled, initial: () => blocked })).toMatchObject({
    exhaustive: true, completionStates: 0, witness: null,
  });
}

const tick = (milliseconds: number): QuestEvent => ({ type: 'advanceTime', milliseconds });
const dayMs = 86_400_000;

function sleepingQuest() {
  const compiled = compileQuest(fixture({
    startRoomId: 'kitchen',
    rooms: [
      room('kitchen', { doors: [door('hall-kitchen', 'hall')] }),
      room('hall', { propAnchors: [{ propId: 'key', position: point() }] }),
    ],
    quests: singleStep({ ...talk({ targetEntityId: 'key' }), trigger: { kind: 'sleep', entityId: 'key' } }),
  }));
  // Hall has no exits. The one-way ingress keeps both rooms valid at compile time.
  const pending = compiled.replay([cross('hall-kitchen'), { type: 'tap', entityId: 'key' }]);
  const sleep = pending.context.sleep;
  if (sleep === null) throw new Error('Expected pending sleep');
  return { compiled, pending, sleep };
}

describe('questProofKey', () => {
  it('distinguishes fields that enable or block a stateEquals guard', () => {
    const compiled = compileQuest(fixture({
      fields: { ready: true },
      quests: singleStep({ ...talk(), preconditions: [{ kind: 'stateEquals', key: 'ready', value: true }] }),
    }));
    const ready = compiled.initial();
    const blocked = { ...ready, context: { ...ready.context, fields: { ready: false } } };

    expectCompletion(compiled, ready, [talkEvent]);
    expectBlocked(compiled, ready, blocked);
  });

  it('distinguishes draws that enable or block a drawIn guard with fields held fixed', () => {
    const compiled = compileQuest(fixture({
      draws: { route: 'open' },
      quests: singleStep({ ...talk(), preconditions: [{ kind: 'drawIn', key: 'route', values: ['open'] }] }),
    }));
    const open = compiled.initial();
    // Synthetic context isolates draws. Authored draws also write to fields.
    const blocked = { ...open, context: { ...open.context, draws: { route: 'closed' } } };

    expectCompletion(compiled, open, [talkEvent]);
    expectBlocked(compiled, open, blocked);
  });

  it('distinguishes a running wait from the same step without a timer', () => {
    const compiled = compileQuest(fixture({
      rooms: [room('hall')],
      quests: singleStep({ ...talk(), trigger: { kind: 'wait', milliseconds: 10 } }),
    }));
    const waiting = compiled.initial();
    // Synthetic context represents the same step with its only enabled action removed.
    const noTimer = { ...waiting, context: { ...waiting.context, wait: null } };

    expect(compiled.enabledEvents(waiting)).toEqual([tick(10)]);
    expect(compiled.enabledEvents(noTimer)).toEqual([]);
    expectCompletion(compiled, waiting, [tick(10)]);
    expectBlocked(compiled, waiting, noTimer);
  });

  it('distinguishes local sleep from sleep stranded in an unreachable room', () => {
    const { compiled, pending, sleep } = sleepingQuest();
    // Synthetic context moves only the pending sleep location across the one-way door.
    const stranded = { ...pending, context: { ...pending.context, sleep: { ...sleep, roomId: 'kitchen' } } };

    expect(compiled.enabledEvents(stranded)).toEqual([]);
    expectCompletion(compiled, pending, [tick(dayMs)]);
    expectBlocked(compiled, pending, stranded);
  });

  it('distinguishes a non-interruptible prompt from the same step after it clears', () => {
    const compiled = compileQuest(fixture({
      resolveKnot: () => lines.slice(0, 1),
      quests: singleStep({ ...talk(), inkKnot: 'start', interruptibleAudio: false }),
    }));
    const prompted = compiled.initial();
    const cleared = compiled.step(prompted, advance);

    expect(prompted.context.feedback?.kind).toBe('prompt');
    expect(cleared.context).toEqual({ ...prompted.context, feedback: null });
    expect(questProofKey(prompted.context)).not.toBe(questProofKey(cleared.context));
    expectCompletion(compiled, prompted, [advance, talkEvent]);
    expectCompletion(compiled, cleared, [talkEvent]);
  });

  it('ignores insertion order in fields and draws', () => {
    const { context } = compileQuest(fixture({ fields: { ready: true }, draws: { first: 'a', second: 'b' } })).initial();

    expect(questProofKey({ ...context, fields: { second: 'b', first: 'a', ready: true } })).toBe(questProofKey(context));
    expect(questProofKey({ ...context, draws: { second: 'b', first: 'a' } })).toBe(questProofKey(context));
  });

  it('ignores the absolute clock and random generator state between milestones', () => {
    const compiled = compileQuest(fixture());
    const initial = compiled.initial();
    const later = compiled.step(initial, tick(dayMs + 10));
    const drawn = compiled.step(initial, { type: 'drawRandom' });

    expect(later.context.daily.nowMs).not.toBe(initial.context.daily.nowMs);
    expect(drawn.context.random).not.toEqual(initial.context.random);
    expect(questProofKey(later.context)).toBe(questProofKey(initial.context));
    expect(questProofKey(drawn.context)).toBe(questProofKey(initial.context));
  });

  it('retains whether sleep crossed a day boundary across shifts in absolute days', () => {
    const { pending, sleep } = sleepingQuest();
    // Synthetic contexts keep sleep pending on both sides of the boundary.
    const sleepingAt = (day: number, fromDay: number) => questProofKey({
      ...pending.context,
      daily: { ...pending.context.daily, nowMs: day * dayMs },
      sleep: { ...sleep, fromDay },
    });

    expect(sleepingAt(0, 0)).not.toBe(sleepingAt(1, 0));
    expect(sleepingAt(0, 0)).toBe(sleepingAt(7, 7));
    expect(sleepingAt(1, 0)).toBe(sleepingAt(8, 7));
  });
});
