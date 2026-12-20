import type { NavMesh } from 'navcat';
import { porchObstacles } from './family-house/front-geometry.ts';
import { resolveFamilyHouseRoomKey } from './family-house/index.ts';
import { RoomNavController, type StageNavPortal } from './nav-locomotion.ts';
import type { StageSceneDescriptor, StageSceneObstacle } from './types.ts';

/**
 * Obstacle hygiene (LT06): a box that stands for an npc (`dynamicActorId`) blocks the nav mesh
 * only while that npc is on stage, not walking, and still standing in it. A static obstacle
 * always blocks. The stage rebuilds the descriptor nav mesh when this set changes.
 */

/** How far outside its box an npc may stand and still count as standing in it, in metres. */
export const DYNAMIC_BOX_GROW = 0.25;

/** The part of an actor the active set looks at. */
export interface NavObstacleActor {
  readonly position: { readonly x: number; readonly z: number };
  readonly activeWalkRequestId: string | null;
  readonly walkQueue: readonly unknown[];
}

const dynamicBoxCache = new WeakMap<readonly StageSceneObstacle[], readonly StageSceneObstacle[]>();

function dynamicBoxes(descriptor: StageSceneDescriptor): readonly StageSceneObstacle[] {
  let boxes = dynamicBoxCache.get(descriptor.obstacles);
  if (boxes === undefined) {
    boxes = descriptor.obstacles.filter((box) => box.dynamicActorId !== undefined);
    dynamicBoxCache.set(descriptor.obstacles, boxes);
  }
  return boxes;
}

function isActive(
  box: StageSceneObstacle,
  actors: ReadonlyMap<string, NavObstacleActor>,
  excludeActorId: string | undefined,
): boolean {
  const id = box.dynamicActorId;
  if (id === undefined || id === excludeActorId) return false;
  const actor = actors.get(id);
  if (actor === undefined || actor.activeWalkRequestId !== null || actor.walkQueue.length > 0) return false;
  const { x, z } = actor.position;
  return (
    x >= box.minX - DYNAMIC_BOX_GROW &&
    x <= box.maxX + DYNAMIC_BOX_GROW &&
    z >= box.minZ - DYNAMIC_BOX_GROW &&
    z <= box.maxZ + DYNAMIC_BOX_GROW
  );
}

/**
 * The static obstacles plus each dynamic box whose npc exists in `actors`, is not walking and
 * stands inside the box grown by 0.25 m. `excludeActorId` leaves that actor's own box out (it is
 * about to walk). An actor absent from `actors` contributes no box.
 */
export function activeNavObstacles(
  descriptor: StageSceneDescriptor,
  actors: ReadonlyMap<string, NavObstacleActor>,
  excludeActorId?: string,
): readonly StageSceneObstacle[] {
  const dynamic = dynamicBoxes(descriptor);
  if (dynamic.length === 0) return descriptor.obstacles;
  return descriptor.obstacles.filter(
    (box) => box.dynamicActorId === undefined || isActive(box, actors, excludeActorId),
  );
}

/** Sorted ids of the dynamic boxes the active set includes, joined by `,` (empty for none). */
export function navObstacleSignature(
  descriptor: StageSceneDescriptor,
  actors: ReadonlyMap<string, NavObstacleActor>,
  excludeActorId?: string,
): string {
  const dynamic = dynamicBoxes(descriptor);
  if (dynamic.length === 0) return '';
  const ids: string[] = [];
  for (const box of dynamic) {
    if (isActive(box, actors, excludeActorId)) ids.push(box.id);
  }
  return ids.sort().join(',');
}

/** True when the room walks a baked nav mesh (never the porch, whose published mesh is stale). */
export function isBakedNav(
  descriptor: StageSceneDescriptor,
  resolvedNavMesh: NavMesh | string | null | undefined,
): boolean {
  return resolveFamilyHouseRoomKey(descriptor.id) !== 'front' && Boolean(resolvedNavMesh ?? descriptor.navMesh);
}

/** The descriptor nav controller for `obstacles`; the porch adds its door leaf, shutters and columns. */
export function descriptorNavController(
  descriptor: StageSceneDescriptor,
  obstacles: readonly StageSceneObstacle[],
  portals: readonly StageNavPortal[],
  lockedDoorIds: Iterable<string>,
): RoomNavController {
  const porch = resolveFamilyHouseRoomKey(descriptor.id) === 'front';
  return RoomNavController.fromDescriptor(
    descriptor.walkBounds,
    porch ? porchObstacles({ ...descriptor, obstacles }) : obstacles,
    portals,
    lockedDoorIds,
  );
}
