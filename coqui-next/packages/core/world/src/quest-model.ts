import type { QuestCondition, QuestEffect, QuestLine, QuestTrigger, Rng } from '@coqui/contracts';
import { uniformFloat64 } from 'pure-rand/distribution/uniformFloat64';
import { xoroshiro128plus, xoroshiro128plusFromState } from 'pure-rand/generator/xoroshiro128plus';
import {
  usableAnchor, verifiedAnchor, type CompiledDefinition, type CompiledStep,
  type QuestAnchor, type QuestPortal,
} from './quest-definition';

type Interaction =
  | { readonly type: 'tap'; readonly entityId: string }
  | { readonly type: 'talkTo'; readonly npcId: string }
  | { readonly type: 'giveProp'; readonly propId: string; readonly npcId: string };

export type QuestEvent =
  | Interaction
  | { readonly type: 'useDoor'; readonly doorId: string }
  | { readonly type: 'advanceDialogue' }
  | { readonly type: 'abortDialogue' }
  | { readonly type: 'advanceTime'; readonly milliseconds: number }
  | { readonly type: 'fulfillNeed'; readonly needId: string }
  | { readonly type: 'drawRandom' };

export interface QuestAction {
  readonly event: QuestEvent;
  readonly anchors: readonly QuestAnchor[];
}

export interface QuestProgress {
  readonly stepIndex: number;
  readonly status: 'active' | 'completed' | 'abandoned';
}

interface PendingDialogue {
  readonly questIndex: number;
  readonly roomId: string;
  readonly lineIndex: number;
}

export interface QuestState {
  readonly roomId: string;
  readonly spawnId: string;
  readonly quests: readonly QuestProgress[];
  readonly heldPropIds: readonly string[];
  readonly lockedDoorIds: readonly string[];
  readonly trueFlags: readonly string[];
  readonly taughtVocabIds: readonly string[];
  readonly dialogue: PendingDialogue | null;
  readonly daily: {
    readonly nowMs: number;
    readonly fulfilledNeedIds: readonly string[];
  };
  readonly random: {
    readonly state: readonly number[];
    readonly lastValue: number | null;
  };
}

export type QuestObjective =
  | {
    readonly kind: 'step';
    readonly questId: string;
    readonly stepId: string;
    readonly hudPrompt: string;
    readonly targetRoomId: string;
    readonly targetEntityId: string;
    readonly trigger: QuestTrigger;
    readonly anchors: readonly QuestAnchor[];
  }
  | {
    readonly kind: 'dialogue';
    readonly questId: string;
    readonly stepId: string;
    readonly roomId: string;
    readonly lineIndex: number;
    readonly line: Readonly<QuestLine>;
    readonly canAdvance: boolean;
  };

interface ActiveStep {
  readonly questIndex: number;
  readonly questId: string;
  readonly step: CompiledStep;
}

const DAY_MS = 86_400_000;

function setMembership(ids: readonly string[], id: string, present: boolean): readonly string[] {
  if (ids.includes(id) === present) return ids;
  return present ? [...ids, id].sort() : ids.filter((value) => value !== id);
}

export function initialQuestState(definition: CompiledDefinition): QuestState {
  const spawn = definition.rooms.get(definition.initialRoomId)?.defaultSpawn;
  if (spawn === undefined) throw new Error('Compiled quest has no starting spawn');
  return {
    roomId: definition.initialRoomId,
    spawnId: spawn.spawnId,
    quests: definition.quests.map(() => ({ status: 'active', stepIndex: 0 })),
    heldPropIds: definition.initialHeldPropIds,
    lockedDoorIds: definition.initialLockedDoorIds,
    trueFlags: definition.initialTrueFlags,
    taughtVocabIds: [],
    dialogue: null,
    daily: { nowMs: definition.startTimeMs, fulfilledNeedIds: [] },
    random: { state: xoroshiro128plus(definition.seed).getState(), lastValue: null },
  };
}

export function questOutcome(state: QuestState): 'active' | 'completed' | 'abandoned' {
  if (state.quests.some((quest) => quest.status === 'abandoned')) return 'abandoned';
  return state.quests.every((quest) => quest.status === 'completed') ? 'completed' : 'active';
}

function questCompleted(definition: CompiledDefinition, state: QuestState, questId: string): boolean {
  const index = definition.questIndices.get(questId);
  return index === undefined ? definition.externalCompletions.has(questId) : state.quests[index]?.status === 'completed';
}

export function prerequisitesMet(
  definition: CompiledDefinition,
  state: QuestState,
  quest: CompiledDefinition['quests'][number],
): boolean {
  return quest.prerequisites.every((id) => questCompleted(definition, state, id));
}

function activeSteps(definition: CompiledDefinition, state: QuestState): readonly ActiveStep[] {
  return definition.quests.flatMap((quest, questIndex) => {
    const progress = state.quests[questIndex];
    if (progress?.status !== 'active' || !prerequisitesMet(definition, state, quest)) return [];
    const step = quest.steps[progress.stepIndex];
    if (step === undefined) throw new Error('Active quest is missing its current step');
    return [{ questIndex, questId: quest.questId, step }];
  });
}

function conditionMet(definition: CompiledDefinition, state: QuestState, condition: QuestCondition): boolean {
  switch (condition.kind) {
    case 'questCompleted': return questCompleted(definition, state, condition.questId);
    case 'flag': return state.trueFlags.includes(condition.flag) === condition.value;
    case 'holdingProp': return state.heldPropIds.includes(condition.propId);
    case 'doorUnlocked': return !state.lockedDoorIds.includes(condition.doorId);
  }
}

function blockedBy(definition: CompiledDefinition, state: QuestState, step: CompiledStep): string | null {
  const { trigger, preconditions } = step.rule;
  const failed = preconditions.find((condition) => !conditionMet(definition, state, condition));
  if (failed !== undefined) return `guard ${JSON.stringify(failed)} is unmet`;
  if (trigger.kind === 'giveProp' && !state.heldPropIds.includes(trigger.propId)) {
    return `player does not hold "${trigger.propId}"`;
  }
  return null;
}

function readySteps(definition: CompiledDefinition, state: QuestState): readonly ActiveStep[] {
  return activeSteps(definition, state).filter(({ step }) => blockedBy(definition, state, step) === null);
}

function applyEffect(state: QuestState, effect: QuestEffect): QuestState {
  switch (effect.kind) {
    case 'setFlag': return { ...state, trueFlags: setMembership(state.trueFlags, effect.flag, effect.value) };
    case 'giveProp': return { ...state, heldPropIds: setMembership(state.heldPropIds, effect.propId, true) };
    case 'takeProp': return { ...state, heldPropIds: setMembership(state.heldPropIds, effect.propId, false) };
    case 'unlockDoor': return { ...state, lockedDoorIds: setMembership(state.lockedDoorIds, effect.doorId, false) };
    case 'lockDoor': return { ...state, lockedDoorIds: setMembership(state.lockedDoorIds, effect.doorId, true) };
    case 'teachVocab': return { ...state, taughtVocabIds: setMembership(state.taughtVocabIds, effect.vocabId, true) };
  }
}

function finishStep(definition: CompiledDefinition, state: QuestState, current: ActiveStep): QuestState {
  const { questIndex, step } = current;
  const quest = definition.quests[questIndex];
  if (quest === undefined) throw new Error('Step has no compiled quest');
  const effected = step.rule.effects.reduce(applyEffect, state);
  const quests = state.quests.map((progress, index): QuestProgress => {
    if (index !== questIndex) return progress;
    const stepIndex = progress.stepIndex + 1;
    return { stepIndex, status: stepIndex === quest.steps.length ? 'completed' : 'active' };
  });
  return { ...effected, quests, dialogue: null };
}

function beginStep(definition: CompiledDefinition, state: QuestState, current: ActiveStep): QuestState {
  if (current.step.rule.lines.length === 0) return finishStep(definition, state, current);
  return { ...state, dialogue: { questIndex: current.questIndex, roomId: state.roomId, lineIndex: 0 } };
}

function pendingStep(definition: CompiledDefinition, state: QuestState, pending: PendingDialogue): ActiveStep {
  const quest = definition.quests[pending.questIndex];
  const progress = state.quests[pending.questIndex];
  const step = progress === undefined ? undefined : quest?.steps[progress.stepIndex];
  if (quest === undefined || step === undefined || progress?.status !== 'active') {
    throw new Error('Pending dialogue has no active step');
  }
  return { questIndex: pending.questIndex, questId: quest.questId, step };
}

function advanceDialogue(definition: CompiledDefinition, state: QuestState): QuestState {
  const pending = state.dialogue;
  if (pending === null || pending.roomId !== state.roomId) return state;
  const current = pendingStep(definition, state, pending);
  const lineIndex = pending.lineIndex + 1;
  if (lineIndex === current.step.rule.lines.length) return finishStep(definition, state, current);
  return { ...state, dialogue: { ...pending, lineIndex } };
}

function interactionFor(trigger: QuestTrigger): Interaction | null {
  switch (trigger.kind) {
    case 'tap': return { type: 'tap', entityId: trigger.entityId };
    case 'talkTo': return { type: 'talkTo', npcId: trigger.npcId };
    case 'giveProp': return { type: 'giveProp', npcId: trigger.npcId, propId: trigger.propId };
    default: return null;
  }
}

function matchesInteraction(trigger: QuestTrigger, event: Interaction): boolean {
  switch (event.type) {
    case 'tap': return trigger.kind === 'tap' && trigger.entityId === event.entityId;
    case 'talkTo': return trigger.kind === 'talkTo' && trigger.npcId === event.npcId;
    case 'giveProp': return trigger.kind === 'giveProp' && trigger.npcId === event.npcId && trigger.propId === event.propId;
  }
}

function usableHere(state: QuestState, step: CompiledStep): QuestAnchor | undefined {
  return step.anchors.find((anchor) => anchor.roomId === state.roomId && usableAnchor(anchor));
}

function unlocked(state: QuestState, portal: QuestPortal): boolean {
  return !state.lockedDoorIds.includes(portal.anchor.entityId);
}

function leaveRoom(
  definition: CompiledDefinition,
  state: QuestState,
  triggeredQuestIndex: number | undefined,
): QuestState {
  let dialogue = state.dialogue;
  const quests = [...state.quests];
  for (const { questIndex, step } of activeSteps(definition, state)) {
    if (questIndex === triggeredQuestIndex) continue;
    const pending = state.dialogue?.questIndex === questIndex ? state.dialogue : null;
    const leavingStepRoom = pending !== null
      ? pending.roomId === state.roomId
      : step.portals.length > 0
        ? step.portals.some((portal) => portal.anchor.roomId === state.roomId)
        : step.rule.targetRoomId === state.roomId;
    if (!leavingStepRoom || step.rule.onExitRoomBehavior === 'keepActive') continue;
    if (pending !== null) dialogue = null;
    if (step.rule.onExitRoomBehavior === 'abandonQuest') {
      const progress = quests[questIndex];
      if (progress !== undefined) quests[questIndex] = { ...progress, status: 'abandoned' };
    }
  }
  return { ...state, dialogue, quests };
}

function planCrossing(definition: CompiledDefinition, state: QuestState, portal: QuestPortal): {
  readonly arrival: QuestState;
  readonly triggered: ActiveStep | undefined;
} {
  const sourceStep = state.dialogue === null
    ? readySteps(definition, state).find(({ step }) => step.portals.includes(portal))
    : undefined;
  const arrival: QuestState = {
    ...leaveRoom(definition, state, sourceStep?.questIndex),
    roomId: portal.toRoomId,
    spawnId: portal.arrival.spawnId,
  };
  if (sourceStep !== undefined || state.dialogue !== null) return { arrival, triggered: sourceStep };
  const arrivalStep = readySteps(definition, arrival).find(({ step }) => {
    const { trigger } = step.rule;
    return trigger.kind === 'enterRoom' && trigger.roomId === arrival.roomId && usableHere(arrival, step) !== undefined;
  });
  return { arrival, triggered: arrivalStep };
}

export function reduceQuest(definition: CompiledDefinition, state: QuestState, event: QuestEvent): QuestState {
  switch (event.type) {
    case 'tap':
    case 'talkTo':
    case 'giveProp': {
      if (state.dialogue !== null) return state;
      const current = readySteps(definition, state).find(({ step }) =>
        matchesInteraction(step.rule.trigger, event) && usableHere(state, step) !== undefined);
      return current === undefined ? state : beginStep(definition, state, current);
    }
    case 'useDoor': {
      const portal = definition.rooms.get(state.roomId)?.portals.get(event.doorId);
      if (portal === undefined || !unlocked(state, portal) || !usableAnchor(portal.anchor)) return state;
      const { arrival, triggered } = planCrossing(definition, state, portal);
      return triggered === undefined ? arrival : beginStep(definition, arrival, triggered);
    }
    case 'advanceDialogue':
      return advanceDialogue(definition, state);
    case 'abortDialogue':
      return state.dialogue === null ? state : { ...state, dialogue: null };
    case 'fulfillNeed':
      if (!definition.dailyNeedIds.includes(event.needId)) return state;
      return {
        ...state,
        daily: { ...state.daily, fulfilledNeedIds: setMembership(state.daily.fulfilledNeedIds, event.needId, true) },
      };
    case 'advanceTime': {
      const nowMs = state.daily.nowMs + event.milliseconds;
      if (!Number.isSafeInteger(event.milliseconds) || event.milliseconds <= 0 || !Number.isSafeInteger(nowMs)) return state;
      const sameDay = Math.floor(nowMs / DAY_MS) === Math.floor(state.daily.nowMs / DAY_MS);
      return { ...state, daily: { nowMs, fulfilledNeedIds: sameDay ? state.daily.fulfilledNeedIds : [] } };
    }
    case 'drawRandom': {
      const generator = xoroshiro128plusFromState(state.random.state);
      const rng: Rng = { next: () => uniformFloat64(generator) };
      const lastValue = rng.next();
      return { ...state, random: { state: generator.getState(), lastValue } };
    }
    default:
      return state;
  }
}

export function objectives(definition: CompiledDefinition, state: QuestState): readonly QuestObjective[] {
  const pending = state.dialogue;
  if (pending !== null) {
    const { questId, step } = pendingStep(definition, state, pending);
    const line = step.rule.lines[pending.lineIndex];
    if (line === undefined) throw new Error('Pending dialogue has no current line');
    return [{
      kind: 'dialogue', questId, stepId: step.rule.stepId, line,
      roomId: pending.roomId, lineIndex: pending.lineIndex, canAdvance: pending.roomId === state.roomId,
    }];
  }
  return readySteps(definition, state).map(({ questId, step }) => ({
    kind: 'step', questId, stepId: step.rule.stepId, hudPrompt: step.rule.hudPrompt,
    targetRoomId: step.rule.targetRoomId, targetEntityId: step.rule.targetEntityId,
    trigger: step.rule.trigger, anchors: step.anchors,
  }));
}

export function enabledQuestActions(definition: CompiledDefinition, state: QuestState): readonly QuestAction[] {
  const actions: QuestAction[] = [];
  for (const [doorId, portal] of definition.rooms.get(state.roomId)?.portals ?? []) {
    if (!unlocked(state, portal) || !usableAnchor(portal.anchor)) continue;
    const { triggered } = planCrossing(definition, state, portal);
    const anchors = triggered?.step.rule.trigger.kind === 'enterRoom'
      ? [portal.anchor, ...triggered.step.anchors]
      : [portal.anchor];
    actions.push({ event: { type: 'useDoor', doorId }, anchors });
  }
  if (state.dialogue !== null) {
    if (state.dialogue.roomId === state.roomId) actions.push({ event: { type: 'advanceDialogue' }, anchors: [] });
    return [...actions, { event: { type: 'abortDialogue' }, anchors: [] }];
  }
  const seen = new Set<string>();
  for (const { step } of readySteps(definition, state)) {
    const event = interactionFor(step.rule.trigger);
    const anchor = usableHere(state, step);
    if (event === null || anchor === undefined) continue;
    const key = JSON.stringify(event);
    if (seen.has(key)) continue;
    seen.add(key);
    actions.push({ event, anchors: [anchor] });
  }
  return actions;
}

function reachableRooms(definition: CompiledDefinition, state: QuestState): ReadonlySet<string> {
  const reached = new Set([state.roomId]);
  for (const roomId of reached) {
    for (const portal of definition.rooms.get(roomId)?.portals.values() ?? []) {
      if (unlocked(state, portal) && verifiedAnchor(portal.anchor)) reached.add(portal.toRoomId);
    }
  }
  return reached;
}

function targetIssue(
  definition: CompiledDefinition,
  state: QuestState,
  step: CompiledStep,
  reached: ReadonlySet<string>,
): string | null {
  const blocked = blockedBy(definition, state, step);
  if (blocked !== null) return blocked;
  if (step.anchors.length === 0) return 'target has no spatial anchor';
  const usable = step.anchors.filter(usableAnchor);
  if (usable.length === 0) return 'target is unspawned, invisible, non-interactable, or outside the walkable navmesh';
  const verified = usable.filter(verifiedAnchor);
  if (verified.length === 0) return 'no baked walkability evidence for the target anchor';
  const { trigger } = step.rule;
  if (trigger.kind === 'useDoor') {
    if (state.lockedDoorIds.includes(trigger.doorId)) return 'target door is locked';
    return verified.some((anchor) => reached.has(anchor.roomId)) ? null : 'no unlocked path to the door source';
  }
  if (trigger.kind === 'enterRoom') {
    for (const roomId of reached) {
      for (const portal of definition.rooms.get(roomId)?.portals.values() ?? []) {
        if (portal.toRoomId === trigger.roomId && unlocked(state, portal) && verifiedAnchor(portal.anchor)) return null;
      }
    }
    return 'no reachable, unlocked entry into the target room';
  }
  return verified.some((anchor) => reached.has(anchor.roomId)) ? null : 'no unlocked path to the target room';
}

export function affordanceIssues(definition: CompiledDefinition, state: QuestState): readonly string[] {
  // A pending dialogue offers abort everywhere, and advance in its interaction room.
  if (state.dialogue !== null) return [];
  const reached = reachableRooms(definition, state);
  const issues: string[] = [];
  for (const { questId, step } of activeSteps(definition, state)) {
    const issue = targetIssue(definition, state, step, reached);
    if (issue === null) return [];
    issues.push(`${questId}/${step.rule.stepId}: ${issue}`);
  }
  return issues.length === 0 ? ['No active quest objective'] : issues;
}
