import { expect, test } from 'vitest';
import {
  Mulberry32, parseTownItem, parseTownLayout, parseTownRoomLayout, parseTownSave, SPANISH, travelTo,
  type CefrLevel, type TownPack,
} from '@coqui/contracts';
import { isA1GraduationReady, shouldTriggerGrowUp, type TownWorldEngine } from '../src/index';
import { FakeClock, loadSpanish, readRepo, testProgress, testWorld } from './support';

interface Step {
  readonly operation: string;
  readonly input: Readonly<Record<string, unknown>>;
  readonly expected: unknown;
}

interface Scenario {
  readonly id: string;
  readonly setup: {
    readonly pack?: {
      readonly language: string;
      readonly layout: unknown;
      readonly items: readonly unknown[];
      readonly rooms: readonly unknown[];
    };
    readonly packPath?: string;
    readonly startMs: number;
    readonly utcOffsetMinutes: number;
    readonly initialMoney?: number;
    readonly seed: number;
  };
  readonly steps: readonly Step[];
}

const files = ['town_a1', 'town_engine_state', 'town_graduation'] as const;

function string(value: unknown): string {
  if (typeof value !== 'string') throw new TypeError('Expected fixture text.');
  return value;
}

function number(value: unknown): number {
  if (typeof value !== 'number') throw new TypeError('Expected a fixture number.');
  return value;
}

type Progress = ReturnType<typeof testProgress>;

function replayStep(
  step: Step, engine: TownWorldEngine, pack: TownPack, progress: Progress, clock: FakeClock,
): unknown {
  const streakState = () => ({
    lastRealDayUtc: engine.lastRealDayUtc, townDay: engine.state.townDay,
    needsClearedToday: engine.needsClearedToday, hasAnyNeed: engine.inspectNeeds().hasAnyNeed,
    dailyNeedsMet: engine.dailyNeedsMet, streak: progress.streak, streakCalls: progress.streakCalls,
    minutes: progress.minutes,
  });
  const stageState = () => ({ stage: engine.a1Stage, unlocked: [...engine.unlockedA1Stages] });
  const { input } = step;
  const markKeys = (): void => {
    const keys = input['progressKeys'];
    if (!Array.isArray(keys)) throw new TypeError('Expected fixture progress keys.');
    for (const key of keys) progress.markMet(string(key));
  };

  switch (step.operation) {
    case 'inspectStages':
      expect(engine.a1Stages.map(({ id }) => id)).toStrictEqual(Array.from({ length: 10 }, (_, index) => `a1_${String(index + 1)}`));
      return stageState();
    case 'markMetAndInspectStages':
      markKeys();
      engine.syncClock();
      return stageState();
    case 'markMetAndCheckGraduation':
      markKeys();
      return { worldReady: engine.isA1GraduationReady, featureReady: isA1GraduationReady(pack, progress) };
    case 'shouldTriggerGrowUp': {
      if (input['markA1Done'] === true) progress.markA1Done();
      const learnerLevel = string(input['snapshotLearnerLevel']);
      if (!['a1', 'a2', 'b1', 'b2'].includes(learnerLevel)) throw new TypeError('Expected fixture CEFR level.');
      return shouldTriggerGrowUp({ learnerLevel: learnerLevel as CefrLevel }, progress,
        parseTownSave(input['save']), input['alreadyHandledInSession'] === true);
    }
    case 'addLearningMinutesAndSync':
      progress.addLearningMinutes(number(input['minutes']));
      engine.syncClock();
      return streakState();
    case 'syncClock':
      clock.now = number(input['atMs']);
      engine.syncClock();
      return streakState();
    case 'makeListeningDue': {
      const word = string(input['word']);
      progress.markMet(word);
      progress.answer(word, 'ear', { ok: false, intro: true });
      return { dueMs: progress.word(word)?.ear.due };
    }
    case 'travelTo': {
      engine.dispatch(travelTo(string(input['buildingId'])));
      return { buildingId: engine.state.currentBuildingId };
    }
    case 'completeListeningChallenge': {
      engine.startListeningChallenge({ targetWordId: string(input['targetWordId']) });
      const outcome = engine.dispatch({ type: 'submitListeningPick', itemId: string(input['pick']) });
      if (outcome.type !== 'townListeningOutcomeEvent') throw new Error(`Got ${outcome.type} during replay.`);
      return { correct: outcome.correct, ...streakState() };
    }
    case 'recordWordMet':
      engine.recordWordMet(string(input['wordId']));
      return streakState();
    default: throw new Error(`Unhandled fixture operation: ${step.operation}`);
  }
}

for (const file of files) {
  // The full Spanish pack and all ten stage batches take longer on shared CI workers.
  const options = file === 'town_a1' ? { timeout: 20_000 } : {};
  test(`replays every step in M06 ${file}`, options, async () => {
    const { scenarios } = JSON.parse(await readRepo(`coqui-next/tools/parity/fixtures/v1/${file}.json`)) as {
      readonly scenarios: readonly Scenario[];
    };
    expect(scenarios.length).toBeGreaterThan(0);
    for (const { id, setup, steps } of scenarios) {
      const raw = setup.pack;
      let pack: TownPack;
      if (raw === undefined) {
        expect(setup.packPath).toBe('content/town/es');
        pack = await loadSpanish();
      } else {
        expect(raw.language).toBe(SPANISH.code);
        pack = {
          language: SPANISH, layout: parseTownLayout(raw.layout),
          items: Object.fromEntries(raw.items.map(parseTownItem).map((item) => [item.id, item])),
          rooms: Object.fromEntries(raw.rooms.map(parseTownRoomLayout).map((room) => [room.id, room])),
          npcs: {}, dialogueRules: [], countWords: {}, digitWords: {}, signs: {},
        };
      }
      const clock = new FakeClock(setup.startMs);
      const progress = testProgress(clock, setup.utcOffsetMinutes);
      const engine = testWorld(pack, {
        clock, progress, rng: new Mulberry32(setup.seed), utcOffsetMinutes: setup.utcOffsetMinutes,
        initialMoney: setup.initialMoney ?? 0,
      });
      expect(steps.length).toBeGreaterThan(0);
      for (const [index, step] of steps.entries()) {
        expect(replayStep(step, engine, pack, progress, clock),
          `${id}, step ${String(index + 1)} (${step.operation})`).toStrictEqual(step.expected);
      }
    }
  });
}
