import {
  createExtendedDeclarativeQuestSchema,
  createSpatialRoomSchema,
  createWorldIdSchemas,
  describeIssues,
  WorldIdFormatSchema,
  WorldManifestSchema,
  type ExtendedDeclarativeQuest,
  type ExtendedQuestStep,
  type ExtendedQuestTrigger,
  type QuestLine,
  type QuestStateValue,
  type QuestWrongHint,
  type SpatialRoom,
} from '@coqui/contracts';
import { DirectedGraph, MultiDirectedGraph } from 'graphology';
import { hasCycle } from 'graphology-dag';
import { bidirectional } from 'graphology-shortest-path';
import type { ZodType } from 'zod';

export type QuestSpawn = Readonly<SpatialRoom['spawnPoints'][number]>;

export interface QuestAnchorLocation {
  readonly roomId: string;
  readonly entityId: string;
  readonly kind: 'npc' | 'prop' | 'door';
  readonly position: Readonly<SpatialRoom['doors'][number]['position']>;
}

export interface QuestAnchor extends QuestAnchorLocation {
  readonly spawned: boolean;
  readonly visible: boolean;
  readonly interactable: boolean;
  readonly walkable: boolean | undefined;
}

export type QuestWalkability = (
  anchor: QuestAnchorLocation,
  navmesh: Readonly<SpatialRoom['navmesh']>,
) => boolean | undefined;

export interface QuestEntityOverride {
  readonly roomId: string;
  readonly entityId: string;
  readonly spawned?: boolean;
  readonly visible?: boolean;
  readonly interactable?: boolean;
}

export interface QuestKnotContext {
  readonly knot: string;
  readonly questId: string;
  readonly stepId: string;
  readonly gender: 'boy' | 'girl';
}

export type FamilyHouseQuestCues = Readonly<Record<QuestKnotContext['gender'],
  Readonly<Record<string, readonly QuestLine[]>>>>;

export function isFamilyHouseQuest(id: string): boolean {
  return /^quest_house_(?:0[0-9]|1[0-5])$/.test(id);
}

export interface CompileQuestInput {
  readonly manifest: unknown;
  readonly rooms: readonly unknown[];
  /** One quest or an array of quests, in trigger priority order. */
  readonly quests: unknown;
  readonly startRoomId?: string;
  readonly completedQuestIds?: readonly string[];
  readonly heldPropIds?: readonly string[];
  readonly lockedDoorIds?: readonly string[];
  readonly flags?: Readonly<Record<string, boolean>>;
  readonly dailyNeedIds?: readonly string[];
  readonly startTimeMs?: number;
  readonly seed?: number;
  readonly fields?: Readonly<Record<string, QuestStateValue>>;
  readonly draws?: Readonly<Record<string, string>>;
  readonly provenNeeds?: readonly string[];
  readonly gender?: QuestKnotContext['gender'];
  readonly houseCues?: FamilyHouseQuestCues;
  readonly resolveKnot?: (context: QuestKnotContext) => readonly QuestLine[];
  readonly entityOverrides?: readonly QuestEntityOverride[];
  readonly isWalkable?: QuestWalkability;
}

export class QuestCompileError extends Error {
  constructor(readonly issues: readonly string[]) {
    super(issues.join('\n'));
    this.name = 'QuestCompileError';
  }
}

export interface QuestPortal {
  readonly anchor: QuestAnchor;
  readonly toRoomId: string;
  readonly arrival: QuestSpawn;
  readonly synthesized: boolean;
}

export interface QuestRoom {
  readonly spawns: ReadonlyMap<string, QuestSpawn>;
  readonly defaultSpawn: QuestSpawn;
  readonly anchors: ReadonlyMap<string, QuestAnchor>;
  readonly portals: ReadonlyMap<string, QuestPortal>;
}

export interface CompiledStep {
  readonly rule: ExtendedQuestStep;
  readonly hints: readonly { readonly rule: QuestWrongHint; readonly anchors: readonly QuestAnchor[] }[];
  readonly prompt: () => readonly QuestLine[];
  readonly cue: (name: string) => readonly QuestLine[];
  readonly localDoor: boolean;
  readonly entryPortals: readonly QuestPortal[];
  readonly anchors: readonly QuestAnchor[];
  readonly portals: readonly QuestPortal[];
}

export interface CompiledDefinition {
  readonly rooms: ReadonlyMap<string, QuestRoom>;
  readonly quests: readonly {
    readonly questId: string;
    readonly prerequisites: readonly string[];
    readonly steps: readonly CompiledStep[];
  }[];
  readonly questIndices: ReadonlyMap<string, number>;
  readonly externalCompletions: ReadonlySet<string>;
  readonly initialRoomId: string;
  readonly initialHeldPropIds: readonly string[];
  readonly initialLockedDoorIds: readonly string[];
  readonly initialTrueFlags: readonly string[];
  readonly dailyNeedIds: readonly string[];
  readonly startTimeMs: number;
  readonly seed: number;
  readonly initialFields: Readonly<Record<string, QuestStateValue>>;
  readonly initialDraws: Readonly<Record<string, string>>;
  readonly initialProvenNeeds: readonly string[];
}

function invalid(message: string): never {
  throw new QuestCompileError([message]);
}

function parse<T>(schema: ZodType<T>, input: unknown, path: string): T {
  const result = schema.safeParse(input);
  if (!result.success) {
    throw new QuestCompileError(describeIssues(result.error).map((issue) => `${path}.${issue}`));
  }
  return result.data;
}

function unique(ids: readonly string[], label: string): readonly string[] {
  const seen = new Set<string>();
  for (const id of ids) {
    if (seen.has(id)) invalid(`Duplicate ${label} "${id}"`);
    seen.add(id);
  }
  return ids;
}

function validateQuests(
  quests: readonly ExtendedDeclarativeQuest[],
  questIndices: ReadonlyMap<string, number>,
  rooms: ReadonlyMap<string, QuestRoom>,
  doorIds: ReadonlySet<string>,
  external: ReadonlySet<string>,
): void {
  const graph = new DirectedGraph();
  // graphology-dag uses node keys as object properties when marking visited nodes.
  for (const [index, quest] of quests.entries()) {
    graph.addNode(String(index));
    if (external.has(quest.questId)) invalid(`External completion duplicates supplied quest "${quest.questId}"`);
  }
  for (const [questIndex, quest] of quests.entries()) {
    if (!rooms.has(quest.startRoomId)) invalid(`Quest "${quest.questId}" has no room "${quest.startRoomId}"`);
    for (const [index, id] of quest.prerequisites.entries()) {
      const prerequisiteIndex = questIndices.get(id);
      if (prerequisiteIndex !== undefined) {
        graph.addDirectedEdgeWithKey(`${String(questIndex)}/${String(index)}`, String(questIndex), String(prerequisiteIndex));
      } else if (!external.has(id)) {
        invalid(`Quest "${quest.questId}" has unknown prerequisite "${id}"`);
      }
    }
    for (const step of quest.steps) {
      const label = `Quest "${quest.questId}" step "${step.stepId}"`;
      if (!rooms.has(step.targetRoomId)) invalid(`${label} has no room "${step.targetRoomId}"`);
      for (const condition of [...step.preconditions, ...step.skipIf]) {
        if (condition.kind === 'questCompleted' && !questIndices.has(condition.questId) && !external.has(condition.questId)) {
          invalid(`${label} checks unknown quest "${condition.questId}"`);
        }
        if (condition.kind === 'doorUnlocked' && !doorIds.has(condition.doorId)) {
          invalid(`${label} checks unplaced door "${condition.doorId}"`);
        }
      }
      const optionEffects = step.trigger.kind === 'choice' ? step.trigger.options.flatMap(({ effects }) => effects) : [];
      for (const effect of [...step.effects, ...optionEffects]) {
        if ((effect.kind === 'lockDoor' || effect.kind === 'unlockDoor') && !doorIds.has(effect.doorId)) {
          invalid(`${label} changes unplaced door "${effect.doorId}"`);
        }
      }
    }
  }
  if (!hasCycle(graph)) return;
  for (const [questIndex, quest] of quests.entries()) {
    for (const id of quest.prerequisites) {
      const prerequisiteIndex = questIndices.get(id);
      if (prerequisiteIndex === undefined) continue;
      const path = bidirectional(graph, String(prerequisiteIndex), String(questIndex));
      if (path !== null) {
        const labels = path.map((key) => quests[Number(key)]?.questId ?? key);
        invalid(`Quest prerequisite cycle: ${[quest.questId, ...labels].join(' -> ')}`);
      }
    }
  }
  invalid('Quest prerequisite cycle');
}

function compileRooms(
  definitions: readonly SpatialRoom[],
  input: CompileQuestInput,
): ReadonlyMap<string, QuestRoom> {
  const rooms = new Map(definitions.map((room) => {
    const defaultSpawn = room.spawnPoints[0];
    if (defaultSpawn === undefined) invalid(`Room "${room.roomId}" has no initial spawn`);
    return [room.roomId, {
      spawns: new Map(room.spawnPoints.map((spawn) => [spawn.spawnId, spawn])),
      defaultSpawn,
      anchors: new Map<string, QuestAnchor>(),
      portals: new Map<string, QuestPortal>(),
    }] as const;
  }));
  const anchorKey = (roomId: string, entityId: string): string => JSON.stringify([roomId, entityId]);
  const overrides = new Map<string, QuestEntityOverride>();
  for (const override of input.entityOverrides ?? []) {
    const key = anchorKey(override.roomId, override.entityId);
    if (overrides.has(key)) invalid(`Duplicate entity override ${key}`);
    overrides.set(key, override);
  }
  const navmeshes = new Map(definitions.map((room) => [room.roomId, room.navmesh]));
  const addAnchor = (location: QuestAnchorLocation): QuestAnchor => {
    const { roomId, entityId } = location;
    const room = rooms.get(roomId);
    const navmesh = navmeshes.get(roomId);
    if (room === undefined || navmesh === undefined) invalid(`Missing room "${roomId}"`);
    const key = anchorKey(roomId, entityId);
    const override = overrides.get(key);
    overrides.delete(key);
    const anchor: QuestAnchor = {
      ...location,
      spawned: override?.spawned ?? true,
      visible: override?.visible ?? true,
      interactable: override?.interactable ?? true,
      walkable: input.isWalkable?.(location, navmesh),
    };
    room.anchors.set(entityId, anchor);
    return anchor;
  };
  const reverse: QuestPortal[] = [];
  for (const definition of definitions) {
    const { roomId } = definition;
    const room = rooms.get(roomId);
    if (room === undefined) invalid(`Missing room "${roomId}"`);
    for (const { npcId, position } of definition.npcAnchors) {
      addAnchor({ roomId, entityId: npcId, kind: 'npc', position });
    }
    for (const { propId, position } of definition.propAnchors) {
      addAnchor({ roomId, entityId: propId, kind: 'prop', position });
    }
    for (const door of definition.doors) {
      const { doorId, toRoomId, arrivalSpawnId, position } = door;
      const destination = rooms.get(toRoomId);
      if (destination === undefined) invalid(`Door "${roomId}/${doorId}" leads to missing room "${toRoomId}"`);
      const arrival = arrivalSpawnId === null ? destination.defaultSpawn : destination.spawns.get(arrivalSpawnId);
      if (arrival === undefined) {
        invalid(`Door "${roomId}/${doorId}" has missing arrival spawn "${toRoomId}/${String(arrivalSpawnId)}"`);
      }
      const anchor = addAnchor({ roomId, entityId: doorId, kind: 'door', position });
      const portal: QuestPortal = { anchor, toRoomId, arrival, synthesized: false };
      room.portals.set(doorId, portal);
      if (door.traversal === 'bidirectional') reverse.push(portal);
    }
  }
  for (const portal of reverse) {
    const { roomId, entityId } = portal.anchor;
    const source = rooms.get(roomId);
    const destination = rooms.get(portal.toRoomId);
    if (source === undefined || destination === undefined) invalid(`Unresolved portal "${roomId}/${entityId}"`);
    const existing = destination.portals.get(entityId);
    if (existing !== undefined) {
      if (existing.toRoomId !== roomId) invalid(`Ambiguous door "${portal.toRoomId}/${entityId}"`);
      continue;
    }
    const anchor = addAnchor({ roomId: portal.toRoomId, entityId, kind: 'door', position: portal.arrival.position });
    destination.portals.set(entityId, { anchor, toRoomId: roomId, arrival: source.defaultSpawn, synthesized: true });
  }
  if (overrides.size > 0) invalid(`Entity overrides have no anchors: ${[...overrides.keys()].join(', ')}`);
  return rooms;
}

function validateConnectivity(rooms: ReadonlyMap<string, QuestRoom>, start: string): void {
  const graph = new MultiDirectedGraph();
  const keys = new Map([...rooms.keys()].map((id, index) => [id, String(index)]));
  const roomKey = (id: string): string => keys.get(id) ?? invalid(`Missing room "${id}"`);
  for (const key of keys.values()) graph.addNode(key);
  for (const [id, room] of rooms) {
    for (const [doorId, portal] of room.portals) {
      graph.addDirectedEdgeWithKey(JSON.stringify([id, doorId]), roomKey(id), roomKey(portal.toRoomId));
    }
  }
  const reached = new Set([roomKey(start)]);
  for (const id of reached) {
    graph.forEachOutNeighbor(id, (neighbor) => { reached.add(neighbor); });
  }
  const missing = [...rooms.keys()].filter((id) => !reached.has(roomKey(id)));
  if (missing.length > 0) invalid(`Rooms unreachable from "${start}" in the directed portal graph: ${missing.join(', ')}`);
}

export function usableAnchor(anchor: QuestAnchor): boolean {
  return anchor.spawned && anchor.visible && anchor.interactable && anchor.walkable !== false;
}

export function verifiedAnchor(anchor: QuestAnchor): boolean {
  return usableAnchor(anchor) && anchor.walkable === true;
}

function triggerEntities(trigger: ExtendedQuestTrigger, targetEntityId: string): readonly string[] {
  switch (trigger.kind) {
    case 'tap':
    case 'sleep': return [trigger.entityId];
    case 'tapAny': return trigger.entityIds;
    case 'talkTo':
    case 'giveProp': return [trigger.npcId];
    case 'useDoor': return [trigger.doorId];
    case 'enterRoom': return [targetEntityId];
    case 'choice': return trigger.options.flatMap(({ entityIds }) => entityIds);
    default: return [];
  }
}

function compileStep(
  rule: ExtendedQuestStep,
  room: QuestRoom,
  allPortals: readonly QuestPortal[],
  questId: string,
  prompt: CompiledStep['prompt'],
  cue: CompiledStep['cue'],
): CompiledStep {
  const inRoom = (id: string): readonly QuestAnchor[] => {
    const anchor = room.anchors.get(id);
    return anchor === undefined ? [] : [anchor];
  };
  const hints = rule.wrongHints.map((hint) => ({
    rule: hint, anchors: triggerEntities(hint.trigger, rule.targetEntityId).flatMap(inRoom),
  }));
  const localDoor = isFamilyHouseQuest(questId) && rule.trigger.kind === 'useDoor' &&
    rule.targetRoomId === 'family_house_front' && rule.trigger.doorId === 'door_to_living' &&
    rule.stepId !== 'q15CheckAbre';
  const entryPortals = rule.trigger.kind === 'enterRoom' ? allPortals.filter((portal) =>
    portal.toRoomId === rule.targetRoomId && portal.anchor.entityId === rule.targetEntityId) : [];
  const shared = { rule, hints, prompt, cue, localDoor, entryPortals };
  if (rule.trigger.kind !== 'useDoor') {
    const anchors = triggerEntities(rule.trigger, rule.targetEntityId).flatMap(inRoom);
    return { ...shared, anchors, portals: [] };
  }
  // Prefer an authored door in the step's room, otherwise resolve the directed ingress.
  const local = room.portals.get(rule.trigger.doorId);
  if (localDoor) {
    const portals = local === undefined ? [] : [local];
    return { ...shared, portals, anchors: portals.map((portal) => portal.anchor) };
  }
  const portals = local !== undefined && !local.synthesized ? [local]
    : allPortals.filter((portal) => !portal.synthesized &&
      portal.anchor.entityId === rule.targetEntityId && portal.toRoomId === rule.targetRoomId);
  return { ...shared, portals, anchors: portals.map((portal) => portal.anchor) };
}

function initialFields(input: CompileQuestInput): CompiledDefinition['initialFields'] {
  return Object.fromEntries(Object.entries(input.fields ?? {}).map(([key, value]) => {
    parse(WorldIdFormatSchema, key, 'fields');
    if (typeof value === 'string') parse(WorldIdFormatSchema, value, 'fields');
    else if (typeof value !== 'boolean' && !Number.isFinite(value)) invalid(`Invalid state value for "${key}"`);
    return [key, value];
  }));
}

export function compileDefinition(input: CompileQuestInput): CompiledDefinition {
  const manifest = parse(WorldManifestSchema, input.manifest, 'manifest');
  const ids = createWorldIdSchemas(manifest);
  const roomSchema = createSpatialRoomSchema(ids);
  const questSchema = createExtendedDeclarativeQuestSchema(ids);
  const lineSchema = questSchema.shape.steps.element.shape.lines.element;
  if (!Array.isArray(input.rooms)) invalid('rooms needs an array');
  const spatial = input.rooms.map((value, index) => parse(roomSchema, value, `rooms[${String(index)}]`));
  const questInputs: readonly unknown[] = Array.isArray(input.quests) ? input.quests : [input.quests];
  const quests = questInputs.map((value, index) => parse(questSchema, value, `quests[${String(index)}]`));
  const firstQuest = quests[0];
  if (firstQuest === undefined) invalid('At least one quest is required');
  unique(spatial.map((room) => room.roomId), 'room');
  unique(quests.map((quest) => quest.questId), 'quest');
  const questIndices = new Map(quests.map((quest, index) => [quest.questId, index]));
  const externalCompletions = new Set(unique(
    (input.completedQuestIds ?? []).map((id) => parse(WorldIdFormatSchema, id, 'completedQuestIds')),
    'external completion',
  ));
  const rooms = compileRooms(spatial, input);
  const initialRoomId = input.startRoomId ?? firstQuest.startRoomId;
  if (!rooms.has(initialRoomId)) invalid(`Missing starting room "${initialRoomId}"`);
  const portals = [...rooms.values()].flatMap((room) => [...room.portals.values()]);
  const authoredPortals = portals.filter((portal) => !portal.synthesized);
  const doorIds = new Set(authoredPortals.map((portal) => portal.anchor.entityId));
  validateQuests(quests, questIndices, rooms, doorIds, externalCompletions);
  validateConnectivity(rooms, initialRoomId);
  const gender = input.gender ?? 'boy';
  const validateCues = (forGender: QuestKnotContext['gender']) =>
    new Map(Object.entries(input.houseCues?.[forGender] ?? {}).map(([key, lines]) => {
      const cue = parse(WorldIdFormatSchema, key, 'houseCues');
      if (!Array.isArray(lines)) invalid(`Family House cue "${cue}" must contain an array of lines`);
      return [cue, lines.map((line, index) => parse(
        lineSchema, line, `Family House cue "${cue}" (${forGender})[${String(index)}]`,
      ))] as const;
    }));
  const houseCues = { boy: validateCues('boy'), girl: validateCues('girl') }[gender];
  const compiledQuests = quests.map((quest) => ({
    questId: quest.questId,
    prerequisites: quest.prerequisites,
    steps: quest.steps.map((step) => {
      const room = rooms.get(step.targetRoomId);
      if (room === undefined) invalid(`Missing step room "${step.targetRoomId}"`);
      return compileStep(step, room, portals, quest.questId, () => {
        const knot = step.inkKnot;
        if (knot === undefined) return [];
        const recorded = houseCues.get(knot);
        if (recorded !== undefined) return recorded;
        if (input.resolveKnot === undefined) return [];
        const lines = input.resolveKnot({ knot, gender, questId: quest.questId, stepId: step.stepId });
        if (!Array.isArray(lines)) invalid(`Ink knot "${knot}" must resolve to an array of lines`);
        return lines.map((line, index) => parse(lineSchema, line, `Ink knot "${knot}"[${String(index)}]`));
      }, (name) => houseCues.get(name) ?? []);
    }),
  }));
  const initialHeldPropIds = unique(
    (input.heldPropIds ?? []).map((id) => parse(ids.PropIdSchema, id, 'heldPropIds')),
    'held prop',
  );
  const initialLockedDoorIds = unique(input.lockedDoorIds ?? [], 'locked door');
  for (const id of initialLockedDoorIds) {
    if (!doorIds.has(id)) invalid(`Initial lock references unplaced door "${id}"`);
  }
  const initialTrueFlags = Object.entries(input.flags ?? {}).flatMap(([id, value]) => {
    parse(WorldIdFormatSchema, id, 'flags');
    if (typeof value !== 'boolean') invalid(`Flag "${id}" needs a boolean value`);
    return value ? [id] : [];
  });
  const dailyNeedIds = unique(
    (input.dailyNeedIds ?? []).map((id) => parse(WorldIdFormatSchema, id, 'dailyNeedIds')),
    'daily need',
  );
  const startTimeMs = input.startTimeMs ?? 0;
  const seed = input.seed ?? 0;
  if (!Number.isSafeInteger(startTimeMs)) invalid('startTimeMs needs a safe integer');
  if (!Number.isInteger(seed) || seed < -0x8000_0000 || seed > 0x7fff_ffff) {
    invalid('seed needs a signed 32-bit integer');
  }
  const savedDraws = Object.fromEntries(Object.entries(input.draws ?? {}).map(([key, value]) => [
    parse(WorldIdFormatSchema, key, 'draws'), parse(WorldIdFormatSchema, value, 'draws'),
  ]));
  const fields = { ...savedDraws, ...initialFields(input) };
  const draws = Object.fromEntries(Object.keys(savedDraws).flatMap((key) => {
    const value = fields[key];
    return typeof value === 'string' ? [[key, value]] : [];
  }));
  return {
    rooms, quests: compiledQuests, questIndices,
    externalCompletions, initialRoomId,
    initialHeldPropIds: [...initialHeldPropIds].sort(),
    initialLockedDoorIds: [...initialLockedDoorIds].sort(),
    initialTrueFlags: initialTrueFlags.sort(),
    dailyNeedIds, startTimeMs, seed,
    initialFields: fields,
    initialDraws: draws,
    initialProvenNeeds: [...unique((input.provenNeeds ?? []).map((id) => parse(WorldIdFormatSchema, id, 'provenNeeds')), 'proven need')].sort(),
  };
}
