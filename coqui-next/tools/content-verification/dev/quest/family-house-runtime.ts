import { isDeepStrictEqual } from 'node:util';
import fc from 'fast-check';
import type { ExtendedQuestStep } from '@coqui/contracts';
import type { Vec3 } from '@coqui/town-scenes';
import {
  compileQuest, solveQuest, type CompiledQuest, type QuestAction, type QuestSnapshot, type QuestTraceEvent,
} from '@coqui/world';
import type { HouseCandidate } from './family-house-content.ts';
import { houseNpcApproach, type HouseSpatial } from './family-house-spatial.ts';
import { fail, GateFailure } from './report.ts';

const seed = 1862;
const maxStates = 100_000;
const maxActions = 1024;
const maxMovementWaypoints = 2048;

function prove(runtime: CompiledQuest, source: string, start?: QuestSnapshot) {
  const result = solveQuest(start === undefined ? runtime : { ...runtime, initial: () => start }, { maxStates });
  if (!result.ok || !result.exhaustive || result.witness === null || result.softLockStates !== 0) {
    throw new GateFailure(result.errors.map((error) => ({
      file: source, path: [], rule: `quest.solver.${error.code}`,
      message: `Family House proof failed (${error.code}). Explored ${String(result.reachableStates)} states.`,
      trace: 'trace' in error ? error.trace : undefined, replay: error,
    })));
  }
  return { result, witness: result.witness };
}

function checkedRestore(runtime: CompiledQuest, snapshot: QuestSnapshot): QuestSnapshot {
  const bytes = runtime.serialize(snapshot);
  const restored = runtime.restore(bytes);
  if (runtime.serialize(restored) !== bytes ||
      !isDeepStrictEqual(runtime.view(restored), runtime.view(snapshot)) ||
      !isDeepStrictEqual(runtime.enabledActions(restored), runtime.enabledActions(snapshot))) {
    throw new Error('Quest state, playback or enabled actions changed after checkpoint restore.');
  }
  return restored;
}

export function verifyHouseRuntime(candidate: HouseCandidate, spatial: HouseSpatial, metrics: Record<string, unknown>) {
  const runtime = compileQuest({
    manifest: candidate.house.world, quests: candidate.prefix, rooms: spatial.rooms,
    houseCues: candidate.house.cues, isWalkable: (anchor) => spatial.isWalkable(anchor),
    seed, startTimeMs: Date.UTC(2026, 0, 1, 12),
  });
  const { result, witness } = prove(runtime, candidate.source);
  metrics['solver'] = { ...result, witnessActions: witness.length, witness: undefined, maxStates };
  const starts = [runtime.initial()];
  for (const event of witness) {
    const previous = starts.at(-1);
    if (!previous) throw new Error('Missing initial state.');
    starts.push(runtime.replay([event], previous));
  }
  const runs = 48;
  const coverage = new Map<string, number>();
  const testedStarts = new Set<number>();
  let trace: QuestTraceEvent[] = [];
  const replay = fc.check(fc.property(fc.nat(), fc.array(fc.nat(), { minLength: 1, maxLength: 48 }), (offset, commands) => {
    const index = offset % starts.length;
    const initial = starts[index];
    if (!initial) throw new Error('Missing witness checkpoint.');
    testedStarts.add(index);
    let current = checkedRestore(runtime, initial);
    trace = [];
    for (const choice of commands) {
      const actions = runtime.enabledActions(current);
      if (runtime.view(current).outcome !== 'active') break;
      if (runtime.affordanceIssues(current).length || actions.length === 0) throw new Error('Fuzz reached a blocked state.');
      const action = actions[choice % actions.length];
      if (!action) throw new Error('Expected an enabled action.');
      trace.push(action.event);
      coverage.set(action.event.type, (coverage.get(action.event.type) ?? 0) + 1);
      current = checkedRestore(runtime, runtime.step(current, action.event));
    }
    if (runtime.serialize(current) !== runtime.serialize(runtime.replay(trace, initial))) throw new Error('Runtime replay diverged.');
  }), { seed, numRuns: runs });
  metrics['fuzz'] = { seed, runs: replay.numRuns, startSnapshots: testedStarts.size, events: Object.fromEntries(coverage) };
  if (replay.failed) {
    throw new GateFailure([{ file: candidate.source, path: [], rule: 'quest.fuzz',
      message: replay.errorInstance instanceof Error ? replay.errorInstance.message : String(replay.errorInstance),
      trace, replay: { seed: replay.seed, path: replay.counterexamplePath, commands: replay.counterexample, shrinks: replay.numShrinks } }]);
  }
  return { runtime, witness };
}

type HouseProof = ReturnType<typeof verifyHouseRuntime>;
export interface HouseCheckpoint {
  readonly questId: string;
  readonly stepId: string;
  readonly roomId: string;
  readonly position: Vec3;
  readonly state: string;
  readonly event: QuestTraceEvent;
}

function actionFor(runtime: CompiledQuest, snapshot: QuestSnapshot, traceEvent: QuestTraceEvent): QuestAction {
  const event = traceEvent.type === 'qaDraws' ? traceEvent.event : traceEvent;
  const action = runtime.enabledActions(snapshot).find((entry) => isDeepStrictEqual(entry.event, event));
  if (!action) throw new Error(`Replay event is not enabled: ${JSON.stringify(event)}`);
  return action;
}

function stepAfter(snapshot: QuestSnapshot, index: number, fallback: number): number {
  return snapshot.context.quests[index]?.stepIndex ?? fallback;
}

function compatibleSuffix(runtime: CompiledQuest, start: QuestSnapshot, from: QuestSnapshot,
  witness: readonly QuestTraceEvent[]): readonly QuestTraceEvent[] | undefined {
  const state = runtime.view(start);
  const matches = (candidate: QuestSnapshot) => {
    const view = runtime.view(candidate);
    return view.roomId === state.roomId && isDeepStrictEqual(view.quests, state.quests) &&
      isDeepStrictEqual(view.playback, state.playback);
  };
  let cursor = from;
  for (const [index, event] of witness.entries()) {
    if (matches(cursor)) {
      let test = start;
      const suffix = witness.slice(index);
      for (const next of suffix) {
        const input = next.type === 'qaDraws' ? next.event : next;
        if (!runtime.enabledEvents(test).some((enabled) => isDeepStrictEqual(enabled, input))) break;
        test = runtime.replay([next], test);
      }
      if (runtime.view(test).outcome === 'completed') return suffix;
    }
    cursor = runtime.replay([event], cursor);
  }
  return matches(cursor) && state.outcome === 'completed' ? [] : undefined;
}

function continueBranch(runtime: CompiledQuest, start: QuestSnapshot, candidate: HouseCandidate): readonly QuestTraceEvent[] {
  const queue: { snapshot: QuestSnapshot; trace: readonly QuestTraceEvent[]; rank: number }[] = [
    { snapshot: start, trace: [], rank: 0 },
  ];
  const seen = new Set([runtime.serialize(start)]);
  // The exhaustive proof has already checked all these edges. For a committed
  // option, find one concrete continuation by preferring later quest steps.
  for (let expanded = 0; queue.length > 0 && expanded < 2048; expanded += 1) {
    const current = queue.pop();
    if (!current) break;
    const view = runtime.view(current.snapshot);
    if (view.outcome === 'completed') return current.trace;
    if (view.outcome !== 'active' || current.trace.length >= maxActions) continue;
    for (const event of runtime.enabledEvents(current.snapshot)) {
      const snapshot = runtime.step(current.snapshot, event);
      const key = runtime.serialize(snapshot);
      if (seen.has(key)) continue;
      seen.add(key);
      const next = runtime.view(snapshot);
      const index = next.quests.findIndex(({ status }) => status === 'active');
      const progress = snapshot.context.quests[index]?.stepIndex ?? 0;
      const playback = next.playback;
      const rank = next.outcome === 'completed' ? Infinity :
        index * 1000 + progress * 20 + (playback?.kind === 'response' ? 10 + playback.lineIndex : 0);
      queue.push({ snapshot, trace: [...current.trace, event], rank });
    }
    queue.sort((a, b) => a.rank - b.rank || b.trace.length - a.trace.length);
  }
  return prove(runtime, candidate.source, start).witness;
}

function branchEvents(step: ExtendedQuestStep, action: QuestAction, actions: readonly QuestAction[], draws: boolean) {
  const alternatives: { key: string; event: QuestTraceEvent }[] = [];
  if (step.trigger.kind === 'choice') {
    for (const option of step.trigger.options) {
      const choice = actions.find(({ event }) => event.type === 'choice' && event.optionId === option.optionId)
        ?? actions.find(({ event }) => event.type === 'speechRecognized' && event.optionId === option.optionId)
        ?? actions.find(({ event }) => event.type === 'tap' && option.entityIds.includes(event.entityId));
      if (choice) alternatives.push({ key: `${step.stepId}/${option.optionId}`, event: choice.event });
    }
  }
  if (draws) {
    const draw = step.effects.find((effect) => effect.kind === 'drawVariant');
    draw?.choices.forEach((choice, index) => alternatives.push({
      key: `${step.stepId}/${choice}`, event: { type: 'qaDraws', event: action.event, indices: [index] },
    }));
  }
  return alternatives;
}

export function playHouse(candidate: HouseCandidate, spatial: HouseSpatial, proof: HouseProof, metrics: Record<string, unknown>) {
  const { runtime, witness } = proof;
  const selected = new Set(candidate.quests.map(({ questId }) => questId));
  const pending: { start: QuestSnapshot; prefix: readonly QuestTraceEvent[]; witness: readonly QuestTraceEvent[]; position: Vec3 }[] = [];
  pending.push({ start: runtime.initial(), prefix: [], witness, position: runtime.view(runtime.initial()).spawn.position });
  const checkpoints: HouseCheckpoint[] = [];
  const traces: QuestTraceEvent[][] = [];
  const visited = new Set<string>();
  const skipped = new Set<string>();
  const branches = new Set<string>();
  const choiceCoverage = new Set<string>();
  const drawCoverage = new Set<string>();
  let actionTotal = 0;
  let movementTotal = 0;
  let restored = 0;
  const required = new Set(candidate.quests.flatMap(({ steps }) => steps.map(({ stepId }) => stepId)));
  for (const run of pending) {
    let snapshot = run.start;
    let position = run.position;
    let movement = 0;
    const trace = [...run.prefix];
    if (run.witness.length + trace.length > maxActions) return fail(candidate.source, 'quest.bot.budget', 'Exceeded action budget.');
    for (const [actionIndex, event] of run.witness.entries()) {
      try {
        const view = runtime.view(snapshot);
        const activeIndex = view.quests.findIndex(({ status }) => status === 'active');
        const quest = candidate.prefix[activeIndex];
        const step = quest?.steps[snapshot.context.quests[activeIndex]?.stepIndex ?? -1];
        const action = actionFor(runtime, snapshot, event);
        const movementAnchor = action.anchors.find(({ roomId }) => roomId === view.roomId);
        if (movementAnchor) {
          const nav = spatial.nav.get(view.roomId);
          const scene = spatial.scenes.get(view.roomId);
          if (!nav || !scene) throw new Error(`No navmesh for ${view.roomId}.`);
          const approach = movementAnchor.kind === 'npc' && step ? houseNpcApproach(candidate, scene, nav,
            movementAnchor.entityId, step.stepId, snapshot.context.fields, candidate.source).approach : movementAnchor.position;
          const path = nav.findPath(position, approach);
          if (!path.reachable) throw new Error(`Cannot reach ${view.roomId}/${movementAnchor.entityId} from current pose.`);
          movement += path.waypoints.length;
          if (movement > maxMovementWaypoints) throw new Error('Exceeded movement waypoint budget.');
          position = approach;
        }
        const next = runtime.replay([event], snapshot);
        if (runtime.serialize(next) === runtime.serialize(snapshot)) throw new Error('Witness action made no progress.');
        if (quest && step) {
          const currentIndex = stepAfter(snapshot, activeIndex, -1);
          const alreadyPlaying = view.playback?.kind === 'response';
          const interaction = action.event;
          const playsObjective = interaction.type === 'tap' || interaction.type === 'talkTo' ||
            interaction.type === 'giveProp' || interaction.type === 'useHeld' || interaction.type === 'choice' ||
            interaction.type === 'speechRecognized' || interaction.type === 'speechUnavailable' ||
            interaction.type === 'advanceTime' || interaction.type === 'useDoor' &&
            interaction.doorId === step.targetEntityId;
          const nextView = runtime.view(next);
          const progressed = stepAfter(next, activeIndex, currentIndex) > currentIndex ||
            nextView.quests[activeIndex]?.status === 'completed';
          const skippedFrom = progressed ? currentIndex + 1 : currentIndex;
          const skippedTo = nextView.quests[activeIndex]?.status === 'completed' ? quest.steps.length
            : stepAfter(next, activeIndex, currentIndex);
          if (selected.has(quest.questId)) {
            for (const skippedStep of quest.steps.slice(skippedFrom, skippedTo)) skipped.add(skippedStep.stepId);
            if (progressed || !alreadyPlaying && playsObjective &&
                (view.roomId === step.targetRoomId || nextView.roomId === step.targetRoomId ||
                  movementAnchor?.entityId === step.targetEntityId)) {
              const saved = checkedRestore(runtime, snapshot);
              restored += 1;
              const key = JSON.stringify([step.stepId, view.roomId, snapshot.context.fields, snapshot.context.heldPropIds,
                snapshot.context.feedback?.kind, snapshot.context.wait !== null, event]);
              if (!visited.has(key)) {
                checkpoints.push({ questId: quest.questId, stepId: step.stepId,
                  roomId: view.roomId, position, state: runtime.serialize(saved), event });
                visited.add(key);
              }
            }
          }
          const draw = step.effects.find((effect) => effect.kind === 'drawVariant');
          const drawState = draw === undefined ? undefined : next.context.draws[draw.key];
          const freshDraw = draw !== undefined && drawState !== snapshot.context.draws[draw.key];
          if (freshDraw && drawState !== undefined) drawCoverage.add(`${step.stepId}/${drawState}`);
          if (step.trigger.kind === 'choice' && progressed) {
            const selectedOption = snapshot.context.dialogue?.optionId ??
              ((interaction.type === 'choice' || interaction.type === 'speechRecognized') ? interaction.optionId
                : interaction.type === 'tap' ? step.trigger.options.find(({ entityIds }) => entityIds.includes(interaction.entityId))?.optionId : undefined);
            if (selectedOption) choiceCoverage.add(`${step.stepId}/${selectedOption}`);
          }
          for (const branch of branchEvents(step, action, runtime.enabledActions(snapshot), freshDraw)) {
            if (!required.has(step.stepId)) continue;
            const drawBranch = branch.event.type === 'qaDraws';
            const key = drawBranch ? branch.key : `${branch.key}/${snapshot.context.draws['q12Draw'] ?? ''}`;
            if (branches.has(key)) continue;
            branches.add(key);
            let alternative = runtime.replay([branch.event], snapshot);
            const forced = [branch.event];
            // A shortest completion may abort a branch's response and then
            // choose a different option. Commit this real choice before solving.
            while (alternative.context.dialogue !== null &&
                runtime.enabledEvents(alternative).some(({ type }) => type === 'advanceDialogue')) {
              const advance = { type: 'advanceDialogue' } as const;
              forced.push(advance);
              alternative = runtime.step(alternative, advance);
            }
            if (drawBranch && runtime.serialize(alternative) === runtime.serialize(next)) continue;
            const suffix = compatibleSuffix(runtime, alternative, next, run.witness.slice(actionIndex + 1))
              ?? continueBranch(runtime, alternative, candidate);
            pending.push({ start: snapshot, prefix: [...trace], witness: [...forced, ...suffix], position });
          }
        }
        if (snapshot.context.roomId !== next.context.roomId) position = runtime.view(next).spawn.position;
        snapshot = next;
        trace.push(event);
        actionTotal += 1;
      } catch (error) {
        if (error instanceof GateFailure) throw error;
        throw new GateFailure([{ file: candidate.source, path: [], rule: 'quest.bot.stall',
          message: error instanceof Error ? error.message : String(error), trace: [...trace, event], replay: runtime.serialize(snapshot) }]);
      }
    }
    if (runtime.view(snapshot).outcome !== 'completed' ||
        !isDeepStrictEqual(runtime.completedQuestIds(snapshot), candidate.prefix.map(({ questId }) => questId)) ||
        runtime.serialize(runtime.replay(trace)) !== runtime.serialize(snapshot)) {
      return fail(candidate.source, 'quest.bot.replay', 'The completed prerequisite chain differs when replayed from its initial state.');
    }
    traces.push(trace);
    movementTotal += movement;
  }
  const covered = new Set(checkpoints.map(({ stepId }) => stepId));
  const steps = candidate.quests.flatMap((quest) => quest.steps);
  const missing = steps.filter(({ stepId }) => !covered.has(stepId) && !skipped.has(stepId)).map(({ stepId }) => stepId);
  const requiredBranches = steps.flatMap((step) => [
    ...(step.trigger.kind === 'choice' ? step.trigger.options.map(({ optionId }) => [choiceCoverage, `${step.stepId}/${optionId}`] as const) : []),
    ...step.effects.flatMap((effect) => effect.kind === 'drawVariant'
      ? effect.choices.map((choice) => [drawCoverage, `${step.stepId}/${choice}`] as const) : []),
  ]);
  const missingBranches = requiredBranches.filter(([set, key]) => !set.has(key)).map(([, key]) => key);
  Object.assign(metrics, {
    completeReplays: pending.length, checkpoints: checkpoints.length, restores: restored,
    steps: covered.size, skippedSteps: [...skipped].sort(), choices: [...choiceCoverage].sort(), draws: [...drawCoverage].sort(),
    actions: actionTotal, movementWaypoints: movementTotal, maxActions, maxMovementWaypoints,
  });
  if (missing.length || missingBranches.length) {
    return fail(candidate.source, 'quest.bot.coverage', `Missing steps: ${missing.join(', ')}. Missing branches: ${missingBranches.join(', ')}.`);
  }
  return { checkpoints, traces };
}
