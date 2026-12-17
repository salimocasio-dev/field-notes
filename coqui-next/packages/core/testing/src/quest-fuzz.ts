import { solveQuest, type QuestObjective, type QuestPlayerView, type QuestState } from '@coqui/world';
import fc from 'fast-check';
import { questInteraction, sameQuestEvent } from './quest-bot.ts';
import type { QuestPoint } from './quest-navigation.ts';
import type { QuestHarness, QuestQaPortal, QuestSession } from './quest-session.ts';

export const QUEST_FUZZ_COMMANDS = [
  'WalkThroughDoor', 'TapWrongProp', 'TapActiveTarget', 'AbortDialogueMidLine',
  'LeaveRoomMidQuest', 'SaveAndReloadSnapshot', 'RepeatCompletedTrigger', 'AdvanceClockToNight',
] as const;

export type QuestFuzzCommandName = typeof QUEST_FUZZ_COMMANDS[number];
export interface QuestFuzzCommand {
  readonly name: QuestFuzzCommandName;
  readonly choice: number;
}

type Dialogue = Extract<QuestObjective, { kind: 'dialogue' }>;
type Interaction = NonNullable<ReturnType<typeof questInteraction>>;
interface Target {
  readonly questId: string;
  readonly stepId: string;
  readonly roomId: string;
  readonly event: Interaction;
  readonly position: QuestPoint;
}
interface Frame {
  readonly view: QuestPlayerView;
  readonly dialogue: Dialogue | undefined;
  readonly doors: readonly QuestQaPortal[];
  readonly wrongProps: readonly { readonly propId: string; readonly position: QuestPoint }[];
  readonly activeTargets: readonly Target[];
  readonly repeats: readonly Target[];
}
interface Model {
  frame: Frame;
  pending: Target | undefined;
  readonly completed: Target[];
  readonly trace: QuestFuzzCommand[];
}
interface Real {
  session: QuestSession;
  readonly harness: QuestHarness;
  readonly checkCompletion: (session: QuestSession) => void;
}

const dayMs = 86_400_000;
const nightMs = 20 * 60 * 60 * 1000;

function requireValue<T>(value: T | undefined, message: string): T {
  if (value === undefined) throw new Error(message);
  return value;
}

function equal(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) throw new Error(message);
}

function questKey(state: QuestState, dialogue = state.dialogue): string {
  // Time and RNG cannot gate a QF06 quest. Keep every quest-relevant input to the search.
  return JSON.stringify([
    state.roomId, state.spawnId, state.quests, state.heldPropIds, state.lockedDoorIds,
    state.trueFlags, state.taughtVocabIds, dialogue,
  ]);
}

function completionOracle(harness: QuestHarness, maxStates: number | undefined) {
  const reachable = new Map<string, boolean>();
  return (session: QuestSession): void => {
    const snapshot = session.snapshot();
    const key = questKey(snapshot.context);
    let canComplete = reachable.get(key);
    if (canComplete === undefined) {
      const result = solveQuest({ ...harness.world, initial: () => snapshot },
        maxStates === undefined ? {} : { maxStates });
      canComplete = result.completionStates > 0;
      if (!canComplete && !result.exhaustive) session.fail('completion oracle exhausted its state budget');
      reachable.set(key, canComplete);
    }
    if (!canComplete) session.fail('quest completion is unreachable');
  };
}

function observe({ session, harness }: Real, completed: readonly Target[]): Frame {
  const view = session.view();
  const actions = session.enabledActions();
  const dialogue = view.objectives.find((objective): objective is Dialogue => objective.kind === 'dialogue');
  const doors = harness.portals.filter(({ fromRoomId, doorId }) => fromRoomId === view.roomId &&
    actions.some(({ event }) => event.type === 'useDoor' && event.doorId === doorId));
  const seen = new Set<string>();
  const activeTargets = view.objectives.flatMap((step): Target[] => {
    if (step.kind !== 'step' || step.targetRoomId !== view.roomId) return [];
    const event = questInteraction(step);
    if (event === null) return [];
    const key = JSON.stringify(event);
    if (seen.has(key)) return [];
    seen.add(key);
    const action = actions.find((action) => sameQuestEvent(event, action.event));
    const anchor = action?.anchors.find(({ roomId }) => roomId === view.roomId);
    return anchor === undefined ? [] : [{ ...step, roomId: view.roomId, event, position: anchor.position }];
  });
  const wrongProps = (harness.props.get(view.roomId) ?? []).filter(({ propId, position }) =>
    harness.isWalkable(view.roomId, position) &&
    !actions.some(({ event }) => event.type === 'tap' && event.entityId === propId));
  const repeats = completed.filter(({ roomId, event }) =>
    roomId === view.roomId && !actions.some((action) => sameQuestEvent(event, action.event)));
  return { view, dialogue, doors, wrongProps, activeTargets, repeats };
}

function applicable(name: QuestFuzzCommandName, { dialogue, doors, wrongProps, activeTargets, repeats }: Frame): boolean {
  switch (name) {
    case 'WalkThroughDoor': return doors.length > 0 && dialogue?.canAdvance !== true;
    case 'TapWrongProp': return dialogue === undefined && wrongProps.length > 0;
    case 'TapActiveTarget': return dialogue?.canAdvance === true || activeTargets.length > 0;
    case 'AbortDialogueMidLine': return dialogue?.canAdvance === true;
    case 'LeaveRoomMidQuest': return dialogue?.canAdvance === true && doors.length > 0;
    case 'RepeatCompletedTrigger': return dialogue === undefined && repeats.length > 0;
    case 'SaveAndReloadSnapshot':
    case 'AdvanceClockToNight': return true;
  }
}

function finished(target: Target, view: QuestPlayerView): boolean {
  const quest = view.quests.find(({ questId }) => questId === target.questId);
  return quest?.status === 'completed' || (quest?.status === 'active' && quest.stepId !== target.stepId);
}

function execute(command: QuestFuzzCommand, model: Model, real: Real): void {
  const { session } = real;
  const { frame } = model;
  const before = session.snapshot().context;
  const choose = <T>(values: readonly T[]): T =>
    requireValue(values[command.choice % values.length], `No candidate for ${command.name}`);
  switch (command.name) {
    case 'WalkThroughDoor':
    case 'LeaveRoomMidQuest': {
      const door = choose(frame.doors);
      session.walkTo(door.position, door.doorId);
      session.send({ type: 'useDoor', doorId: door.doorId });
      const { roomId, spawnId, position, facingYawRadians } = session.pose;
      const arrival = door.arrival;
      equal([roomId, spawnId, position.x, position.y, position.z, facingYawRadians], [
        door.toRoomId, arrival.spawnId, arrival.position.x, arrival.position.y, arrival.position.z, arrival.facingYawRadians,
      ], 'Door did not land at its authored arrival spawn');
      const dialogue = session.view().objectives.find((objective) => objective.kind === 'dialogue');
      if (frame.dialogue?.canAdvance === true && dialogue !== undefined) {
        equal(dialogue, { ...frame.dialogue, canAdvance: false }, 'Exiting changed the suspended dialogue line');
      }
      if (dialogue === undefined) model.pending = undefined;
      break;
    }
    case 'TapWrongProp': {
      const prop = choose(frame.wrongProps);
      session.walkTo(prop.position, prop.propId);
      session.send({ type: 'tap', entityId: prop.propId });
      equal(questKey(session.snapshot().context), questKey(before), 'Wrong prop changed quest state');
      break;
    }
    case 'TapActiveTarget': {
      if (frame.dialogue?.canAdvance === true) {
        session.send({ type: 'advanceDialogue' });
        const next = session.view();
        const dialogue = next.objectives.find((objective) => objective.kind === 'dialogue');
        if (dialogue !== undefined) {
          equal([dialogue.questId, dialogue.stepId, dialogue.lineIndex],
            [frame.dialogue.questId, frame.dialogue.stepId, frame.dialogue.lineIndex + 1], 'Dialogue skipped or repeated a line');
        } else {
          const quest = next.quests.find(({ questId }) => questId === frame.dialogue?.questId);
          if (quest?.stepId === frame.dialogue.stepId) throw new Error('Finishing dialogue left the same step active');
          if (model.pending !== undefined) model.completed.push(model.pending);
          model.pending = undefined;
        }
      } else {
        const target = choose(frame.activeTargets);
        session.walkTo(target.position, target.stepId);
        session.send(target.event);
        const next = session.view();
        if (finished(target, next)) model.completed.push(target);
        else {
          const dialogue = next.objectives.find((objective) => objective.kind === 'dialogue');
          equal([dialogue?.questId, dialogue?.stepId, dialogue?.lineIndex],
            [target.questId, target.stepId, 0], 'Active interaction did not advance its step or open dialogue');
          model.pending = target;
        }
      }
      break;
    }
    case 'AbortDialogueMidLine':
      session.send({ type: 'abortDialogue' });
      equal(questKey(session.snapshot().context), questKey(before, null), 'Dialogue abort committed or lost quest progress');
      model.pending = undefined;
      break;
    case 'SaveAndReloadSnapshot': {
      const saved = JSON.stringify(session.checkpoint());
      real.session = real.harness.createSession(saved);
      if (JSON.stringify(real.session.checkpoint()) !== saved) throw new Error('QA snapshot changed on save/reload');
      break;
    }
    case 'RepeatCompletedTrigger': {
      const target = choose(frame.repeats);
      session.walkTo(target.position, target.stepId);
      session.send(target.event);
      equal(questKey(session.snapshot().context), questKey(before), 'Completed trigger changed quest state when replayed');
      break;
    }
    case 'AdvanceClockToNight': {
      const now = session.nowMs;
      const tonight = Math.floor(now / dayMs) * dayMs + nightMs;
      const nextNight = tonight > now ? tonight : tonight + dayMs;
      session.send({ type: 'advanceTime', milliseconds: nextNight - now });
      equal(session.nowMs, nextNight, 'Virtual clock did not reach the next 20:00');
      equal(questKey(session.snapshot().context), questKey(before), 'Advancing to night changed quest state');
      break;
    }
  }
}

class CommandFailure extends Error {
  constructor(readonly trace: readonly QuestFuzzCommand[], cause: unknown) {
    super(cause instanceof Error ? cause.message : String(cause), { cause });
  }
}

class ImpatientCommand implements fc.Command<Model, Real> {
  constructor(readonly command: QuestFuzzCommand) {}

  check(model: Readonly<Model>): boolean {
    return applicable(this.command.name, model.frame);
  }

  run(model: Model, real: Real): void {
    model.trace.push(this.command);
    try {
      execute(this.command, model, real);
      const { pose } = real.session;
      const { roomId, spawn, quests } = real.session.view();
      equal([pose.roomId, pose.spawnId], [roomId, spawn.spawnId], 'Pose disagrees with world room or spawn');
      for (const { questId, status } of model.frame.view.quests) {
        if (status === 'completed' && !quests.some((quest) => quest.questId === questId && quest.status === 'completed')) {
          throw new Error(`Completed quest ${questId} reopened`);
        }
      }
      if (!real.harness.isWalkable(pose.roomId, pose.position)) throw new Error('Player pose is outside the baked navmesh');
      real.checkCompletion(real.session);
      model.frame = observe(real, model.completed);
    } catch (error) {
      throw new CommandFailure([...model.trace], error);
    }
  }

  toString(): string {
    return `${this.command.name}(${String(this.command.choice)})`;
  }
}

function runCommands(harness: QuestHarness, checkCompletion: Real['checkCompletion'], commands: Iterable<fc.Command<Model, Real>>) {
  const real: Real = { session: harness.createSession(), harness, checkCompletion };
  const model: Model = { frame: observe(real, []), pending: undefined, completed: [], trace: [] };
  fc.modelRun(() => ({ model, real }), commands);
  return { trace: model.trace, session: real.session };
}

export interface QuestFuzzOptions {
  readonly seed: number;
  readonly numRuns?: number;
  readonly maxCommands?: number;
  readonly maxSolverStates?: number;
  readonly requiredCommands?: readonly QuestFuzzCommandName[];
  readonly replay?: { readonly path: string; readonly commandPath: string };
}

export class QuestFuzzFailure extends Error {
  constructor(
    readonly seed: number,
    readonly path: string | null,
    readonly commandPath: string,
    readonly trace: readonly QuestFuzzCommand[],
    readonly numShrinks: number,
    cause: unknown,
  ) {
    const names = trace.map(({ name, choice }) => `${name}(${String(choice)})`).join(' → ');
    const message = cause instanceof Error ? cause.message : 'Could not generate enough applicable command sequences';
    super(`Quest fuzz seed ${String(seed)}, path ${path ?? '(none)'}, command path "${commandPath}": ${names}\n${message}`, { cause });
    this.name = 'QuestFuzzFailure';
  }
}

export function fuzzQuest(harness: QuestHarness, options: QuestFuzzOptions) {
  const checkCompletion = completionOracle(harness, options.maxSolverStates);
  const coverage = new Map<QuestFuzzCommandName, number>(QUEST_FUZZ_COMMANDS.map((name) => [name, 0]));
  const arbitrary = fc.commands(
    QUEST_FUZZ_COMMANDS.map((name) => fc.nat({ max: 31 }).map((choice) => new ImpatientCommand({ name, choice }))),
    { maxCommands: options.maxCommands ?? 32, size: 'max', ...(options.replay === undefined ? {} : { replayPath: options.replay.commandPath }) },
  );
  const results = fc.check(fc.property(arbitrary, (commands) => {
    const { trace } = runCommands(harness, checkCompletion, commands);
    fc.pre(trace.some(({ name }) => name !== 'SaveAndReloadSnapshot' && name !== 'AdvanceClockToNight'));
    for (const { name } of trace) coverage.set(name, (coverage.get(name) ?? 0) + 1);
  }), { seed: options.seed, numRuns: options.numRuns ?? 200, ...(options.replay === undefined ? {} : { path: options.replay.path }) });

  if (results.failed) {
    const error = results.errorInstance;
    const commandPath = /replayPath="([^"]*)"/u.exec(fc.stringify(results.counterexample?.[0]))?.[1] ?? '';
    throw new QuestFuzzFailure(results.seed, results.counterexamplePath, commandPath,
      error instanceof CommandFailure ? error.trace : [], results.numShrinks, error);
  }
  for (const name of options.requiredCommands ?? []) {
    if (coverage.get(name) === 0) throw new Error(`Quest fuzz seed ${String(results.seed)} never executed ${name}`);
  }

  return { seed: results.seed, runs: results.numRuns, coverage };
}

/** Replay the applied commands directly, without depending on fast-check's generator version. */
export function replayQuestFuzz(harness: QuestHarness, trace: readonly QuestFuzzCommand[], maxSolverStates?: number) {
  return runCommands(harness, completionOracle(harness, maxSolverStates),
    trace.map((command) => new ImpatientCommand(command)));
}
