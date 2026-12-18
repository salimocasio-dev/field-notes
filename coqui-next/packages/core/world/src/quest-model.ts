import type { ExtendedQuestCondition, ExtendedQuestStep, ExtendedQuestTrigger, QuestChoiceOption, QuestLine } from '@coqui/contracts';
import { uniformFloat64 } from 'pure-rand/distribution/uniformFloat64';
import { xoroshiro128plus, xoroshiro128plusFromState } from 'pure-rand/generator/xoroshiro128plus';
import {
  isFamilyHouseQuest, usableAnchor, verifiedAnchor, type CompiledDefinition, type CompiledStep,
  type QuestAnchor, type QuestPortal,
} from './quest-definition';
import {
  applyQuestEffects, dayAt, DAY_MS, ownValue, setMembership, type DrawSelector,
  type QuestDialogue, type QuestFeedback, type QuestProgress, type QuestState,
} from './quest-state';

export type { QuestProgress, QuestState } from './quest-state';

type Interaction =
  | { readonly type: 'tap'; readonly entityId: string }
  | { readonly type: 'talkTo'; readonly npcId: string }
  | { readonly type: 'giveProp'; readonly propId: string; readonly npcId: string }
  | { readonly type: 'useDoor'; readonly doorId: string }
  | { readonly type: 'useHeld'; readonly propId: string }
  | { readonly type: 'choice'; readonly optionId: string }
  | { readonly type: 'speechRecognized'; readonly turnSlotId: string; readonly optionId?: string }
  | { readonly type: 'speechUnavailable'; readonly turnSlotId: string };

export type QuestEvent =
  | Interaction
  | { readonly type: 'advanceDialogue' }
  | { readonly type: 'abortDialogue' }
  | { readonly type: 'idleTimeout' }
  | { readonly type: 'speechCue'; readonly turnSlotId: string; readonly cue: 'opening' | 'retry' | 'firstMiss' | { readonly redirect: number } }
  | { readonly type: 'advanceTime'; readonly milliseconds: number }
  | { readonly type: 'fulfillNeed'; readonly needId: string }
  | { readonly type: 'drawRandom' };

export interface QuestAction {
  readonly event: QuestEvent;
  readonly anchors: readonly QuestAnchor[];
}

export type QuestPlayback = {
  readonly kind: 'response' | QuestFeedback['kind'];
  readonly questId: string;
  readonly stepId: string;
  readonly lineIndex: number;
  readonly line: Readonly<QuestLine>;
  readonly canAdvance: boolean;
};

export type QuestObjective =
  | {
    readonly kind: 'step';
    readonly questId: string;
    readonly stepId: string;
    readonly hudPrompt: string;
    readonly targetRoomId: string;
    readonly targetEntityId: string;
    readonly trigger: ExtendedQuestTrigger;
    readonly anchors: readonly QuestAnchor[];
    readonly inkKnot?: string;
    readonly localDoor?: true;
    readonly entryDoorId?: string;
    readonly doorway?: NonNullable<ExtendedQuestStep['doorway']>;
  }
  | ({
    readonly kind: 'dialogue';
    readonly roomId: string;
  } & Omit<QuestPlayback, 'kind'>);

interface ActiveStep {
  readonly questIndex: number;
  readonly questId: string;
  readonly step: CompiledStep;
}

interface InteractionMatch {
  readonly current: ActiveStep;
  readonly anchors: readonly QuestAnchor[];
  readonly option?: QuestChoiceOption;
}

export function initialQuestState(definition: CompiledDefinition): QuestState {
  const spawn = definition.rooms.get(definition.initialRoomId)?.defaultSpawn;
  if (spawn === undefined) throw new Error('Compiled quest has no starting spawn');
  return engage(definition, activate(definition, {
    roomId: definition.initialRoomId,
    spawnId: spawn.spawnId,
    quests: definition.quests.map(() => ({ status: 'active', stepIndex: 0 })),
    heldPropIds: definition.initialHeldPropIds,
    lockedDoorIds: definition.initialLockedDoorIds,
    trueFlags: definition.initialTrueFlags,
    taughtVocabIds: [],
    dialogue: null, feedback: null, wait: null, sleep: null,
    fields: definition.initialFields, draws: definition.initialDraws,
    provenNeeds: definition.initialProvenNeeds, checks: [],
    daily: { nowMs: definition.startTimeMs, fulfilledNeedIds: [] },
    random: { state: xoroshiro128plus(definition.seed).getState(), lastValue: null },
  }));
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

function conditionMet(definition: CompiledDefinition, state: QuestState, condition: ExtendedQuestCondition): boolean {
  switch (condition.kind) {
    case 'questCompleted': return questCompleted(definition, state, condition.questId);
    case 'flag': return state.trueFlags.includes(condition.flag) === condition.value;
    case 'holdingProp': return state.heldPropIds.includes(condition.propId);
    case 'doorUnlocked': return !state.lockedDoorIds.includes(condition.doorId);
    case 'stateEquals': return ownValue(state.fields, condition.key) === condition.value;
    case 'drawIn': {
      const draw = ownValue(state.draws, condition.key);
      return draw !== undefined && condition.values.includes(draw);
    }
  }
}

function updateProgress(state: QuestState, questIndex: number, update: (progress: QuestProgress) => QuestProgress): QuestState {
  return { ...state, quests: state.quests.map((progress, index) => index === questIndex ? update(progress) : progress) };
}

function nextStep(definition: CompiledDefinition, state: QuestState, questIndex: number): QuestState {
  return updateProgress(state, questIndex, ({ stepIndex }) => ({
    stepIndex: stepIndex + 1, status: stepIndex + 1 === definition.quests[questIndex]?.steps.length ? 'completed' : 'active',
  }));
}

function activate(definition: CompiledDefinition, initial: QuestState, before?: QuestState): QuestState {
  const seen = new Set(before === undefined ? [] : activeSteps(definition, before).map(({ step }) => step));
  let state = initial;
  for (;;) {
    const entry = activeSteps(definition, state).find(({ step }) => !seen.has(step));
    if (entry === undefined) return state;
    seen.add(entry.step);
    const { skipIf } = entry.step.rule;
    if (skipIf.length !== 0 && skipIf.every((condition) => conditionMet(definition, state, condition))) {
      state = nextStep(definition, state, entry.questIndex);
    }
  }
}

function blockedBy(definition: CompiledDefinition, state: QuestState, step: CompiledStep): string | null {
  const { trigger, preconditions } = step.rule;
  const failed = preconditions.find((condition) => !conditionMet(definition, state, condition));
  if (failed !== undefined) return `guard ${JSON.stringify(failed)} is unmet`;
  if ((trigger.kind === 'giveProp' || trigger.kind === 'useHeld') && !state.heldPropIds.includes(trigger.propId)) {
    return `player does not hold "${trigger.propId}"`;
  }
  return null;
}

function readySteps(definition: CompiledDefinition, state: QuestState): readonly ActiveStep[] {
  return activeSteps(definition, state).filter(({ step }) => blockedBy(definition, state, step) === null);
}

function inStepRoom(state: QuestState, step: CompiledStep): boolean {
  return step.portals.length > 0
    ? step.portals.some(({ anchor }) => anchor.roomId === state.roomId)
    : step.rule.targetRoomId === state.roomId;
}

function engage(definition: CompiledDefinition, state: QuestState): QuestState {
  if (state.feedback !== null) return state;
  if (state.dialogue !== null || state.sleep !== null) return state.wait === null ? state : { ...state, wait: null };
  const ready = readySteps(definition, state);
  let next = state;
  const promptSteps = ready.filter(({ step }) =>
    step.rule.trigger.kind === 'enterRoom' || inStepRoom(state, step));
  for (const { questIndex, step } of promptSteps) {
    if (step.rule.inkKnot === undefined || next.quests[questIndex]?.prompted === true) continue;
    next = updateProgress(next, questIndex, (progress) => ({ ...progress, prompted: true }));
    const lines = step.prompt();
    if (lines.length !== 0) {
      return { ...next, wait: null, feedback: { kind: 'prompt', questIndex, roomId: state.roomId, lineIndex: 0, lines } };
    }
  }
  const waiting = ready.find(({ step }) => step.rule.trigger.kind === 'wait' && inStepRoom(state, step));
  if (waiting?.questIndex === next.wait?.questIndex) return next;
  const trigger = waiting?.step.rule.trigger;
  const wait = waiting !== undefined && trigger?.kind === 'wait'
    ? { questIndex: waiting.questIndex, remainingMs: trigger.milliseconds } : null;
  return { ...next, wait };
}

function currentStep(definition: CompiledDefinition, state: QuestState, questIndex: number): ActiveStep {
  const quest = definition.quests[questIndex];
  const progress = state.quests[questIndex];
  const step = progress === undefined ? undefined : quest?.steps[progress.stepIndex];
  if (quest === undefined || step === undefined || progress?.status !== 'active') {
    throw new Error('Quest activity has no active step');
  }
  return { questIndex, questId: quest.questId, step };
}

function chosenOption(step: CompiledStep, optionId: string | undefined): QuestChoiceOption | undefined {
  const { trigger } = step.rule;
  return trigger.kind === 'choice' && optionId !== undefined
    ? trigger.options.find((option) => option.optionId === optionId) : undefined;
}

function responseLines(
  step: CompiledStep, option: QuestChoiceOption | undefined, speech: QuestDialogue['speech'],
): readonly QuestLine[] {
  const { rule } = step;
  if (speech === 'assisted' && rule.trigger.kind === 'speech' && rule.trigger.turnKind === 'tutorial') {
    const assisted = step.cue(`${rule.stepId}_assisted`);
    if (assisted.length !== 0) return assisted;
  }
  const result = rule.lines.length === 0 ? step.cue(`${rule.stepId}_result`) : rule.lines;
  const model = speech === 'assisted' && rule.trigger.kind === 'speech' && rule.trigger.turnKind === 'plain'
    ? step.cue(`${rule.stepId}_model`)
    : option !== undefined && speech !== 'recognized' && rule.trigger.kind === 'choice' && rule.trigger.speech !== null
      ? step.cue(`${rule.stepId}_${option.optionId}_model`) : [];
  return [...model, ...result, ...option?.lines ?? []];
}

function finishStep(
  definition: CompiledDefinition, state: QuestState, current: ActiveStep,
  selectDraw?: DrawSelector, option?: QuestChoiceOption,
): QuestState {
  const { questIndex, step } = current;
  const effects = option === undefined ? step.rule.effects : [...step.rule.effects, ...option.effects];
  const effected = applyQuestEffects(state, effects, state.quests[questIndex]?.assisted !== true, selectDraw);
  const next = activate(definition, { ...nextStep(definition, effected, questIndex), dialogue: null, wait: null }, state);
  const progress = state.quests[questIndex];
  const successor = readySteps(definition, next).find((candidate) => candidate.questIndex === questIndex)?.step;
  const trigger = step.rule.trigger;
  const sleep = successor?.rule.trigger;
  if (trigger.kind === 'tap' && sleep?.kind === 'sleep' && trigger.entityId === sleep.entityId &&
      next.quests[questIndex]?.stepIndex === (progress?.stepIndex ?? -2) + 1 &&
      successor !== undefined && localAnchors(next, successor.anchors, sleep.entityId).length !== 0) {
    return { ...next, sleep: { questIndex, roomId: next.roomId, fromDay: dayAt(next.daily.nowMs) } };
  }
  return next;
}

function beginStep(
  definition: CompiledDefinition, state: QuestState, current: ActiveStep,
  selectDraw?: DrawSelector, option?: QuestChoiceOption, speech?: QuestDialogue['speech'],
): QuestState {
  const start = { ...state, feedback: null, wait: null };
  if (responseLines(current.step, option, speech).length === 0) return finishStep(definition, start, current, selectDraw, option);
  return {
    ...start, dialogue: {
      questIndex: current.questIndex, roomId: state.roomId, lineIndex: 0,
      ...(option === undefined ? {} : { optionId: option.optionId }),
      ...(speech === undefined ? {} : { speech }),
    },
  };
}

function advanceDialogue(definition: CompiledDefinition, state: QuestState, selectDraw?: DrawSelector): QuestState {
  const pending = state.dialogue;
  if (pending === null) {
    const feedback = state.feedback;
    if (feedback === null || feedback.roomId !== state.roomId) return state;
    const lineIndex = feedback.lineIndex + 1;
    return { ...state, feedback: lineIndex === feedback.lines.length ? null : { ...feedback, lineIndex } };
  }
  if (pending.roomId !== state.roomId) return state;
  const current = currentStep(definition, state, pending.questIndex);
  const option = chosenOption(current.step, pending.optionId);
  const lineIndex = pending.lineIndex + 1;
  if (lineIndex === responseLines(current.step, option, pending.speech).length) return finishStep(definition, state, current, selectDraw, option);
  return { ...state, dialogue: { ...pending, lineIndex } };
}

function spatialEntity(event: Interaction): string | undefined {
  switch (event.type) {
    case 'tap': return event.entityId;
    case 'talkTo':
    case 'giveProp': return event.npcId;
    case 'useDoor': return event.doorId;
    default: return undefined;
  }
}

function matches(trigger: ExtendedQuestTrigger, event: Interaction): boolean {
  switch (trigger.kind) {
    case 'tap': return event.type === 'tap' && trigger.entityId === event.entityId;
    case 'tapAny': return event.type === 'tap' && trigger.entityIds.includes(event.entityId);
    case 'sleep': return event.type === 'tap' && trigger.entityId === event.entityId;
    case 'talkTo': return event.type === 'talkTo' && trigger.npcId === event.npcId;
    case 'giveProp': return event.type === 'giveProp' && trigger.npcId === event.npcId && trigger.propId === event.propId;
    case 'useHeld': return event.type === 'useHeld' && trigger.propId === event.propId;
    case 'useDoor': return event.type === 'useDoor' && trigger.doorId === event.doorId;
    case 'speech': return (event.type === 'speechRecognized' && event.optionId === undefined || event.type === 'speechUnavailable') &&
      trigger.turnSlotId === event.turnSlotId;
    default: return false;
  }
}

function choose(trigger: Extract<ExtendedQuestTrigger, { kind: 'choice' }>, event: Interaction): QuestChoiceOption | undefined {
  if (event.type === 'tap') return trigger.options.find(({ entityIds }) => entityIds.includes(event.entityId));
  if (event.type === 'choice' && trigger.buttons ||
      event.type === 'speechRecognized' && trigger.speech?.turnSlotId === event.turnSlotId) {
    return trigger.options.find(({ optionId }) => optionId === event.optionId);
  }
  return undefined;
}

function localAnchors(state: QuestState, anchors: readonly QuestAnchor[], id?: string): readonly QuestAnchor[] {
  return anchors.filter((anchor) => anchor.roomId === state.roomId && usableAnchor(anchor) &&
    (id === undefined || anchor.entityId === id));
}

function interactionMatch(definition: CompiledDefinition, state: QuestState, event: Interaction): InteractionMatch | undefined {
  if (state.dialogue !== null || state.sleep !== null) return undefined;
  const id = spatialEntity(event);
  if (state.feedback?.kind === 'speech') return undefined;
  if (state.feedback !== null && (id === undefined && event.type !== 'choice' && event.type !== 'useHeld' ||
      !currentStep(definition, state, state.feedback.questIndex).step.rule.interruptibleAudio)) return undefined;
  for (const current of readySteps(definition, state)) {
    const { step } = current;
    if (!inStepRoom(state, step)) continue;
    const { trigger } = step.rule;
    const option = trigger.kind === 'choice' ? choose(trigger, event) : undefined;
    if (option === undefined && !matches(trigger, event)) continue;
    const anchors = id === undefined ? [] : localAnchors(state, step.anchors, id);
    if (id !== undefined && anchors.length === 0) continue;
    return { current, anchors, ...(option === undefined ? {} : { option }) };
  }
  return undefined;
}

export function usablePortal(state: QuestState, portal: QuestPortal): boolean {
  return !state.lockedDoorIds.includes(portal.anchor.entityId) && usableAnchor(portal.anchor);
}

function leaveRoom(definition: CompiledDefinition, state: QuestState, triggeredQuestIndex: number | undefined): QuestState {
  let next: QuestState = { ...state, feedback: null, wait: null };
  for (const { questIndex, step } of activeSteps(definition, state)) {
    if (questIndex === triggeredQuestIndex) continue;
    const pending = state.dialogue?.questIndex === questIndex ? state.dialogue : null;
    const leavingStepRoom = pending !== null ? pending.roomId === state.roomId : inStepRoom(state, step);
    if (!leavingStepRoom || step.rule.onExitRoomBehavior === 'keepActive') continue;
    if (pending !== null) next = { ...next, dialogue: null };
    if (state.sleep?.questIndex === questIndex) next = { ...next, sleep: null };
    next = updateProgress(next, questIndex, ({ stepIndex }) => ({
      stepIndex, status: step.rule.onExitRoomBehavior === 'abandonQuest' ? 'abandoned' : 'active',
    }));
  }
  return next;
}

function planCrossing(definition: CompiledDefinition, state: QuestState, portal: QuestPortal, source?: ActiveStep): {
  readonly arrival: QuestState;
  readonly triggered: ActiveStep | undefined;
} {
  const departed = portal.toRoomId === state.roomId ? state : leaveRoom(definition, state, source?.questIndex);
  const arrival: QuestState = { ...departed, roomId: portal.toRoomId, spawnId: portal.arrival.spawnId };
  if (source !== undefined || state.dialogue !== null || state.sleep !== null) return { arrival, triggered: source };
  const arrivalStep = readySteps(definition, arrival).find(({ step }) => {
    const { trigger } = step.rule;
    return trigger.kind === 'enterRoom' && trigger.roomId === arrival.roomId &&
      (step.entryPortals.length === 0 ? localAnchors(arrival, step.anchors).length !== 0 : step.entryPortals.includes(portal));
  });
  return { arrival, triggered: arrivalStep };
}

function hintFor(definition: CompiledDefinition, state: QuestState, event: Interaction) {
  if (state.dialogue !== null || state.sleep !== null) return undefined;
  for (const current of readySteps(definition, state)) {
    if (state.roomId !== current.step.rule.targetRoomId) continue;
    for (const { rule, anchors } of current.step.hints) {
      if (!matches(rule.trigger, event)) continue;
      if (event.type === 'giveProp' && !state.heldPropIds.includes(event.propId)) continue;
      const usable = localAnchors(state, anchors, spatialEntity(event));
      if (usable.length !== 0) return { current, anchors: usable, line: rule.line };
    }
  }
  return undefined;
}

function giveFeedback(state: QuestState, current: ActiveStep, kind: 'help' | 'hint', line: QuestLine): QuestState {
  return {
    ...updateProgress(state, current.questIndex, (progress) => ({ ...progress, assisted: true })),
    feedback: { kind, questIndex: current.questIndex, roomId: state.roomId, lines: [line], lineIndex: 0 },
  };
}

function blocksTravel(definition: CompiledDefinition, state: QuestState): boolean {
  if (state.feedback === null) return false;
  const step = currentStep(definition, state, state.feedback.questIndex).step.rule;
  return state.feedback.kind === 'speech' || !step.interruptibleAudio ||
    state.feedback.kind === 'prompt' && step.trigger.kind === 'enterRoom';
}

function canAbortAudio(definition: CompiledDefinition, state: QuestState): boolean {
  if (state.dialogue !== null) return true;
  const feedback = state.feedback;
  return feedback !== null && feedback.kind !== 'speech' && (feedback.kind !== 'prompt' ||
    currentStep(definition, state, feedback.questIndex).step.rule.trigger.kind !== 'enterRoom');
}

function interact(definition: CompiledDefinition, state: QuestState, event: Interaction, selectDraw?: DrawSelector): QuestState {
  const match = interactionMatch(definition, state, event);
  if (event.type === 'useDoor') {
    const portal = definition.rooms.get(state.roomId)?.portals.get(event.doorId);
    if (match === undefined) {
      const hint = hintFor(definition, state, event);
      if (hint !== undefined) return state.feedback === null ? giveFeedback(state, hint.current, 'hint', hint.line) : state;
    }
    if (match?.current.step.localDoor === true) return beginStep(definition, state, match.current, selectDraw);
    if (portal === undefined || !usablePortal(state, portal) || blocksTravel(definition, state)) return state;
    const { arrival, triggered } = planCrossing(definition, state, portal, match?.current);
    return triggered === undefined ? arrival : beginStep(definition, arrival, triggered, selectDraw);
  }
  if (match === undefined) {
    const hint = hintFor(definition, state, event);
    return hint === undefined || state.feedback !== null ? state : giveFeedback(state, hint.current, 'hint', hint.line);
  }
  if (match.current.step.rule.trigger.kind === 'sleep') {
    return {
      ...state, feedback: null,
      sleep: { questIndex: match.current.questIndex, roomId: state.roomId, fromDay: dayAt(state.daily.nowMs) },
    };
  }
  const next = event.type === 'speechUnavailable'
    ? updateProgress(state, match.current.questIndex, (progress) => ({ ...progress, assisted: true })) : state;
  const speech = event.type === 'speechUnavailable' ? 'assisted' : event.type === 'speechRecognized' ? 'recognized' : undefined;
  return beginStep(definition, next, match.current, selectDraw, match.option, speech);
}

function advanceTime(definition: CompiledDefinition, state: QuestState, ms: number, selectDraw?: DrawSelector): QuestState {
  const nowMs = state.daily.nowMs + ms;
  if (!Number.isSafeInteger(ms) || ms <= 0 || !Number.isSafeInteger(nowMs)) return state;
  const day = dayAt(nowMs);
  const sameDay = day === dayAt(state.daily.nowMs);
  const next = { ...state, daily: { nowMs, fulfilledNeedIds: sameDay ? state.daily.fulfilledNeedIds : [] } };
  const { sleep, wait } = state;
  if (sleep !== null && sleep.roomId === state.roomId && day > sleep.fromDay) {
    return beginStep(definition, { ...next, sleep: null }, currentStep(definition, state, sleep.questIndex), selectDraw);
  }
  if (wait === null || state.feedback !== null) return next;
  if (ms < wait.remainingMs) return { ...next, wait: { ...wait, remainingMs: wait.remainingMs - ms } };
  return beginStep(definition, next, currentStep(definition, state, wait.questIndex), selectDraw);
}

function idleHelp(definition: CompiledDefinition, state: QuestState): ActiveStep | undefined {
  if (state.feedback !== null || state.dialogue !== null || state.sleep !== null) return undefined;
  return readySteps(definition, state).find(({ questId, step }) => step.rule.helpLine !== undefined &&
    (isFamilyHouseQuest(questId) || inStepRoom(state, step)));
}

function speechFeedback(
  definition: CompiledDefinition, state: QuestState, event: Extract<QuestEvent, { type: 'speechCue' }>,
): QuestState {
  if (state.dialogue !== null || state.feedback !== null || state.sleep !== null) return state;
  const current = readySteps(definition, state).find(({ step }) => {
    const { trigger } = step.rule;
    const turn = trigger.kind === 'speech' ? trigger : trigger.kind === 'choice' ? trigger.speech : null;
    return inStepRoom(state, step) && turn?.turnSlotId === event.turnSlotId;
  });
  if (current === undefined) return state;
  const { questIndex, step } = current;
  const { stepId, trigger, helpLine } = step.rule;
  const lines = typeof event.cue === 'object' ? step.cue(`${stepId}_redirect${String(event.cue.redirect)}`)
    : event.cue === 'retry' ? step.cue('house_now_you')
      : event.cue === 'firstMiss' ? helpLine === undefined ? [] : [helpLine]
        : trigger.kind === 'speech' && trigger.turnKind === 'plain'
          ? [...step.cue(`${stepId}_model`), ...step.cue('house_now_you')] : [];
  return lines.length === 0 ? state
    : { ...state, feedback: { kind: 'speech', questIndex, roomId: state.roomId, lines, lineIndex: 0 } };
}

function applyEvent(definition: CompiledDefinition, state: QuestState, event: QuestEvent, selectDraw?: DrawSelector): QuestState {
  switch (event.type) {
    case 'tap':
    case 'talkTo':
    case 'giveProp':
    case 'useDoor':
    case 'useHeld':
    case 'choice':
    case 'speechRecognized':
    case 'speechUnavailable':
      return interact(definition, state, event, selectDraw);
    case 'advanceDialogue':
      return advanceDialogue(definition, state, selectDraw);
    case 'abortDialogue':
      return canAbortAudio(definition, state) ? { ...state, dialogue: null, feedback: null } : state;
    case 'idleTimeout': {
      const current = idleHelp(definition, state);
      const line = current?.step.rule.helpLine;
      if (line === undefined || current === undefined) return state;
      const helped = giveFeedback(state, current, 'help', line);
      return inStepRoom(state, current.step) ? helped
        : updateProgress(helped, current.questIndex, (progress) => ({ ...progress, guided: true }));
    }
    case 'speechCue':
      return speechFeedback(definition, state, event);
    case 'fulfillNeed':
      if (!definition.dailyNeedIds.includes(event.needId)) return state;
      return { ...state, daily: { ...state.daily, fulfilledNeedIds: setMembership(state.daily.fulfilledNeedIds, event.needId, true) } };
    case 'advanceTime':
      return advanceTime(definition, state, event.milliseconds, selectDraw);
    case 'drawRandom': {
      const generator = xoroshiro128plusFromState(state.random.state);
      const lastValue = uniformFloat64(generator);
      return { ...state, random: { state: generator.getState(), lastValue } };
    }
    default:
      return state;
  }
}

export function reduceQuest(definition: CompiledDefinition, state: QuestState, event: QuestEvent, selectDraw?: DrawSelector): QuestState {
  const next = applyEvent(definition, state, event, selectDraw);
  return next === state ? state : engage(definition, next);
}

export function playback(definition: CompiledDefinition, state: QuestState): QuestPlayback | null {
  const pending = state.dialogue ?? state.feedback;
  if (pending === null) return null;
  const { questId, step } = currentStep(definition, state, pending.questIndex);
  const feedback = state.dialogue === null ? state.feedback : null;
  const lines = feedback?.lines ?? responseLines(step, chosenOption(step, pending.optionId), pending.speech);
  const line = lines[pending.lineIndex];
  if (line === undefined) throw new Error('Quest playback has no current line');
  return {
    kind: feedback?.kind ?? 'response', questId, stepId: step.rule.stepId, line, lineIndex: pending.lineIndex,
    canAdvance: pending.roomId === state.roomId,
  };
}

export function objectives(definition: CompiledDefinition, state: QuestState): readonly QuestObjective[] {
  if (state.dialogue !== null) {
    const playing = playback(definition, state);
    if (playing === null) throw new Error('Pending dialogue has no playback');
    return [{ ...playing, kind: 'dialogue', roomId: state.dialogue.roomId }];
  }
  return readySteps(definition, state).map(({ questId, questIndex, step }) => ({
    kind: 'step', questId, stepId: step.rule.stepId, hudPrompt: step.rule.hudPrompt,
    targetRoomId: step.rule.targetRoomId, targetEntityId: step.rule.targetEntityId,
    trigger: step.rule.trigger, anchors: step.anchors.length === 0
      ? step.entryPortals.map(({ anchor }) => anchor) : step.anchors,
    ...(step.localDoor ? { localDoor: true as const } : {}),
    ...(step.entryPortals.length === 0 ? {} : { entryDoorId: step.rule.targetEntityId }),
    ...(step.rule.inkKnot === undefined ? {} : { inkKnot: step.rule.inkKnot }),
    ...(state.quests[questIndex]?.guided === true ? { doorway: 'guided' as const }
      : step.rule.doorway === undefined ? {} : { doorway: step.rule.doorway }),
  }));
}

function interactionEvents(trigger: ExtendedQuestTrigger): readonly Interaction[] {
  const tap = (entityId: string): Interaction => ({ type: 'tap', entityId });
  switch (trigger.kind) {
    case 'tap':
    case 'sleep': return [tap(trigger.entityId)];
    case 'tapAny': return trigger.entityIds.map(tap);
    case 'talkTo': return [{ type: 'talkTo', npcId: trigger.npcId }];
    case 'giveProp': return [{ type: 'giveProp', npcId: trigger.npcId, propId: trigger.propId }];
    case 'useHeld': return [{ type: 'useHeld', propId: trigger.propId }];
    case 'useDoor': return [{ type: 'useDoor', doorId: trigger.doorId }];
    case 'choice': {
      const slot = trigger.speech?.turnSlotId;
      return trigger.options.flatMap(({ optionId, entityIds }): Interaction[] => [
        ...trigger.buttons ? [{ type: 'choice', optionId } as const] : [],
        ...entityIds.map(tap),
        ...slot === undefined ? [] : [{ type: 'speechRecognized', turnSlotId: slot, optionId } as const],
      ]);
    }
    case 'speech': return [
      { type: 'speechRecognized', turnSlotId: trigger.turnSlotId },
      { type: 'speechUnavailable', turnSlotId: trigger.turnSlotId },
    ];
    default: return [];
  }
}

export function enabledQuestActions(definition: CompiledDefinition, state: QuestState): readonly QuestAction[] {
  const candidates = new Map<string, Interaction>();
  const add = (event: Interaction): void => { candidates.set(JSON.stringify(event), event); };
  for (const doorId of definition.rooms.get(state.roomId)?.portals.keys() ?? []) add({ type: 'useDoor', doorId });
  for (const { step } of readySteps(definition, state)) {
    interactionEvents(step.rule.trigger).forEach(add);
    for (const { rule } of step.hints) interactionEvents(rule.trigger).forEach(add);
  }
  const actions: QuestAction[] = [];
  for (const event of candidates.values()) {
    const match = interactionMatch(definition, state, event);
    const hint = match === undefined ? hintFor(definition, state, event) : undefined;
    if (hint !== undefined) {
      if (state.feedback === null) actions.push({ event, anchors: hint.anchors });
    } else if (event.type === 'useDoor') {
      const portal = definition.rooms.get(state.roomId)?.portals.get(event.doorId);
      if (match?.current.step.localDoor === true) {
        actions.push({ event, anchors: match.anchors });
        continue;
      }
      if (portal === undefined || !usablePortal(state, portal) || blocksTravel(definition, state)) continue;
      const { triggered } = planCrossing(definition, state, portal, match?.current);
      const anchors = triggered?.step.rule.trigger.kind === 'enterRoom' && triggered.step.entryPortals.length === 0
        ? [portal.anchor, ...triggered.step.anchors] : [portal.anchor];
      actions.push({ event, anchors });
    } else if (match !== undefined) {
      actions.push({ event, anchors: match.anchors });
    }
  }
  const controls: QuestEvent[] = [];
  if (state.dialogue !== null || state.feedback !== null) {
    if ((state.dialogue ?? state.feedback)?.roomId === state.roomId) controls.push({ type: 'advanceDialogue' });
    if (canAbortAudio(definition, state)) controls.push({ type: 'abortDialogue' });
  } else {
    if (state.wait !== null) controls.push({ type: 'advanceTime', milliseconds: state.wait.remainingMs });
    if (state.sleep?.roomId === state.roomId) {
      const ms = dayAt(state.daily.nowMs) > state.sleep.fromDay ? 1 : DAY_MS - ((state.daily.nowMs % DAY_MS + DAY_MS) % DAY_MS);
      controls.push({ type: 'advanceTime', milliseconds: ms });
    }
    if (idleHelp(definition, state) !== undefined) controls.push({ type: 'idleTimeout' });
  }
  return [...actions, ...controls.map((event) => ({ event, anchors: [] }))];
}

function reachableRooms(definition: CompiledDefinition, state: QuestState): ReadonlySet<string> {
  const reached = new Set([state.roomId]);
  for (const roomId of reached) {
    for (const portal of definition.rooms.get(roomId)?.portals.values() ?? []) {
      if (usablePortal(state, portal) && verifiedAnchor(portal.anchor)) reached.add(portal.toRoomId);
    }
  }
  return reached;
}

function targetIssue(
  definition: CompiledDefinition, state: QuestState, step: CompiledStep, reached: ReadonlySet<string>,
): string | null {
  const blocked = blockedBy(definition, state, step);
  if (blocked !== null) return blocked;
  const { trigger, targetRoomId } = step.rule;
  if (trigger.kind === 'wait' || trigger.kind === 'speech' || trigger.kind === 'useHeld' ||
      trigger.kind === 'choice' && trigger.buttons) {
    return reached.has(targetRoomId) ? null : 'no unlocked path to the target room';
  }
  if (step.entryPortals.length !== 0) {
    return step.entryPortals.some((portal) => reached.has(portal.anchor.roomId) &&
      usablePortal(state, portal) && verifiedAnchor(portal.anchor)) ? null : 'no reachable, unlocked entry into the target room';
  }
  if (step.anchors.length === 0) return 'target has no spatial anchor';
  const usable = step.anchors.filter(usableAnchor);
  if (usable.length === 0) return 'target is unspawned, invisible, non-interactable, or outside the walkable navmesh';
  const verified = usable.filter(verifiedAnchor);
  if (verified.length === 0) return 'no baked walkability evidence for the target anchor';
  if (trigger.kind === 'useDoor') {
    if (!step.localDoor && state.lockedDoorIds.includes(trigger.doorId)) return 'target door is locked';
    return verified.some((anchor) => reached.has(anchor.roomId)) ? null : 'no unlocked path to the door source';
  }
  if (trigger.kind === 'enterRoom') {
    for (const roomId of reached) {
      for (const portal of definition.rooms.get(roomId)?.portals.values() ?? []) {
        if (portal.toRoomId === trigger.roomId && usablePortal(state, portal) && verifiedAnchor(portal.anchor)) return null;
      }
    }
    return 'no reachable, unlocked entry into the target room';
  }
  return verified.some((anchor) => reached.has(anchor.roomId)) ? null : 'no unlocked path to the target room';
}

export function affordanceIssues(definition: CompiledDefinition, state: QuestState): readonly string[] {
  if (state.dialogue !== null || state.feedback !== null) return [];
  const reached = reachableRooms(definition, state);
  if (state.sleep !== null) return reached.has(state.sleep.roomId) ? [] : ['No unlocked path back to the bed'];
  const issues: string[] = [];
  for (const { questId, step } of activeSteps(definition, state)) {
    const issue = targetIssue(definition, state, step, reached);
    if (issue === null) return [];
    issues.push(`${questId}/${step.rule.stepId}: ${issue}`);
  }
  return issues.length === 0 ? ['No active quest objective'] : issues;
}
