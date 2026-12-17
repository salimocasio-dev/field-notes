import { TownPackLoader } from '@coqui/content';
import {
  makeCharacterAppearance, TOWN_STAGE_CONTRACT_VERSION,
  type TownRoomDoorway, type TownStageSnapshot, type TownStageTarget,
} from '@coqui/contracts';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import {
  ACTIVE_TOWN_SCENE_IDS, buildActiveTownScenes, validateSceneSpatialLayout,
  type TownSceneDescriptor, type Vec3, type WorldBox3,
} from '@coqui/town-scenes';
import { worldPointToLayout } from '@coqui/town-stage';
import { BISTRO_TABLE, MAMA_OBSTACLE, PLAYER } from './cases.ts';

export interface NpcMarker {
  readonly targetId: string;
  readonly itemId: string;
  readonly lemma: string;
  readonly occupant: string;
  readonly occupantRole: string;
  readonly expectedRole: string | null;
}

export type NamedTarget = Exclude<TownStageTarget, { kind: 'point' }>;
const markerRoles: Readonly<Record<string, string>> = {
  item_mom: 'mother', item_dad: 'father', item_friend: 'friend', item_sister: 'sister',
};

const appearance = makeCharacterAppearance({
  bodyId: 'body_child_walking', skinToneId: 'default', hairId: 'hair_short_messy',
  hairColorId: 'default', accentColorId: 'default',
});

export function requireValue<T>(value: T | null | undefined, description: string): T {
  if (value == null) throw new Error(`Missing ${description}`);
  return value;
}

export function center(box: WorldBox3): Vec3 {
  return {
    x: (box.minX + box.maxX) / 2,
    y: (box.minY + box.maxY) / 2,
    z: (box.minZ + box.maxZ) / 2,
  };
}

export function key(target: NamedTarget): string {
  return `${target.kind}:${target.id}`;
}

export async function loadFixture(read: (path: string) => Promise<string>) {
  const pack = prepareActiveTownPack(await new TownPackLoader(read).load('es'));
  const rooms = Object.values(pack.rooms);
  const scenes = buildActiveTownScenes(rooms);
  const expected = [...ACTIVE_TOWN_SCENE_IDS].sort();
  for (const ids of [rooms.map(({ id }) => id).sort(), Object.keys(scenes).sort()]) {
    if (JSON.stringify(ids) !== JSON.stringify(expected)) {
      throw new Error(`Room coverage mismatch. Expected ${expected.join(', ')}, got ${ids.join(', ')}`);
    }
  }

  const markers = new Map<string, readonly NpcMarker[]>();
  const doors = new Map<string, ReadonlyMap<string, TownRoomDoorway>>();
  for (const room of rooms) {
    const scene = requireValue(scenes[room.id], room.id);
    const canonical = new Map(room.doorways.map((door) => [door.id, door]));
    doors.set(room.id, canonical);
    if (!canonical.size || scene.doorways.length !== canonical.size) {
      throw new Error(`${room.id}: canonical doorway coverage mismatch`);
    }
    for (const door of scene.doorways) {
      const source = requireValue(canonical.get(door.id), `${room.id}/${door.id}`);
      if (door.targetKind !== source.targetKind || door.targetRoomId !== source.targetRoomId) {
        throw new Error(`${room.id}/${door.id}: descriptor diverges from canonical destination`);
      }
      if (source.targetKind !== 'townMap') {
        requireValue(scenes[source.targetRoomId ?? ''], `${door.id} destination`);
      }
    }
    for (const area of room.touchAreas) {
      if (!scene.props.some((prop) => prop.interactive && prop.touchAreaId === area.id) &&
          !scene.doorways.some((door) => door.touchAreaId === area.id)) {
        throw new Error(`${room.id}: missing interactive target ${area.id}`);
      }
    }
    for (const npc of scene.npcs) {
      requireValue(pack.npcs[npc.npcId], `${room.id} NPC ${npc.npcId}`);
    }
    markers.set(room.id, scene.props.flatMap((prop) => {
      const box = prop.bounds3d;
      if (!prop.interactive || prop.modelId !== null || prop.itemId === null ||
          box.maxX - box.minX > 1.2 || box.maxZ - box.minZ > 1.2) return [];
      const occupant = scene.npcs.find(({ position }) =>
        position.x >= box.minX - 0.2 && position.x <= box.maxX + 0.2 &&
        position.z >= box.minZ - 0.2 && position.z <= box.maxZ + 0.2);
      if (!occupant) return [];
      const item = requireValue(pack.items[prop.itemId], `${room.id}/${prop.itemId}`);
      const npc = requireValue(pack.npcs[occupant.npcId], `${room.id}/${occupant.npcId}`);
      return [{
        targetId: prop.touchAreaId ?? prop.id, itemId: item.id, lemma: item.lemma,
        occupant: npc.id, occupantRole: npc.role, expectedRole: markerRoles[item.id] ?? null,
      }];
    }));
  }
  return { scenes, doors, markers, ids: expected };
}

export function stageSnapshot(
  scene: TownSceneDescriptor, spawn = scene.spawn, absent: ReadonlySet<string> = new Set(),
  { heading = 0, highlight = null }: { heading?: number; highlight?: string | null } = {},
): TownStageSnapshot {
  const position = (point: Vec3) => worldPointToLayout(scene.floorSpace, point);
  return {
    version: TOWN_STAGE_CONTRACT_VERSION,
    sceneId: scene.id,
    buildingId: scene.buildingId,
    roomId: scene.id,
    timeBlock: 'morning',
    camera: { mode: 'overview' },
    reducedMotion: false,
    actors: [
      { id: PLAYER, kind: 'player', position: position(spawn), appearance, heading, animation: 'idle' },
      ...scene.npcs.filter(({ npcId }) => !absent.has(npcId)).map((npc) => ({
        id: npc.npcId, kind: 'npc' as const, position: position(npc.position),
        heading: npc.rotationY - Math.PI / 2, appearance: null, animation: 'idle' as const,
      })),
    ],
    items: scene.props.filter((prop) => prop.interactive).map((prop) => ({
      id: prop.touchAreaId ?? prop.id, position: null,
      state: (prop.touchAreaId ?? prop.id) === highlight ? 'highlighted' : 'normal',
    })),
    doorways: scene.doorways.map(({ id }) => ({ id, open: false, highlighted: false })),
  };
}

export function targetAnchors(scene: TownSceneDescriptor, spawn: Vec3, absent: ReadonlySet<string>) {
  const targets: { target: NamedTarget; box: WorldBox3 }[] = [];
  for (const prop of scene.props) {
    if (prop.interactive) {
      targets.push({ target: { kind: 'item', id: prop.touchAreaId ?? prop.id }, box: prop.bounds3d });
    }
  }
  for (const door of scene.doorways) {
    // Outdoors these are authored floor thresholds. Their interaction center is
    // the canonical box, even where the decorative doorway frame is taller.
    targets.push({ target: { kind: 'doorway', id: door.id }, box: door.hitBox });
  }
  for (const [id, point] of [
    [PLAYER, spawn] as const,
    ...scene.npcs.map((npc) => [npc.npcId, npc.position] as const),
  ]) {
    if (absent.has(id)) continue;
    const y = floorElevation(scene, point);
    targets.push({
      target: { kind: 'actor', id },
      box: { minX: point.x - 0.31, maxX: point.x + 0.31, minY: y, maxY: y + 1.56,
        minZ: point.z - 0.31, maxZ: point.z + 0.31 },
    });
  }
  if (new Set(targets.map(({ target }) => key(target))).size !== targets.length) {
    throw new Error(`${scene.id}: duplicate rendered target identity`);
  }
  return targets;
}

function floorElevation(scene: TownSceneDescriptor, point: Vec3): number {
  for (const zone of scene.elevationZones) {
    if (point.x < zone.minX || point.x > zone.maxX) continue;
    if (point.z >= zone.minZ && point.z <= zone.maxZ) return zone.y;
    const { rampMinZ, rampMaxZ, rampSouthToY } = zone;
    if (rampMinZ !== undefined && rampMaxZ !== undefined && rampSouthToY !== undefined &&
        point.z >= rampMinZ && point.z <= rampMaxZ) {
      const fraction = (point.z - rampMinZ) / (rampMaxZ - rampMinZ);
      return zone.y * (1 - fraction) + rampSouthToY * fraction;
    }
  }
  return 0;
}

export function checkSpatial(scene: TownSceneDescriptor) {
  // The production audit checks obstacle pairs, surfaces, and spawn/target
  // reachability. Also tie NPC footprints to the actor anchors, since moving an
  // actor can overlap furniture while leaving its navigation obstacle intact.
  const issues = [...validateSceneSpatialLayout(scene).issues];
  for (const npc of scene.npcs) {
    const footprint = scene.obstacles.find((obstacle) => obstacle.id === npc.obstacleId);
    const halfX = footprint ? (footprint.maxX - footprint.minX) / 2 : 0.31;
    const halfZ = footprint ? (footprint.maxZ - footprint.minZ) / 2 : 0.31;
    for (const obstacle of scene.obstacles) {
      if (obstacle.id === npc.obstacleId || obstacle.surfaceGroup !== undefined) continue;
      const { x, z } = npc.position;
      const overlapX = Math.min(x + halfX, obstacle.maxX) - Math.max(x - halfX, obstacle.minX);
      const overlapZ = Math.min(z + halfZ, obstacle.maxZ) - Math.max(z - halfZ, obstacle.minZ);
      if (overlapX > 1e-6 && overlapZ > 1e-6) {
        issues.push({
          code: 'E_SPATIAL_OVERLAP', sceneId: scene.id,
          targetId: `${npc.obstacleId ?? npc.id}:${obstacle.id}`,
          message: `${npc.npcId} footprint overlaps ${obstacle.id} (${overlapX.toFixed(3)}m × ${overlapZ.toFixed(3)}m)`,
        });
      }
    }
  }
  return issues;
}

export function withOverlap(scene: TownSceneDescriptor): TownSceneDescriptor {
  const table = requireValue(scene.obstacles.find((obstacle) => obstacle.id === BISTRO_TABLE), BISTRO_TABLE);
  const mama = requireValue(scene.npcs.find((npc) => npc.obstacleId === MAMA_OBSTACLE), MAMA_OBSTACLE);
  return {
    ...scene,
    npcs: scene.npcs.map((npc) => npc === mama ? {
      ...npc, position: {
        x: (table.minX + table.maxX) / 2, y: npc.position.y, z: (table.minZ + table.maxZ) / 2,
      },
    } : npc),
  };
}
