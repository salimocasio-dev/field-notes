import type { TownPoint, TownStageSnapshot, TownStageTarget } from '@coqui/contracts';
import {
  getTownScene,
  pointBlocked,
  snapPointToWalkable,
  worldPointToLayout,
  type TownSceneDescriptor,
} from '@coqui/town-scenes';
import { familyHouseStandApproach } from './family-house-targets.ts';

type FloorSpace = TownSceneDescriptor['floorSpace'];

/** A point on the room floor in scene metres. */
export interface FloorWorldPoint {
  readonly x: number;
  readonly z: number;
}

/** Where the player stands to use a target, and what to face once there. */
export interface TargetApproach {
  /** The floor point to walk to, in layout units. */
  readonly point: TownPoint;
  /** What the player faces on arrival, in scene metres. */
  readonly face: FloorWorldPoint;
}

const PLAYER_ACTOR_ID = 'player';

/** An npc this close to its authored anchor uses the anchor's own approach point. */
const NPC_ANCHOR_REACH = 0.75;

/** How far from an npc the player stops when the npc stands off its authored anchor. */
const NPC_TALK_DISTANCE = 0.85;

/** A moved item this close to an anchor's contact point is at that anchor. */
const MOVED_ITEM_REACH = 0.12;

/** Closer than this, the player is already there: no walk is sent. */
export const ARRIVED_DISTANCE = 0.15;

/**
 * Layout to world WITHOUT clamping (the scene package's `layoutPointToWorld` clamps to the floor
 * edges, which would pull a point far off the playable floor onto the edge).
 */
export function unclampedWorld(floor: FloorSpace, point: TownPoint): FloorWorldPoint {
  const tx = (point.x - floor.minLx) / Math.max(1e-6, floor.maxLx - floor.minLx);
  const tz = (point.y - floor.minLy) / Math.max(1e-6, floor.maxLy - floor.minLy);
  return {
    x: floor.minWx + tx * (floor.maxWx - floor.minWx),
    z: floor.minWz + tz * (floor.maxWz - floor.minWz),
  };
}

export function worldDistance(a: FloorWorldPoint, b: FloorWorldPoint): number {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

/**
 * The stage heading (radians, counter-clockwise from +x on the floor plane) of someone at `from`
 * looking at `to`. It is the stage's own `turnTo` yaw (`atan2(dx, dz)`) turned back into a
 * snapshot heading, so a snapshot carrying it leaves the actor facing the same way. Null when the
 * two points are too close to tell a direction.
 */
export function headingToward(from: FloorWorldPoint, to: FloorWorldPoint): number | null {
  const dx = to.x - from.x;
  const dz = to.z - from.z;
  if (Math.hypot(dx, dz) <= 0.02) return null;
  return Math.atan2(dx, dz) - Math.PI / 2;
}

function walkable(scene: TownSceneDescriptor, point: FloorWorldPoint): boolean {
  return !pointBlocked(point.x, point.z, scene.walkBounds, scene.obstacles);
}

/**
 * A walkable point about `distance` away from `around`, on the side `toward` is on. Tries the
 * straight line first, then fans out to both sides, then falls back to the nearest walkable point.
 */
function standNear(
  scene: TownSceneDescriptor,
  around: FloorWorldPoint,
  toward: FloorWorldPoint,
  distance: number,
): FloorWorldPoint | null {
  const base = Math.atan2(toward.z - around.z, toward.x - around.x);
  const safeBase = Number.isFinite(base) ? base : Math.PI / 2;
  for (const turn of [0, 0.5, -0.5, 1, -1, 1.5, -1.5, 2.1, -2.1, Math.PI]) {
    const candidate = {
      x: around.x + Math.cos(safeBase + turn) * distance,
      z: around.z + Math.sin(safeBase + turn) * distance,
    };
    if (walkable(scene, candidate)) return candidate;
  }
  const snapped = snapPointToWalkable(
    { x: around.x, y: 0, z: around.z },
    scene.walkBounds,
    scene.obstacles,
  );
  return snapped === null ? null : { x: snapped.x, z: snapped.z };
}

function approachOf(
  scene: TownSceneDescriptor,
  walkTo: FloorWorldPoint,
  face: FloorWorldPoint,
): TargetApproach {
  return { point: worldPointToLayout(scene.floorSpace, walkTo), face: { x: face.x, z: face.z } };
}

function playerWorld(
  scene: TownSceneDescriptor,
  snapshot: TownStageSnapshot,
  playerAt: TownPoint | null,
): FloorWorldPoint {
  const fromSnapshot = snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID)?.position;
  const at = playerAt ?? fromSnapshot;
  return at === undefined ? { x: scene.spawn.x, z: scene.spawn.z } : unclampedWorld(scene.floorSpace, at);
}

function actorApproach(
  scene: TownSceneDescriptor,
  snapshot: TownStageSnapshot,
  actorId: string,
  player: FloorWorldPoint,
): TargetApproach | null {
  const actor = snapshot.actors.find((entry) => entry.id === actorId);
  if (actor === undefined || actor.kind !== 'npc') return null;
  const at = unclampedWorld(scene.floorSpace, actor.position);
  // A staged porch place says where its person is reached from: beside them in the same bay of
  // the porch (so a column is never between the two), or in front of the window they are behind.
  const staged = familyHouseStandApproach(snapshot.roomId, at);
  if (staged !== null) return approachOf(scene, staged, at);
  const anchor = scene.npcs.find((npc) => npc.npcId === actorId);
  if (anchor !== undefined && worldDistance(at, anchor.position) <= NPC_ANCHOR_REACH) {
    return approachOf(scene, anchor.walkTo, at);
  }
  // The script moved the npc away from the authored anchor: stop a step short of where it stands.
  const stand = standNear(scene, at, player, NPC_TALK_DISTANCE);
  return stand === null ? null : approachOf(scene, stand, at);
}

function itemApproach(
  scene: TownSceneDescriptor,
  snapshot: TownStageSnapshot,
  itemId: string,
  player: FloorWorldPoint,
): TargetApproach | null {
  const anchors = Object.values(scene.interactionAnchors ?? {});
  const item = snapshot.items.find((entry) => entry.id === itemId);
  if (item?.position != null) {
    // The script put the item somewhere else (the glass left on the chair): use that place.
    const at = unclampedWorld(scene.floorSpace, item.position);
    const moved = anchors.find(
      (anchor) => anchor.kind !== 'door' && worldDistance(anchor.contact, at) <= MOVED_ITEM_REACH,
    );
    if (moved !== undefined) return approachOf(scene, moved.approach, moved.facing);
    const stand = standNear(scene, at, player, NPC_TALK_DISTANCE);
    return stand === null ? null : approachOf(scene, stand, at);
  }
  const prop = scene.props.find(
    (candidate) => candidate.touchAreaId === itemId || candidate.id === itemId,
  );
  if (prop !== undefined && prop.walkTo !== null) {
    return approachOf(scene, prop.walkTo, prop.faceTarget);
  }
  const anchor =
    scene.interactionAnchors?.[itemId] ??
    anchors.find((candidate) => candidate.touchAreaId === itemId);
  if (anchor !== undefined) return approachOf(scene, anchor.approach, anchor.facing);
  const doorway = scene.doorways.find(
    (candidate) => candidate.touchAreaId === itemId || candidate.id === itemId,
  );
  if (doorway !== undefined) return approachOf(scene, doorway.walkTo, doorway.position);
  return null;
}

/**
 * Where the player walks to before using a tapped person, thing or door, from the room's authored
 * scene: an npc's or prop's `walkTo`, an interaction anchor's `approach`, a doorway's `walkTo`.
 * Null when the scene knows no way to it (the tap then acts from where the player stands).
 * `playerAt` is the player's last known floor point, or null for the snapshot's.
 */
export function resolveTargetApproach(
  snapshot: TownStageSnapshot,
  target: TownStageTarget,
  playerAt: TownPoint | null = null,
): TargetApproach | null {
  const scene = snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
  if (scene === null) return null;
  const player = playerWorld(scene, snapshot, playerAt);
  switch (target.kind) {
    case 'actor':
      return target.id === PLAYER_ACTOR_ID ? null : actorApproach(scene, snapshot, target.id, player);
    case 'item':
      return itemApproach(scene, snapshot, target.id, player);
    case 'doorway': {
      const doorway = scene.doorways.find((candidate) => candidate.id === target.id);
      return doorway === undefined ? null : approachOf(scene, doorway.walkTo, doorway.position);
    }
    case 'point':
      return null;
  }
}
