import type { QuestAction, QuestAnchor, QuestEvent, QuestObjective } from '@coqui/world';
import { DirectedGraph } from 'graphology';
import { bidirectional } from 'graphology-shortest-path';
import type { QuestHarness, QuestQaCheckpoint, QuestQaPortal, QuestSession } from './quest-session.ts';

type Step = Extract<QuestObjective, { kind: 'step' }>;
type DoorEvent = Extract<QuestEvent, { type: 'useDoor' }>;
type Interaction = Extract<QuestEvent, { type: 'tap' | 'talkTo' | 'giveProp' }>;

export function questInteraction(objective: Step): Interaction | null {
  const trigger = objective.trigger;
  switch (trigger.kind) {
    case 'tap': return { type: 'tap', entityId: trigger.entityId };
    case 'talkTo': return { type: 'talkTo', npcId: trigger.npcId };
    case 'giveProp': return { type: 'giveProp', propId: trigger.propId, npcId: trigger.npcId };
    default: return null;
  }
}

export function sameQuestEvent(a: QuestEvent, b: QuestEvent): boolean {
  if (a.type !== b.type) return false;
  switch (a.type) {
    case 'tap': return b.type === 'tap' && a.entityId === b.entityId;
    case 'talkTo': return b.type === 'talkTo' && a.npcId === b.npcId;
    case 'giveProp': return b.type === 'giveProp' && a.npcId === b.npcId && a.propId === b.propId;
    case 'useDoor': return b.type === 'useDoor' && a.doorId === b.doorId;
    case 'useHeld': return b.type === 'useHeld' && a.propId === b.propId;
    case 'choice': return b.type === 'choice' && a.optionId === b.optionId;
    case 'speechRecognized': return b.type === 'speechRecognized' &&
      a.turnSlotId === b.turnSlotId && a.optionId === b.optionId;
    case 'speechUnavailable': return b.type === 'speechUnavailable' && a.turnSlotId === b.turnSlotId;
    case 'speechCue': return b.type === 'speechCue' && a.turnSlotId === b.turnSlotId &&
      (typeof a.cue === 'object' && typeof b.cue === 'object' ? a.cue.redirect === b.cue.redirect : a.cue === b.cue);
    case 'advanceTime': return b.type === 'advanceTime' && a.milliseconds === b.milliseconds;
    case 'fulfillNeed': return b.type === 'fulfillNeed' && a.needId === b.needId;
    case 'advanceDialogue':
    case 'abortDialogue':
    case 'idleTimeout':
    case 'drawRandom': return true;
  }
}

function isDoorAction(action: QuestAction): action is QuestAction & { readonly event: DoorEvent } {
  return action.event.type === 'useDoor';
}

const portalKey = ({ fromRoomId, doorId }: QuestQaPortal): string => JSON.stringify([fromRoomId, doorId]);

function matchesEntry(step: Step, portal: QuestQaPortal): boolean {
  const { trigger } = step;
  if (trigger.kind === 'enterRoom') return trigger.roomId === portal.toRoomId;
  return trigger.kind === 'useDoor' && trigger.doorId === portal.doorId &&
    step.anchors.some(({ roomId }) => roomId === portal.fromRoomId);
}

function triggersOnCrossing(step: Step, portal: QuestQaPortal, action: QuestAction): boolean {
  if (!matchesEntry(step, portal)) return false;
  return step.trigger.kind !== 'enterRoom' || action.anchors.slice(1).some(({ roomId, entityId }) =>
    roomId === step.targetRoomId && entityId === step.targetEntityId);
}

/** Portal nodes preserve parallel doors and let an entry goal require a crossing, even on re-entry. */
function nextPortal(
  portals: readonly QuestQaPortal[],
  from: string,
  blocked: ReadonlySet<string>,
  goal: { readonly room: string } | { readonly crossing: (portal: QuestQaPortal) => boolean },
): QuestQaPortal | undefined {
  const graph = new DirectedGraph();
  const roomKey = (roomId: string): string => `room:${roomId}`;
  const source = roomKey(from);
  const target = 'room' in goal ? roomKey(goal.room) : 'crossing';
  graph.mergeNode(source);
  graph.mergeNode(target);
  const byNode = new Map<string, QuestQaPortal>();
  for (const portal of portals) {
    if (blocked.has(portalKey(portal))) continue;
    const key = `portal:${portalKey(portal)}`;
    const fromKey = roomKey(portal.fromRoomId);
    const toKey = roomKey(portal.toRoomId);
    byNode.set(key, portal);
    graph.mergeNode(fromKey);
    graph.mergeNode(toKey);
    graph.addNode(key);
    graph.addDirectedEdge(fromKey, key);
    graph.addDirectedEdge(key, toKey);
    if ('crossing' in goal && goal.crossing(portal)) graph.addDirectedEdge(key, target);
  }
  const next = bidirectional(graph, source, target)?.[1];
  return next === undefined ? undefined : byNode.get(next);
}

type Plan =
  | { readonly kind: 'cross'; readonly portal: QuestQaPortal }
  | { readonly kind: 'interact'; readonly target: QuestAnchor; readonly event: Interaction; readonly step: Step };

function planStep(
  step: Step,
  roomId: string,
  actions: readonly QuestAction[],
  portals: readonly QuestQaPortal[],
  blocked: ReadonlySet<string>,
): Plan | string {
  if (!step.anchors.some(({ spawned, visible, interactable, walkable }) =>
    spawned && visible && interactable && walkable === true)) {
    return `target ${step.targetEntityId} is unavailable`;
  }
  const interaction = questInteraction(step);
  if (interaction === null) {
    const portal = nextPortal(portals, roomId, blocked, { crossing: (portal) => matchesEntry(step, portal) });
    return portal === undefined ? `no available door route to ${step.targetEntityId}` : { kind: 'cross', portal };
  }
  if (roomId !== step.targetRoomId) {
    const portal = nextPortal(portals, roomId, blocked, { room: step.targetRoomId });
    return portal === undefined ? `no available door route to ${step.targetRoomId}` : { kind: 'cross', portal };
  }
  const action = actions.find(({ event }) => sameQuestEvent(event, interaction));
  const target = action?.anchors.find((anchor) => anchor.roomId === roomId);
  return target === undefined
    ? `target ${step.targetEntityId} is unavailable`
    : { kind: 'interact', target, event: interaction, step };
}

export interface QuestBotOptions {
  readonly session?: QuestSession;
  readonly maxActions?: number;
}

/** Drive the same visible objectives and enabled interactions available to a player. */
export function playQuest(harness: QuestHarness, { session = harness.createSession(), maxActions = 2_000 }: QuestBotOptions = {}) {
  if (!Number.isSafeInteger(maxActions) || maxActions < 1) throw new RangeError('maxActions needs a positive safe integer');
  const checkpoints = new Map<string, QuestQaCheckpoint>();
  const events: QuestEvent[] = [];
  const blockedPortals = new Set<string>();
  let phase = '';

  const remember = (step: Step): void => {
    const key = JSON.stringify([step.questId, step.stepId]);
    if (!checkpoints.has(key)) checkpoints.set(key, session.checkpoint(step));
  };
  const send = (event: QuestEvent): void => {
    session.send(event);
    events.push(event);
  };

  while (events.length < maxActions) {
    const view = session.view();
    if (view.outcome === 'completed') break;
    if (view.outcome === 'abandoned') session.fail('chapter was abandoned');
    const objective = view.objectives[0] ?? session.fail('no available player objective');
    const actions = session.enabledActions();
    const enabledDoors = new Map(actions.filter(isDoorAction).map((action) => [action.event.doorId, action]));
    const currentPhase = JSON.stringify([view.quests, objective.kind === 'dialogue' ? objective.lineIndex : null]);
    if (phase !== currentPhase) {
      blockedPortals.clear();
      phase = currentPhase;
    }
    // Remote doors are hypotheses until their room is visited. A quest or dialogue change
    // can change the available doors, so only keep observations for this phase.
    for (const portal of harness.portals) {
      if (portal.fromRoomId === view.roomId && !enabledDoors.has(portal.doorId)) blockedPortals.add(portalKey(portal));
    }

    const cross = (portal: QuestQaPortal | undefined, target: string): void => {
      const door = portal ?? session.fail(`no available door route to ${target}`);
      const action = enabledDoors.get(door.doorId) ?? session.fail(`door ${door.doorId} is unavailable`);
      session.walkTo(door.position, door.doorId);
      const step = view.objectives.find((value): value is Step =>
        value.kind === 'step' && triggersOnCrossing(value, door, action));
      if (step !== undefined) remember(step);
      send(action.event);
    };

    if (objective.kind === 'dialogue') {
      if (!objective.canAdvance) {
        cross(nextPortal(harness.portals, view.roomId, blockedPortals, { room: objective.roomId }), objective.roomId);
        continue;
      }
      const action = actions.find(({ event }) => event.type === 'advanceDialogue');
      send(action?.event ?? session.fail('dialogue advance is unavailable'));
      continue;
    }

    // Independent quests may expose two objectives at once. A reachable one can
    // change the affordances that currently block the other.
    let firstIssue: string | undefined;
    let plan: Plan | undefined;
    for (const step of view.objectives) {
      if (step.kind !== 'step') continue;
      const candidate = planStep(step, view.roomId, actions, harness.portals, blockedPortals);
      if (typeof candidate !== 'string') {
        plan = candidate;
        break;
      }
      firstIssue ??= candidate;
    }
    const chosen = plan ?? session.fail(firstIssue ?? 'no available player objective');
    if (chosen.kind === 'cross') {
      cross(chosen.portal, chosen.portal.doorId);
      continue;
    }
    session.walkTo(chosen.target.position, chosen.target.entityId);
    remember(chosen.step);
    send(chosen.event);
  }

  if (session.view().outcome !== 'completed') session.fail(`quest action budget exhausted after ${String(maxActions)} actions`);
  return { checkpoints: [...checkpoints.values()], events, session };
}
