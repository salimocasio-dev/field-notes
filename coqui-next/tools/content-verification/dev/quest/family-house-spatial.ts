import { join } from 'node:path';
import type { ExtendedQuestStep, ExtendedQuestTrigger, SpatialRoom, TownStageTarget } from '@coqui/contracts';
import {
  buildActiveTownScenes, FAMILY_HOUSE_ROOM_IDS, getSceneInteractionAnchor, layoutPointToWorld,
  type TownSceneDescriptor, type Vec3,
} from '@coqui/town-scenes';
import { RoomNavController } from '@coqui/town-stage';
import type { QuestAnchorLocation } from '@coqui/world';
import type { HouseCandidate } from './family-house-content.ts';
import { fail, GateFailure, type Finding } from './report.ts';

type Target = Extract<TownStageTarget, { id: string }>;
export interface HouseBinding {
  readonly roomId: string;
  readonly entityId: string;
  readonly target: Target;
  readonly approach: Vec3;
  readonly position: Vec3;
}

export function triggerTargets(trigger: ExtendedQuestTrigger): readonly string[] {
  switch (trigger.kind) {
    case 'tap':
    case 'sleep': return [trigger.entityId];
    case 'tapAny': return trigger.entityIds;
    case 'talkTo':
    case 'giveProp': return [trigger.npcId];
    case 'useDoor': return [trigger.doorId];
    case 'choice': return trigger.options.flatMap(({ entityIds }) => entityIds);
    default: return [];
  }
}

export function houseStepTargets(step: ExtendedQuestStep): readonly string[] {
  const ids = [
    ...triggerTargets(step.trigger), ...step.wrongHints.flatMap(({ trigger }) => triggerTargets(trigger)),
  ];
  if (step.trigger.kind !== 'useHeld') {
    ids.push(step.targetEntityId);
  }
  return [...new Set(ids)];
}

export const bindingKey = (roomId: string, id: string) => `${roomId}/${id}`;

// The Town feature places these scripted actors on the porch beside the windows and door.
// Other scripted actor locations use the room's authored spot, as the Town feature does.
const frontStands = {
  mama_door_m1: { x: 0.8, y: 0.16, z: -1.2 },
  mama_window_mw: { x: -0.8, y: 0.16, z: -0.95 },
  mama_table_m2: { x: 0.85, y: 0.16, z: -0.8 },
  abuela_window_a1: { x: -1.45, y: 0.16, z: -1.22 },
  abuela_door_a2: { x: -1.45, y: 0.16, z: -0.95 },
};

export function houseNpcPosition(candidate: HouseCandidate, scene: TownSceneDescriptor, id: string,
  stepId: string, fields: Readonly<Record<string, unknown>>): Vec3 | null {
  const front = scene.id === 'family_house_front';
  if (front && id === 'papa') return frontStands.abuela_window_a1;
  if (front && id === 'abuela') return fields['abuelaAt'] === 'porch' ? frontStands.abuela_door_a2 : frontStands.abuela_window_a1;
  if (front && id === 'mama' && !stepId.startsWith('q0')) {
    if (/^(?:q1TapDoor|q2(?:Open|Close)Door|q7CloseWindowFinal|q8|q14Check(?:Casa|Cierra)|q15CheckAbre)/u.test(stepId)) {
      return frontStands.mama_door_m1;
    }
    if (/^(?:q1(?:TapWindow|MeetAbuela)|q2HowAreYou|q7(?:CheckVentana|CloseWindow|OpenWindow)|q14HelloAbuela)/u.test(stepId)) {
      return frontStands.mama_window_mw;
    }
    return frontStands.mama_table_m2;
  }
  const authored = scene.npcs.find(({ npcId }) => npcId === id);
  const key = id === 'mama' ? 'mama_spot' : id;
  const spot = candidate.town.rooms[scene.id]?.spots[key];
  return spot ? layoutPointToWorld(scene.floorSpace, spot, authored?.position.y ?? 0) : authored?.position ?? null;
}

export function houseNpcApproach(candidate: HouseCandidate, scene: TownSceneDescriptor, nav: RoomNavController,
  id: string, stepId: string, fields: Readonly<Record<string, unknown>>, file: string): HouseBinding {
  const position = houseNpcPosition(candidate, scene, id, stepId, fields);
  if (!position || !Object.hasOwn(candidate.town.npcs, id)) {
    return fail(file, 'quest.spatial.npc', `Missing scripted Town placement for ${scene.id}/${id}.`);
  }
  const authored = scene.npcs.find(({ npcId }) => npcId === id)?.walkTo;
  // A scripted actor's spot is where they stand. Keep an actor-sized gap when
  // moving to a position that does not have an authored approach beside it.
  const offsets = [[0, 0.65], [0.65, 0], [-0.65, 0], [0, -0.65]] as const;
  const approaches = [
    ...(authored && Math.hypot(authored.x - position.x, authored.z - position.z) <= 1 ? [authored] : []),
    ...offsets.map(([x, z]) => ({ ...position, x: position.x + x, z: position.z + z })),
  ];
  const approach = approaches.find((point) => nav.findPath(scene.spawn, point).reachable);
  if (!approach) return fail(file, 'quest.spatial.npc', `No path to an approach beside ${scene.id}/${id} at ${stepId}.`);
  return { roomId: scene.id, entityId: id, target: { kind: 'actor', id }, approach, position };
}

function propBinding(scene: TownSceneDescriptor, id: string, file: string): HouseBinding {
  const anchor = getSceneInteractionAnchor(scene, id);
  const prop = scene.props.find((entry) => entry.id === anchor?.linkedPlacementId ||
    entry.id === id || entry.touchAreaId === id);
  if (!prop || !(anchor?.approach ?? prop.walkTo)) {
    return fail(file, 'quest.spatial.prop', `Missing real Town placement or approach for ${scene.id}/${id}.`);
  }
  const scripted = ['living_empty_glass', 'porch_umbrella', 'bathroom_sink', 'patio_ball_small'].includes(id);
  if (!prop.interactive && !scripted) return fail(file, 'quest.spatial.prop', `Town placement ${prop.id} cannot be picked.`);
  return {
    roomId: scene.id, entityId: id,
    target: { kind: 'item', id: scripted ? id : prop.touchAreaId ?? prop.id },
    approach: anchor?.approach ?? prop.walkTo ?? prop.position,
    position: anchor?.contact ?? prop.position,
  };
}

function connect(candidate: HouseCandidate, scenes: ReadonlyMap<string, TownSceneDescriptor>) {
  const definitions = new Map<string, { doors: SpatialRoom['doors']; spawnPoints: SpatialRoom['spawnPoints'] }>();
  for (const scene of scenes.values()) {
    definitions.set(scene.id, { doors: [], spawnPoints: [{ spawnId: 'default', position: scene.spawn, facingYawRadians: 0 }] });
  }
  for (const scene of scenes.values()) {
    const room = candidate.town.rooms[scene.id];
    for (const doorway of scene.doorways) {
      if (doorway.targetKind !== 'room' || doorway.targetRoomId === null) continue;
      const destination = scenes.get(doorway.targetRoomId);
      const reverse = destination?.doorways.find((door) => door.targetRoomId === scene.id);
      const part = definitions.get(scene.id);
      const other = definitions.get(doorway.targetRoomId);
      if (!room?.doorways.some((door) => door.id === doorway.id && door.targetRoomId === doorway.targetRoomId) ||
          !reverse || !other || !part) {
        return fail(candidate.source, 'quest.spatial.door', `Town room and scene disagree on portal ${scene.id}/${doorway.id}.`);
      }
      const arrivalSpawnId = `from_${scene.id}`;
      other.spawnPoints.push({ spawnId: arrivalSpawnId, position: reverse.arrival, facingYawRadians: reverse.rotationY });
      part.doors.push({
        doorId: doorway.id, toRoomId: doorway.targetRoomId, arrivalSpawnId,
        traversal: 'oneWay', position: doorway.walkTo,
      });
    }
  }
  return definitions;
}

export function compileHouseSpatial(candidate: HouseCandidate, metrics: Record<string, unknown>) {
  const all = buildActiveTownScenes(Object.values(candidate.town.rooms));
  const scenes = new Map<string, TownSceneDescriptor>(FAMILY_HOUSE_ROOM_IDS.map((id) => {
    const scene = all[id];
    if (!scene || !candidate.house.world.rooms.includes(id)) return fail(candidate.source, 'quest.spatial.room', `Missing Family House Town scene ${id}.`);
    return [id, scene];
  }));
  const nav = new Map([...scenes].map(([id, scene]) =>
    [id, RoomNavController.fromDescriptor(scene.walkBounds, scene.obstacles)]));
  const doors = connect(candidate, scenes);
  const bindings = new Map<string, HouseBinding>();
  const stepBindings = new Map<string, readonly HouseBinding[]>();
  const npcApproaches = new Map<string, HouseBinding>();
  for (const scene of scenes.values()) {
    for (const door of scene.doorways) {
      const binding: HouseBinding = {
        roomId: scene.id, entityId: door.id, target: { kind: 'doorway', id: door.id },
        approach: door.walkTo, position: door.position,
      };
      bindings.set(bindingKey(scene.id, door.id), binding);
    }
  }
  const inventory = new Set<string>();
  for (const quest of candidate.prefix) {
    const file = join(candidate.source, `q${quest.questId.slice(-2)}.json`);
    for (const step of quest.steps) {
      const scene = scenes.get(step.targetRoomId);
      const navigator = nav.get(step.targetRoomId);
      if (!scene || !navigator) return fail(file, 'quest.spatial.room', `Missing scene for ${step.stepId}.`, ['steps', step.stepId]);
      if (step.trigger.kind === 'useHeld') inventory.add(step.trigger.propId);
      const targets = houseStepTargets(step).flatMap((id) => {
        const local = bindings.get(bindingKey(scene.id, id));
        if (candidate.house.world.doors.includes(id)) {
          const ingress = [...scenes.values()].flatMap((source) => source.doorways
            .filter((door) => door.id === id && door.targetRoomId === step.targetRoomId)
            .flatMap((door) => bindings.get(bindingKey(source.id, door.id)) ?? []));
          const resolved = step.trigger.kind === 'enterRoom' ? ingress : local ? [local] : ingress;
          if (!resolved.length) return fail(file, 'quest.spatial.door', `No source doorway for ${step.stepId}/${id}.`);
          return resolved;
        }
        if (candidate.house.world.npcs.includes(id)) {
          const placements = scene.id === 'family_house_front' && id === 'abuela' ? [{}, { abuelaAt: 'porch' }] : [{}];
          const variations = placements.map((fields) => houseNpcApproach(candidate, scene, navigator, id, step.stepId, fields, file));
          for (const variation of variations) {
            npcApproaches.set(JSON.stringify([scene.id, id, variation.approach]), variation);
          }
          const binding = variations[0];
          if (!binding) return fail(file, 'quest.spatial.npc', `Missing approach to ${id}.`);
          if (!local) bindings.set(bindingKey(scene.id, id), binding);
          return [binding];
        }
        if (local) return [local];
        const binding = propBinding(scene, id, file);
        bindings.set(bindingKey(scene.id, id), binding);
        return [binding];
      });
      stepBindings.set(step.stepId, targets);
    }
  }
  const rooms: SpatialRoom[] = [];
  const findings: Finding[] = [];
  let paths = 0;
  for (const scene of scenes.values()) {
    const part = doors.get(scene.id);
    const navigator = nav.get(scene.id);
    if (!part || !navigator) return fail(candidate.source, 'quest.spatial.room', `Missing navmesh for ${scene.id}.`);
    const { minX, maxX, minZ, maxZ } = scene.walkBounds;
    const local = [...bindings.values()].filter(({ roomId }) => roomId === scene.id);
    const checks = [...local.map(({ entityId, approach }) => ({ id: entityId, position: approach })),
      ...[...npcApproaches.values()].filter(({ roomId }) => roomId === scene.id)
        .map(({ entityId, approach }, index) => ({ id: `${entityId}/placement-${String(index)}`, position: approach })),
      ...part.spawnPoints.map(({ spawnId, position }) => ({ id: spawnId, position }))];
    for (const spawn of part.spawnPoints) {
      for (const { id, position } of checks) {
        paths += 1;
        if (!navigator.findPath(spawn.position, position).reachable) {
          findings.push({ file: candidate.source, path: [scene.id, spawn.spawnId, id], rule: 'quest.spatial.path',
            message: `No complete navcat path from ${scene.id}/${spawn.spawnId} to ${id}.`, replay: { from: spawn.position, to: position } });
        }
      }
    }
    rooms.push({
      roomId: scene.id, ...part,
      zones: [{ zoneId: 'floor', kind: 'walkableFloor', polygon: [
        { x: minX, z: minZ }, { x: minX, z: maxZ }, { x: maxX, z: maxZ }, { x: maxX, z: minZ },
      ] }],
      propAnchors: local.filter(({ target }) => target.kind === 'item')
        .map(({ entityId, approach }) => ({ propId: entityId, position: approach })),
      npcAnchors: local.filter(({ target }) => target.kind === 'actor')
        .map(({ entityId, approach }) => ({ npcId: entityId, position: approach })),
      navmesh: { format: 'navcat', path: `rooms/${scene.id}.navmesh.json` },
    });
  }
  Object.assign(metrics, {
    rooms: [...scenes.keys()], navmeshes: nav.size, anchors: bindings.size, scriptedNpcApproaches: npcApproaches.size, completePaths: paths - findings.length,
    unreachableAnchors: new Set(findings.map(({ path }) => `${String(path[0])}/${String(path[2])}`)).size,
    inventoryControls: [...inventory].sort(),
  });
  if (findings.length) throw new GateFailure(findings);
  return { rooms, scenes, bindings, stepBindings, nav,
    isWalkable(anchor: QuestAnchorLocation): boolean {
      const navigator = nav.get(anchor.roomId);
      const scene = scenes.get(anchor.roomId);
      return !!navigator && !!scene && navigator.findPath(scene.spawn, anchor.position).reachable;
    },
  };
}

export type HouseSpatial = ReturnType<typeof compileHouseSpatial>;
