import type { SpatialRoom } from '@coqui/contracts';
import {
  createFindNearestPolyResult, DEFAULT_QUERY_FILTER, findNearestPoly, findPath,
  FindPathResultFlags, moveAlongSurface, type NavMesh,
} from 'navcat';

export type QuestPoint = Readonly<SpatialRoom['doors'][number]['position']>;
type Vector = [number, number, number];

const xzTolerance = 1e-6;
// QF05 bakes with a 0.05-unit cell height. Authored anchors may sit one cell below the surface.
const yTolerance = 0.05 + xzTolerance;
const searchExtents: Vector = [xzTolerance, yTolerance, xzTolerance];

const vector = ({ x, y, z }: QuestPoint): Vector => [x, y, z];
const point = ([x, y, z]: Vector): QuestPoint => ({ x, y, z });
const distance = (a: Vector, b: Vector): number => Math.hypot(a[0] - b[0], a[2] - b[2]);

export function atQuestPoint(a: QuestPoint, b: QuestPoint): boolean {
  return distance(vector(a), vector(b)) <= xzTolerance && Math.abs(a.y - b.y) <= yTolerance;
}

function nearestWalkable(mesh: NavMesh, position: Vector) {
  if (!position.every(Number.isFinite)) return null;
  const nearest = findNearestPoly(createFindNearestPolyResult(), mesh, position, searchExtents, DEFAULT_QUERY_FILTER);
  return nearest.success && atQuestPoint(point(nearest.position), point(position)) ? nearest : null;
}

export function isQuestPointWalkable(mesh: NavMesh, position: QuestPoint): boolean {
  return nearestWalkable(mesh, vector(position)) !== null;
}

/** Look up a complete corridor once, then take bounded steps on its surface. */
export function walkQuestPath(
  mesh: NavMesh,
  from: QuestPoint,
  to: QuestPoint,
  tickDistance: number,
  onTick: (position: QuestPoint, yaw: number) => void,
  fail: (reason: string) => never,
): void {
  const start = nearestWalkable(mesh, vector(from)) ?? fail('player is outside the baked navmesh');
  const end = nearestWalkable(mesh, vector(to)) ?? fail('target is outside the baked navmesh');
  const route = findPath(mesh, start.position, end.position, searchExtents, DEFAULT_QUERY_FILTER);
  if (!route.success || (route.flags & FindPathResultFlags.COMPLETE_PATH) === 0 ||
      (route.flags & FindPathResultFlags.PARTIAL_PATH) !== 0 || route.path.length === 0) {
    fail('navcat returned no complete path to the target');
  }

  let current = start.position;
  let nodeRef = start.nodeRef;
  for (const { position: waypoint } of route.path) {
    let remaining = distance(current, waypoint);
    while (remaining > xzTolerance) {
      const fraction = Math.min(1, tickDistance / remaining);
      const destination: Vector = [
        current[0] + (waypoint[0] - current[0]) * fraction,
        current[1] + (waypoint[1] - current[1]) * fraction,
        current[2] + (waypoint[2] - current[2]) * fraction,
      ];
      const moved = moveAlongSurface(mesh, nodeRef, current, destination, DEFAULT_QUERY_FILTER);
      const nextRemaining = distance(moved.position, waypoint);
      if (!moved.success || distance(current, moved.position) <= xzTolerance ||
          remaining - nextRemaining <= xzTolerance) {
        fail('navcat movement stalled before reaching the waypoint');
      }
      if (!isQuestPointWalkable(mesh, point(moved.position))) fail('navcat movement left the baked navmesh');
      onTick(point(moved.position), Math.atan2(moved.position[0] - current[0], moved.position[2] - current[2]));
      current = moved.position;
      nodeRef = moved.nodeRef;
      remaining = nextRemaining;
    }
  }
  if (!atQuestPoint(point(current), to)) fail('navcat path stopped short of the target');
}
