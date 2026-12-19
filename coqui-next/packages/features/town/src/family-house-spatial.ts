import type { ExtendedQuestStep, ExtendedQuestTrigger, SpatialRoom, TownPack } from '@coqui/contracts';
import type { LoadedFamilyHouseQuests } from '@coqui/content';
import {
  buildActiveTownScenes,
  FAMILY_HOUSE_ROOM_IDS,
  getSceneInteractionAnchor,
  layoutPointToWorld,
  type TownSceneDescriptor,
  type Vec3,
} from '@coqui/town-scenes';

/**
 * The Family House rooms as the Quest Factory compiler wants them: doors, spawn points and the
 * places props and people are reached from. They are read from the Town pack's own scenes, the
 * same ones the stage draws. The compiled quest only needs where things are, so there is no
 * navmesh proof here (the content gate proves paths; the stage walks the learner there).
 */

function triggerTargets(trigger: ExtendedQuestTrigger): readonly string[] {
  switch (trigger.kind) {
    case 'tap':
    case 'sleep':
      return [trigger.entityId];
    case 'tapAny':
      return trigger.entityIds;
    case 'talkTo':
    case 'giveProp':
      return [trigger.npcId];
    case 'useDoor':
      return [trigger.doorId];
    case 'choice':
      return trigger.options.flatMap(({ entityIds }) => entityIds);
    default:
      return [];
  }
}

/** Every entity a step names: its trigger, its wrong-hint triggers and its target. */
export function houseStepTargets(step: ExtendedQuestStep): readonly string[] {
  const ids = [
    ...triggerTargets(step.trigger),
    ...step.wrongHints.flatMap(({ trigger }) => triggerTargets(trigger)),
  ];
  if (step.trigger.kind !== 'useHeld') ids.push(step.targetEntityId);
  return [...new Set(ids)];
}

// The Town feature stands these scripted people on the porch beside the windows and door.
const FRONT_PORCH_STANDS: Readonly<Record<string, Vec3>> = {
  mama: { x: 0.85, y: 0.16, z: -0.8 },
  abuela: { x: -1.45, y: 0.16, z: -1.22 },
  papa: { x: -1.45, y: 0.16, z: -1.22 },
};

/** Where a person stands in a room: the scene's own entry, the pack's spot, or the porch stand. */
function npcPosition(pack: TownPack, scene: TownSceneDescriptor, npcId: string): Vec3 {
  const authored = scene.npcs.find((entry) => entry.npcId === npcId);
  const key = npcId === 'mama' ? 'mama_spot' : npcId;
  const spot = pack.rooms[scene.id]?.spots[key];
  if (spot !== undefined) return layoutPointToWorld(scene.floorSpace, spot, authored?.position.y ?? 0);
  if (authored !== undefined) return authored.position;
  const stand = scene.id === 'family_house_front' ? FRONT_PORCH_STANDS[npcId] : undefined;
  return stand ?? { ...scene.spawn, x: scene.spawn.x + 0.9 };
}

function npcApproach(position: Vec3, scene: TownSceneDescriptor, npcId: string): Vec3 {
  const authored = scene.npcs.find((entry) => entry.npcId === npcId)?.walkTo;
  if (authored !== undefined && Math.hypot(authored.x - position.x, authored.z - position.z) <= 1) {
    return authored;
  }
  return { ...position, z: position.z + 0.65 };
}

function propApproach(scene: TownSceneDescriptor, id: string): Vec3 | null {
  const anchor = getSceneInteractionAnchor(scene, id);
  const prop = scene.props.find(
    (entry) => entry.id === anchor?.linkedPlacementId || entry.id === id || entry.touchAreaId === id,
  );
  return anchor?.approach ?? prop?.walkTo ?? prop?.position ?? null;
}

interface PartialRoom {
  readonly doors: SpatialRoom['doors'][number][];
  readonly spawnPoints: SpatialRoom['spawnPoints'][number][];
}

function connectDoors(
  pack: TownPack,
  scenes: ReadonlyMap<string, TownSceneDescriptor>,
): ReadonlyMap<string, PartialRoom> {
  const parts = new Map<string, PartialRoom>();
  for (const scene of scenes.values()) {
    parts.set(scene.id, {
      doors: [],
      spawnPoints: [{ spawnId: 'default', position: scene.spawn, facingYawRadians: 0 }],
    });
  }
  for (const scene of scenes.values()) {
    const room = pack.rooms[scene.id];
    for (const doorway of scene.doorways) {
      if (doorway.targetKind !== 'room' || doorway.targetRoomId === null) continue;
      const destination = scenes.get(doorway.targetRoomId);
      const reverse = destination?.doorways.find((door) => door.targetRoomId === scene.id);
      const part = parts.get(scene.id);
      const other = parts.get(doorway.targetRoomId);
      if (
        room?.doorways.some(
          (door) => door.id === doorway.id && door.targetRoomId === doorway.targetRoomId,
        ) !== true ||
        reverse === undefined ||
        other === undefined ||
        part === undefined
      ) {
        throw new TypeError(`Town room and scene disagree on portal ${scene.id}/${doorway.id}.`);
      }
      const arrivalSpawnId = `from_${scene.id}`;
      other.spawnPoints.push({
        spawnId: arrivalSpawnId,
        position: reverse.arrival,
        facingYawRadians: reverse.rotationY,
      });
      part.doors.push({
        doorId: doorway.id,
        toRoomId: doorway.targetRoomId,
        arrivalSpawnId,
        traversal: 'oneWay',
        position: doorway.walkTo,
      });
    }
  }
  return parts;
}

function buildHouseSpatialRooms(pack: TownPack, quests: LoadedFamilyHouseQuests): readonly SpatialRoom[] {
  const all = buildActiveTownScenes(Object.values(pack.rooms));
  const scenes = new Map<string, TownSceneDescriptor>();
  for (const id of FAMILY_HOUSE_ROOM_IDS) {
    const scene = all[id];
    if (scene === undefined || !quests.world.rooms.includes(id)) {
      throw new TypeError(`Missing Family House Town scene ${id}.`);
    }
    scenes.set(id, scene);
  }
  const parts = connectDoors(pack, scenes);
  const props = new Map<string, Map<string, Vec3>>();
  const npcs = new Map<string, Map<string, Vec3>>();
  for (const id of scenes.keys()) {
    props.set(id, new Map());
    npcs.set(id, new Map());
  }
  const worldDoors = new Set<string>(quests.world.doors);
  const worldNpcs = new Set<string>(quests.world.npcs);
  for (const quest of quests.quests) {
    for (const step of quest.steps) {
      const scene = scenes.get(step.targetRoomId);
      if (scene === undefined) throw new TypeError(`Missing scene for ${step.stepId}.`);
      for (const id of houseStepTargets(step)) {
        if (worldDoors.has(id)) continue;
        if (worldNpcs.has(id)) {
          const bucket = npcs.get(scene.id);
          if (bucket === undefined || bucket.has(id)) continue;
          bucket.set(id, npcApproach(npcPosition(pack, scene, id), scene, id));
          continue;
        }
        const bucket = props.get(scene.id);
        if (bucket === undefined || bucket.has(id)) continue;
        const approach = propApproach(scene, id);
        if (approach === null) {
          throw new TypeError(`Missing real Town placement or approach for ${scene.id}/${id}.`);
        }
        bucket.set(id, approach);
      }
    }
  }
  return [...scenes.values()].map((scene): SpatialRoom => {
    const part = parts.get(scene.id);
    if (part === undefined) throw new TypeError(`Missing room ${scene.id}.`);
    const { minX, maxX, minZ, maxZ } = scene.walkBounds;
    return {
      roomId: scene.id,
      doors: part.doors,
      spawnPoints: part.spawnPoints,
      zones: [
        {
          zoneId: 'floor',
          kind: 'walkableFloor',
          polygon: [
            { x: minX, z: minZ },
            { x: minX, z: maxZ },
            { x: maxX, z: maxZ },
            { x: maxX, z: minZ },
          ],
        },
      ],
      propAnchors: [...(props.get(scene.id) ?? [])].map(([propId, position]) => ({ propId, position })),
      npcAnchors: [...(npcs.get(scene.id) ?? [])].map(([npcId, position]) => ({ npcId, position })),
      navmesh: { format: 'navcat', path: `rooms/${scene.id}.navmesh.json` },
    };
  });
}

const cache = new WeakMap<TownPack, WeakMap<LoadedFamilyHouseQuests, readonly SpatialRoom[]>>();

/** The six Family House rooms for a Town pack and its quest pack, built once per pair. */
export function familyHouseSpatialRooms(
  pack: TownPack,
  quests: LoadedFamilyHouseQuests,
): readonly SpatialRoom[] {
  let byQuests = cache.get(pack);
  if (byQuests === undefined) {
    byQuests = new WeakMap();
    cache.set(pack, byQuests);
  }
  let rooms = byQuests.get(quests);
  if (rooms === undefined) {
    rooms = buildHouseSpatialRooms(pack, quests);
    byQuests.set(quests, rooms);
  }
  return rooms;
}
