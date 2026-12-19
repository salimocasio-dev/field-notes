import type { TownPoint, TownStageSnapshot, TownStageTarget } from '@coqui/contracts';
import { pointBlocked, snapPointToWalkable } from './pathfinding.ts';
import { sceneStandSpotAt } from './scene-layout.ts';
import { layoutPointToWorldUnclamped, worldPointToLayout } from './scenes/helpers.ts';
import type { TownSceneDescriptor } from './scenes/types.ts';

/** Where the player stands to use a target, and what to face once there, in layout units. */
export interface TargetApproach {
  /** The floor point to walk to. */
  readonly point: TownPoint;
  /** What the player faces on arrival. */
  readonly face: TownPoint;
  /** The stand spot `point` is, when it is one the stage publishes: walk there by symbol. */
  readonly spotId?: string;
}

interface FloorPoint {
  readonly x: number;
  readonly z: number;
}

const PLAYER_ACTOR_ID = 'player';

/** An npc this close to its authored anchor uses the anchor's own approach point. */
const NPC_ANCHOR_REACH = 0.75;

/** How far from an npc the player stops when the npc stands off its authored anchor. */
const NPC_TALK_DISTANCE = 0.85;

/** A moved item this close to an anchor's contact point is at that anchor. */
const MOVED_ITEM_REACH = 0.12;

/** Closer than this, in scene metres, the player is already there: no walk is sent. */
export const ARRIVED_DISTANCE = 0.15;

function distance(a: FloorPoint, b: FloorPoint): number {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

function walkable(scene: TownSceneDescriptor, point: FloorPoint): boolean {
  return !pointBlocked(point.x, point.z, scene.walkBounds, scene.obstacles);
}

/**
 * A walkable point about `away` from `around`, on the side `toward` is on. Tries the straight
 * line first, then fans out to both sides, then falls back to the nearest walkable point.
 */
function standNear(
  scene: TownSceneDescriptor,
  around: FloorPoint,
  toward: FloorPoint,
  away: number,
): FloorPoint | null {
  const base = Math.atan2(toward.z - around.z, toward.x - around.x);
  const safeBase = Number.isFinite(base) ? base : Math.PI / 2;
  for (const turn of [0, 0.5, -0.5, 1, -1, 1.5, -1.5, 2.1, -2.1, Math.PI]) {
    const candidate = {
      x: around.x + Math.cos(safeBase + turn) * away,
      z: around.z + Math.sin(safeBase + turn) * away,
    };
    if (walkable(scene, candidate)) return candidate;
  }
  const snapped = snapPointToWalkable({ x: around.x, y: 0, z: around.z }, scene.walkBounds, scene.obstacles);
  return snapped === null ? null : { x: snapped.x, z: snapped.z };
}

function approachOf(scene: TownSceneDescriptor, walkTo: FloorPoint, face: FloorPoint): TargetApproach {
  return {
    point: worldPointToLayout(scene.floorSpace, walkTo),
    face: worldPointToLayout(scene.floorSpace, face),
  };
}

function playerFloor(
  scene: TownSceneDescriptor,
  snapshot: TownStageSnapshot,
  playerAt: TownPoint | null,
): FloorPoint {
  const fromSnapshot = snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID)?.position;
  const at = playerAt ?? fromSnapshot;
  return at === undefined ? scene.spawn : layoutPointToWorldUnclamped(scene.floorSpace, at);
}

function actorApproach(
  scene: TownSceneDescriptor,
  snapshot: TownStageSnapshot,
  actorId: string,
  player: FloorPoint,
): TargetApproach | null {
  const actor = snapshot.actors.find((entry) => entry.id === actorId);
  if (actor === undefined || actor.kind !== 'npc') return null;
  const at = layoutPointToWorldUnclamped(scene.floorSpace, actor.position);
  // A stand spot says where its person is reached from: beside them in the same bay of the porch
  // (so a column is never between the two), or in front of the window they are behind.
  const staged = sceneStandSpotAt(scene, actor.position);
  if (staged?.reach != null && staged.reachSpotId !== null) {
    return { point: staged.reach, face: actor.position, spotId: staged.reachSpotId };
  }
  const anchor = scene.npcs.find((npc) => npc.npcId === actorId);
  if (anchor !== undefined && distance(at, anchor.position) <= NPC_ANCHOR_REACH) {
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
  player: FloorPoint,
): TargetApproach | null {
  const anchors = Object.values(scene.interactionAnchors ?? {});
  const item = snapshot.items.find((entry) => entry.id === itemId);
  if (item?.position != null) {
    // The script put the item somewhere else (the glass left on the chair): use that place.
    const at = layoutPointToWorldUnclamped(scene.floorSpace, item.position);
    const moved = anchors.find(
      (anchor) => anchor.kind !== 'door' && distance(anchor.contact, at) <= MOVED_ITEM_REACH,
    );
    if (moved !== undefined) return approachOf(scene, moved.approach, moved.facing);
    const stand = standNear(scene, at, player, NPC_TALK_DISTANCE);
    return stand === null ? null : approachOf(scene, stand, at);
  }
  const prop = scene.props.find((candidate) => candidate.touchAreaId === itemId || candidate.id === itemId);
  if (prop !== undefined && prop.walkTo !== null) return approachOf(scene, prop.walkTo, prop.faceTarget);
  const anchor = scene.interactionAnchors?.[itemId] ?? anchors.find((candidate) => candidate.touchAreaId === itemId);
  if (anchor !== undefined) return approachOf(scene, anchor.approach, anchor.facing);
  const doorway = scene.doorways.find((candidate) => candidate.touchAreaId === itemId || candidate.id === itemId);
  if (doorway !== undefined) return approachOf(scene, doorway.walkTo, doorway.position);
  return null;
}

/**
 * Where the player walks to before using a tapped person, thing or door, from the room's scene
 * (the snapshot's room, as `getTownScene` gives it): a stand spot's reach spot, an npc's or prop's `walkTo`, an interaction anchor's
 * `approach`, a doorway's `walkTo`. Null when the scene knows no way to it (the tap then acts from
 * where the player stands). `playerAt` is the player's last known floor point, or null for the
 * snapshot's.
 */
export function resolveTargetApproach(
  scene: TownSceneDescriptor | null,
  snapshot: TownStageSnapshot,
  target: TownStageTarget,
  playerAt: TownPoint | null = null,
): TargetApproach | null {
  if (scene === null) return null;
  const player = playerFloor(scene, snapshot, playerAt);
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

/** Slack, in metres, around a bound prop's footprint that still counts as a tap on it. */
export const BOUND_PROP_TAP_MARGIN = 0.25;

/** Metres past the floor's edge a bound-prop tap may still land (see `boundPropAtLayoutPoint`). */
const FLOOR_EDGE_SLACK = 0.5;

/**
 * How far, in metres of floor per metre of prop height, the stage's floor-plane pick lands behind
 * an asked-for prop when the learner taps its visible body. The pick is the camera ray cut with
 * the floor, so a tap at height h on the prop lands about h * cot(camera depression) further from
 * the camera than the prop's base. Measured on the authored `family_house_front` scene with the
 * spawn follow camera (393x852 and 1280x800) at the prop's top edge, the worst case needed 1.29
 * (big planter, 1280x800; 1.04 on the 393x852 phone; 0.21 at half height). 1.35 keeps a margin
 * over that worst case.
 */
export const BOUND_PROP_TAP_BODY_REACH = 1.35;

/** A prop of the scene a feature target is drawn as, by the prop's own id. */
export interface BoundPropRef {
  readonly propId: string;
}

function distanceToSegment(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number {
  const dx = bx - ax;
  const dz = bz - az;
  const lengthSq = dx * dx + dz * dz;
  const t = lengthSq === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (pz - az) * dz) / lengthSq));
  return Math.hypot(px - (ax + t * dx), pz - (az + t * dz));
}

/**
 * Interim until the porch props are interactive in the scene: the stage then reports a floor point
 * for a tap on them. Returns the stage id of the bound prop that point belongs to, so the tap acts
 * on the target instead of walking. Interactive props are never handled here (the stage picks
 * them itself).
 *
 * A prop that is not asked for keeps the tight footprint circle (half extent + margin). The prop
 * that IS asked for (highlighted) also owns the floor behind it: the floor point of a tap on its
 * visible body lies up to `BOUND_PROP_TAP_BODY_REACH * height` further away from the camera, along
 * the camera's ground direction, so its area is a capsule from the footprint centre along that
 * line. When several props match, the one whose area the point is nearest to wins.
 */
export function boundPropAtLayoutPoint(
  scene: TownSceneDescriptor | null,
  snapshot: TownStageSnapshot,
  point: TownPoint,
  bound: readonly BoundPropRef[],
): string | null {
  if (scene === null) return null;
  const floor = scene.floorSpace;
  const world = layoutPointToWorldUnclamped(floor, point);
  // A tap off the room's floor never counts. The props at the floor's edge are the exception for
  // the little the tap on their body can land past it (the small planters' tops land up to ~0.1 m
  // outside), so the floor is allowed `FLOOR_EDGE_SLACK` more on every side.
  if (
    world.x < floor.minWx - FLOOR_EDGE_SLACK || world.x > floor.maxWx + FLOOR_EDGE_SLACK ||
    world.z < floor.minWz - FLOOR_EDGE_SLACK || world.z > floor.maxWz + FLOOR_EDGE_SLACK
  ) {
    return null;
  }
  // The follow camera sits straight behind the player (its x follows the player's x, it looks
  // along -z), so the floor point of a tap on a prop's body lies along the line from the camera
  // through the prop: radially away from the camera's ground position.
  const player = snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID);
  const cameraX = player === undefined ? scene.camera.position.x : layoutPointToWorldUnclamped(floor, player.position).x;
  const cameraZ = scene.camera.position.z;
  let best: { readonly stageId: string; readonly gap: number } | null = null;
  for (const { propId } of bound) {
    const anchor = scene.props.find((prop) => prop.id === propId);
    if (anchor === undefined || anchor.interactive) continue;
    const stageId = anchor.touchAreaId ?? anchor.id;
    const item = snapshot.items.find((entry) => entry.id === stageId);
    if (item === undefined || item.state === 'hidden') continue;
    const { bounds3d } = anchor;
    const reach = Math.max(bounds3d.maxX - bounds3d.minX, bounds3d.maxZ - bounds3d.minZ) / 2 + BOUND_PROP_TAP_MARGIN;
    const behind = item.state === 'highlighted' ? BOUND_PROP_TAP_BODY_REACH * Math.max(0, bounds3d.maxY - bounds3d.minY) : 0;
    const radialX = anchor.position.x - cameraX;
    const radialZ = anchor.position.z - cameraZ;
    const radialLength = Math.hypot(radialX, radialZ) || 1;
    const gap = distanceToSegment(
      world.x, world.z, anchor.position.x, anchor.position.z,
      anchor.position.x + (radialX / radialLength) * behind, anchor.position.z + (radialZ / radialLength) * behind,
    );
    if (gap <= reach && (best === null || gap < best.gap)) best = { stageId, gap };
  }
  return best?.stageId ?? null;
}
