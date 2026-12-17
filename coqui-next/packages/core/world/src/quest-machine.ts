import type { Clock } from '@coqui/contracts';
import { assign, createActor, initialTransition, setup, transition, type SnapshotFrom } from 'xstate';
import { compileDefinition, type CompileQuestInput, type CompiledDefinition, type QuestSpawn } from './quest-definition';
import {
  affordanceIssues, enabledQuestActions, initialQuestState, objectives, prerequisitesMet, questOutcome, reduceQuest,
  type QuestAction, type QuestEvent, type QuestObjective, type QuestState,
} from './quest-model';

function createQuestMachine(definition: CompiledDefinition) {
  const rooms = [...definition.rooms.keys()].map((id, index) => ({ id, key: `room${String(index)}` }));
  const roomStates = Object.fromEntries(rooms.map(({ id, key }) => [key, {
    always: {
      guard: ({ context }: { context: QuestState }) => context.roomId !== id,
      target: 'selectRoom',
    },
  }] as const));
  return setup<QuestState, QuestEvent>({}).createMachine({
    id: 'declarativeQuest',
    type: 'parallel',
    context: () => initialQuestState(definition),
    on: { '*': { actions: assign(({ context, event }) => reduceQuest(definition, context, event)) } },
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
}

export function compileQuest(input: CompileQuestInput) {
  const definition = compileDefinition(input);
  const machine = createQuestMachine(definition);
  const initial = (): QuestSnapshot => initialTransition(machine)[0];
  const step = (snapshot: QuestSnapshot, event: QuestEvent): QuestSnapshot => transition(machine, snapshot, event)[0];
  const readObjectives = (snapshot: QuestSnapshot): readonly QuestObjective[] => objectives(definition, snapshot.context);
  return {
    machine,
    initial,
    step,
    replay(events: readonly QuestEvent[], from = initial()): QuestSnapshot {
      return events.reduce(step, from);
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
      return { roomId: state.roomId, spawn, outcome: questOutcome(state), quests, objectives: readObjectives(snapshot) };
    },
    objectives: readObjectives,
    clock(snapshot: QuestSnapshot): Clock {
      return { nowMs: () => snapshot.context.daily.nowMs };
    },
    /** Quest-relevant player inputs. Daily needs, virtual time, and entropy do not gate quests. */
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
      const actor = createActor(machine, { snapshot: { ...persisted, status: 'active', output: undefined, error: undefined } });
      const snapshot = actor.getSnapshot();
      if (snapshot.status !== 'active') throw new TypeError('Could not restore quest machine snapshot');
      return snapshot;
    },
  };
}

export type CompiledQuest = ReturnType<typeof compileQuest>;
