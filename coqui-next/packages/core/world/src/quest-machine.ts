import { adjacencyMapToArray, getAdjacencyMap } from '@xstate/graph';
import type { Clock } from '@coqui/contracts';
import { assign, createActor, initialTransition, setup, transition, type SnapshotFrom } from 'xstate';
import { compileDefinition, type CompileQuestInput, type CompiledDefinition, type QuestSpawn } from './quest-definition';
import {
  affordanceIssues, enabledQuestActions, initialQuestState, objectives, playback, prerequisitesMet, questOutcome, reduceQuest,
  type QuestAction, type QuestEvent, type QuestObjective, type QuestPlayback, type QuestState,
} from './quest-model';
import { questDoorTarget } from './quest-route';
import type { DrawSelector } from './quest-state';

const drawSelector = Symbol('quest proof draw selector');
type MachineEvent = QuestEvent & { readonly [drawSelector]?: DrawSelector };

export type QuestTraceEvent = QuestEvent | {
  readonly type: 'qaDraws';
  readonly event: QuestEvent;
  readonly indices: readonly number[];
};

export const questProofSteps = Symbol('quest proof transitions');

function* drawCombinations(choices: readonly (readonly number[])[]): Generator<readonly number[]> {
  const offsets = choices.map(() => 0);
  for (;;) {
    let digit = offsets.length - 1;
    while (digit >= 0) {
      const offset = (offsets[digit] ?? 0) + 1;
      if (offset < (choices[digit]?.length ?? 0)) {
        offsets[digit] = offset;
        break;
      }
      offsets[digit] = 0;
      digit -= 1;
    }
    if (digit < 0) return;
    yield offsets.map((offset, index) => choices[index]?.[offset] ?? 0);
  }
}

function createQuestMachine(definition: CompiledDefinition) {
  const rooms = [...definition.rooms.keys()].map((id, index) => ({ id, key: `room${String(index)}` }));
  const roomStates = Object.fromEntries(rooms.map(({ id, key }) => [key, {
    always: {
      guard: ({ context }: { context: QuestState }) => context.roomId !== id,
      target: 'selectRoom',
    },
  }] as const));
  return setup<QuestState, MachineEvent>({}).createMachine({
    id: 'declarativeQuest',
    type: 'parallel',
    context: () => initialQuestState(definition),
    on: { '*': { actions: assign(({ context, event }) => reduceQuest(definition, context, event, event[drawSelector])) } },
    states: {
      dailyNeeds: {
        initial: 'open',
        states: {
          open: {
            always: {
              guard: ({ context }) => context.daily.fulfilledNeedIds.length === definition.dailyNeedIds.length,
              target: 'fulfilled',
            },
          },
          fulfilled: {
            always: {
              guard: ({ context }) => context.daily.fulfilledNeedIds.length !== definition.dailyNeedIds.length,
              target: 'open',
            },
          },
        },
      },
      locomotion: {
        initial: 'selectRoom',
        states: {
          selectRoom: {
            always: rooms.map(({ id, key }) => ({ guard: ({ context }) => context.roomId === id, target: key })),
          },
          ...roomStates,
        },
      },
      dialogue: {
        initial: 'idle',
        states: {
          idle: { always: { guard: ({ context }) => context.dialogue !== null, target: 'open' } },
          open: { always: { guard: ({ context }) => context.dialogue === null, target: 'idle' } },
        },
      },
      activeQuests: {
        initial: 'active',
        states: {
          active: {
            always: [
              { guard: ({ context }) => questOutcome(context) === 'abandoned', target: 'abandoned' },
              { guard: ({ context }) => questOutcome(context) === 'completed', target: 'completed' },
            ],
          },
          abandoned: {},
          completed: {},
        },
      },
    },
  });
}

export type QuestSnapshot = SnapshotFrom<ReturnType<typeof createQuestMachine>>;

function checked(snapshot: QuestSnapshot): QuestSnapshot {
  if (snapshot.status === 'error') throw snapshot.error;
  return snapshot;
}

export interface QuestPlayerView {
  readonly roomId: string;
  readonly spawn: QuestSpawn;
  readonly outcome: ReturnType<typeof questOutcome>;
  readonly quests: readonly {
    readonly questId: string;
    readonly stepId: string | null;
    readonly status: 'locked' | 'active' | 'completed' | 'abandoned';
  }[];
  readonly objectives: readonly QuestObjective[];
  readonly playback: QuestPlayback | null;
}

export function compileQuest(input: CompileQuestInput) {
  const definition = compileDefinition(input);
  const machine = createQuestMachine(definition);
  const initial = (): QuestSnapshot => checked(initialTransition(machine)[0]);
  const step = (snapshot: QuestSnapshot, event: QuestEvent): QuestSnapshot => checked(transition(machine, snapshot, event)[0]);
  const proofTransition = (fromState: QuestSnapshot, event: MachineEvent): QuestSnapshot => {
    // The outer solver owns BFS and its budget. This graph traversal evaluates one player edge.
    const edges = adjacencyMapToArray(getAdjacencyMap(machine, {
      fromState,
      serializeState: (_state, via) => via === undefined ? 'source' : 'target',
      events: [event],
      stopWhen: (state) => state !== fromState,
      limit: 2,
    }));
    const edge = edges[0];
    if (edge === undefined) throw new Error('Expected a quest proof transition');
    return checked(edge.nextState);
  };
  const readObjectives = (snapshot: QuestSnapshot): readonly QuestObjective[] => objectives(definition, snapshot.context);
  return {
    machine,
    initial,
    step,
    replay(events: readonly QuestTraceEvent[], from = initial()): QuestSnapshot {
      return events.reduce((snapshot, event) => {
        if (event.type !== 'qaDraws') return step(snapshot, event);
        let index = 0;
        const next = transition(machine, snapshot, {
          ...event.event,
          [drawSelector]: () => event.indices[index++] ?? -1,
        })[0];
        if (index !== event.indices.length) throw new RangeError('Unexpected quest draw replay length');
        return checked(next);
      }, from);
    },
    *[questProofSteps](from: QuestSnapshot, event: QuestEvent): Generator<{
      readonly event: QuestTraceEvent;
      readonly snapshot: QuestSnapshot;
    }> {
      const choices: number[][] = [];
      const snapshot = proofTransition(from, {
        ...event,
        [drawSelector]: (variants, seeded) => {
          choices.push([seeded, ...variants.map((_, index) => index).filter((index) => index !== seeded)]);
          return seeded;
        },
      });
      yield { event, snapshot };
      for (const indices of drawCombinations(choices)) {
        let index = 0;
        yield {
          event: { type: 'qaDraws', event, indices },
          snapshot: proofTransition(from, { ...event, [drawSelector]: () => indices[index++] ?? -1 }),
        };
      }
    },
    view(snapshot: QuestSnapshot): QuestPlayerView {
      const state = snapshot.context;
      const spawn = definition.rooms.get(state.roomId)?.spawns.get(state.spawnId);
      if (spawn === undefined) throw new Error('Snapshot has no compiled room spawn');
      const quests = definition.quests.map((quest, index): QuestPlayerView['quests'][number] => {
        const progress = state.quests[index];
        if (progress === undefined) throw new Error('Snapshot has no compiled quest progress');
        const active = progress.status === 'active';
        const status = active && !prerequisitesMet(definition, state, quest) ? 'locked' : progress.status;
        return { questId: quest.questId, status, stepId: active ? quest.steps[progress.stepIndex]?.rule.stepId ?? null : null };
      });
      return {
        roomId: state.roomId, spawn, outcome: questOutcome(state), quests, objectives: readObjectives(snapshot),
        playback: playback(definition, state),
      };
    },
    objectives: readObjectives,
    /** Preview the next target without committing a response, its effects or its random draws. */
    afterResponse(snapshot: QuestSnapshot): QuestSnapshot {
      const { dialogue, quests, roomId } = snapshot.context;
      if (dialogue === null || dialogue.roomId !== roomId) return snapshot;
      const index = quests[dialogue.questIndex]?.stepIndex;
      const current = index === undefined ? undefined : definition.quests[dialogue.questIndex]?.steps[index];
      if (!current?.rule.interruptibleAudio) return snapshot;
      let next = snapshot;
      while (next.context.dialogue !== null && playback(definition, next.context)?.canAdvance) {
        next = step(next, { type: 'advanceDialogue' });
      }
      return next;
    },
    doorTarget(snapshot: QuestSnapshot, objective: Extract<QuestObjective, { kind: 'step' }>): string | null {
      return questDoorTarget(definition, snapshot.context, objective);
    },
    completedQuestIds(snapshot: QuestSnapshot): readonly string[] {
      return [...definition.externalCompletions, ...definition.quests.flatMap(({ questId }, index) =>
        snapshot.context.quests[index]?.status === 'completed' ? [questId] : [])];
    },
    clock(snapshot: QuestSnapshot): Clock {
      return { nowMs: () => snapshot.context.daily.nowMs };
    },
    /** Quest-relevant player inputs. Time advances offered here reach an authored wait or sleep boundary. */
    enabledEvents(snapshot: QuestSnapshot): readonly QuestEvent[] {
      return enabledQuestActions(definition, snapshot.context).map(({ event }) => event);
    },
    enabledActions(snapshot: QuestSnapshot): readonly QuestAction[] {
      return enabledQuestActions(definition, snapshot.context);
    },
    affordanceIssues(snapshot: QuestSnapshot): readonly string[] {
      return affordanceIssues(definition, snapshot.context);
    },
    /** A QA replay snapshot for these same definitions and options. */
    serialize(snapshot: QuestSnapshot): string {
      return JSON.stringify(machine.getPersistedSnapshot(snapshot));
    },
    restore(serialized: string): QuestSnapshot {
      const persisted: unknown = JSON.parse(serialized);
      if (typeof persisted !== 'object' || persisted === null ||
          !('status' in persisted) || persisted.status !== 'active' ||
          !('context' in persisted) || typeof persisted.context !== 'object' || persisted.context === null ||
          !('value' in persisted) || !('children' in persisted) ||
          typeof persisted.children !== 'object' || persisted.children === null || Object.keys(persisted.children).length !== 0) {
        throw new TypeError('Expected a persisted quest machine snapshot');
      }
      const context = 'feedback' in persisted.context ? persisted.context : {
        ...persisted.context,
        feedback: null, wait: null, sleep: null, fields: {}, draws: {}, provenNeeds: [], checks: [],
      };
      const restored = { ...persisted, context, status: 'active' as const, output: undefined, error: undefined };
      const actor = createActor(machine, { snapshot: restored });
      const snapshot = actor.getSnapshot();
      if (snapshot.status !== 'active') throw new TypeError('Could not restore quest machine snapshot');
      return snapshot;
    },
  };
}

export type CompiledQuest = ReturnType<typeof compileQuest>;
