import { AVATAR_RADIUS, RoomNavController } from './nav-locomotion.ts';
import type {
  StageLayoutAuditResult,
  StageSceneObstacle,
  StageVec3,
  StageWalkBounds,
} from './types.ts';

export interface WalkVec2 {
  readonly x: number;
  readonly z: number;
}

export interface PathResult {
  readonly reachable: boolean;
  readonly points: readonly StageVec3[];
}

export const GRID_STEP = 0.25;
export { AVATAR_RADIUS };

export function pointBlocked(
  x: number,
  z: number,
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
  padding = AVATAR_RADIUS,
): boolean {
  if (
    x < bounds.minX + padding ||
    x > bounds.maxX - padding ||
    z < bounds.minZ + padding ||
    z > bounds.maxZ - padding
  ) {
    return true;
  }
  for (const ob of obstacles) {
    if (ob.surfaceGroup) continue;
    if (
      x >= ob.minX - padding &&
      x <= ob.maxX + padding &&
      z >= ob.minZ - padding &&
      z <= ob.maxZ + padding
    ) {
      return true;
    }
  }
  return false;
}

function segmentIntersectsRectInterior(
  ax: number,
  az: number,
  bx: number,
  bz: number,
  minX: number,
  maxX: number,
  minZ: number,
  maxZ: number,
): boolean {
  const eps = 1e-6;
  const dx = bx - ax;
  const dz = bz - az;
  let tMin = 0;
  let tMax = 1;

  if (Math.abs(dx) < 1e-9) {
    if (ax <= minX + eps || ax >= maxX - eps) return false;
  } else {
    const invDx = 1 / dx;
    let t1 = (minX - ax) * invDx;
    let t2 = (maxX - ax) * invDx;
    if (t1 > t2) {
      const tmp = t1;
      t1 = t2;
      t2 = tmp;
    }
    tMin = Math.max(tMin, t1);
    tMax = Math.min(tMax, t2);
    if (tMin >= tMax - 1e-7) return false;
  }

  if (Math.abs(dz) < 1e-9) {
    if (az <= minZ + eps || az >= maxZ - eps) return false;
  } else {
    const invDz = 1 / dz;
    let t1 = (minZ - az) * invDz;
    let t2 = (maxZ - az) * invDz;
    if (t1 > t2) {
      const tmp = t1;
      t1 = t2;
      t2 = tmp;
    }
    tMin = Math.max(tMin, t1);
    tMax = Math.min(tMax, t2);
    if (tMin >= tMax - 1e-7) return false;
  }

  return tMax > tMin + 1e-7;
}

export function hasClearLineOfSight(
  a: WalkVec2,
  b: WalkVec2,
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
  margin = AVATAR_RADIUS,
): boolean {
  if (
    a.x < bounds.minX + margin ||
    a.x > bounds.maxX - margin ||
    a.z < bounds.minZ + margin ||
    a.z > bounds.maxZ - margin ||
    b.x < bounds.minX + margin ||
    b.x > bounds.maxX - margin ||
    b.z < bounds.minZ + margin ||
    b.z > bounds.maxZ - margin
  ) {
    return false;
  }

  for (const ob of obstacles) {
    if (ob.surfaceGroup) continue;
    if (
      segmentIntersectsRectInterior(
        a.x,
        a.z,
        b.x,
        b.z,
        ob.minX - margin,
        ob.maxX + margin,
        ob.minZ - margin,
        ob.maxZ + margin,
      )
    ) {
      return false;
    }
  }
  return true;
}

export function snapPointToWalkable(
  pt: StageVec3,
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
  maxRadius = 1.5,
): StageVec3 | null {
  const clampedX = Math.max(
    bounds.minX + AVATAR_RADIUS,
    Math.min(bounds.maxX - AVATAR_RADIUS, pt.x),
  );
  const clampedZ = Math.max(
    bounds.minZ + AVATAR_RADIUS,
    Math.min(bounds.maxZ - AVATAR_RADIUS, pt.z),
  );
  if (!pointBlocked(clampedX, clampedZ, bounds, obstacles, AVATAR_RADIUS)) {
    return { x: clampedX, y: pt.y, z: clampedZ };
  }
  for (let r = 0.15; r <= maxRadius; r += 0.15) {
    for (let a = 0; a < 24; a += 1) {
      const ang = (a / 24) * Math.PI * 2;
      const cx = clampedX + Math.cos(ang) * r;
      const cz = clampedZ + Math.sin(ang) * r;
      if (!pointBlocked(cx, cz, bounds, obstacles, AVATAR_RADIUS)) {
        return { x: cx, y: pt.y, z: cz };
      }
    }
  }
  return null;
}

export function findPath(
  startRaw: StageVec3 | WalkVec2,
  goalRaw: StageVec3 | WalkVec2,
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
): PathResult {
  const startY = 'y' in startRaw ? startRaw.y : 0;
  const goalY = 'y' in goalRaw ? goalRaw.y : startY;
  const start: StageVec3 = { x: startRaw.x, y: startY, z: startRaw.z };
  const goal: StageVec3 = { x: goalRaw.x, y: goalY, z: goalRaw.z };

  if (
    pointBlocked(start.x, start.z, bounds, obstacles, AVATAR_RADIUS) ||
    pointBlocked(goal.x, goal.z, bounds, obstacles, AVATAR_RADIUS)
  ) {
    return { reachable: false, points: [] };
  }

  const dist = Math.hypot(goal.x - start.x, goal.z - start.z);
  if (dist < 1e-6) {
    return { reachable: true, points: [goal] };
  }

  const controller = RoomNavController.fromDescriptor(bounds, obstacles, [], [], AVATAR_RADIUS);
  const res = controller.findPath(
    { x: start.x, y: 0, z: start.z },
    { x: goal.x, y: 0, z: goal.z },
  );
  if (!res.reachable || res.points.length === 0) {
    return { reachable: false, points: [] };
  }

  return {
    reachable: true,
    points: res.points.map((pt) => ({ x: pt.x, y: goalY, z: pt.z })),
  };
}

export function runDisconnectedBarrierCheck(): boolean {
  const bounds: StageWalkBounds = { minX: -3, maxX: 3, minZ: -3, maxZ: 3 };
  const wall: StageSceneObstacle[] = [
    { id: 'solid_wall', minX: -3.5, maxX: 3.5, minZ: -0.25, maxZ: 0.25 },
  ];
  const blocked = findPath({ x: 0, y: 0, z: 1.5 }, { x: 0, y: 0, z: -1.5 }, bounds, wall);
  if (blocked.reachable || blocked.points.length !== 0) {
    return false;
  }

  const diagObstacles: StageSceneObstacle[] = [
    { id: 'diag_sw', minX: -3.5, maxX: -0.25, minZ: -3.5, maxZ: -0.25 },
    { id: 'diag_ne', minX: 0.25, maxX: 3.5, minZ: 0.25, maxZ: 3.5 },
  ];
  const diagBlocked = findPath(
    { x: 0.015, y: 0, z: -0.015 },
    { x: -0.015, y: 0, z: 0.015 },
    bounds,
    diagObstacles,
  );
  if (diagBlocked.reachable || diagBlocked.points.length !== 0) {
    return false;
  }

  const openRes = findPath({ x: 0, y: 0, z: 1.5 }, { x: 1.2, y: 0, z: 1.5 }, bounds, wall);
  return openRes.reachable && openRes.points.length > 0;
}

export function auditRoomLayout(
  roomName: string,
  spawn: StageVec3,
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
  walkTargets: ReadonlyArray<{ readonly id: string; readonly walkTo: StageVec3 }>,
): StageLayoutAuditResult {
  const issues: string[] = [];

  if (!runDisconnectedBarrierCheck()) {
    issues.push('[pathfinding] Disconnected barrier check failed');
  }

  const floorObs = obstacles.filter((o) => !o.surfaceGroup);
  for (let i = 0; i < floorObs.length; i += 1) {
    const a = floorObs[i];
    if (!a) continue;
    for (let j = i + 1; j < floorObs.length; j += 1) {
      const b = floorObs[j];
      if (!b) continue;
      const overlapX = Math.min(a.maxX, b.maxX) - Math.max(a.minX, b.minX);
      const overlapZ = Math.min(a.maxZ, b.maxZ) - Math.max(a.minZ, b.minZ);
      if (overlapX > 1e-6 && overlapZ > 1e-6) {
        issues.push(
          `[${roomName}] Overlap between "${a.id}" and "${b.id}" (${overlapX.toFixed(2)}m x ${overlapZ.toFixed(2)}m)`,
        );
      }
    }
  }

  if (pointBlocked(spawn.x, spawn.z, bounds, obstacles, AVATAR_RADIUS)) {
    issues.push(
      `[${roomName}] Spawn (${String(spawn.x)}, ${String(spawn.z)}) is blocked by an obstacle or out of bounds`,
    );
  }

  for (const t of walkTargets) {
    if (pointBlocked(t.walkTo.x, t.walkTo.z, bounds, obstacles, AVATAR_RADIUS)) {
      issues.push(
        `[${roomName}] Interactable "${t.id}" walkTo (${t.walkTo.x.toFixed(2)}, ${t.walkTo.z.toFixed(2)}) lacks ${String(AVATAR_RADIUS)}m clearance`,
      );
      continue;
    }
    const res = findPath(spawn, t.walkTo, bounds, obstacles);
    if (!res.reachable || res.points.length === 0) {
      issues.push(`[${roomName}] Interactable "${t.id}" walkTo unreachable from spawn`);
      continue;
    }
    const last = res.points[res.points.length - 1];
    if (!last || Math.hypot(last.x - t.walkTo.x, last.z - t.walkTo.z) > 0.05) {
      issues.push(`[${roomName}] Interactable "${t.id}" path did not reach exact walkTo`);
      continue;
    }
    let prev = spawn;
    for (let k = 0; k < res.points.length; k += 1) {
      const pt = res.points[k];
      if (pt && !hasClearLineOfSight(prev, pt, bounds, obstacles, AVATAR_RADIUS)) {
        issues.push(
          `[${roomName}] Path segment ${String(k)} to "${t.id}" penetrates an inflated obstacle (< ${String(AVATAR_RADIUS)}m clearance)`,
        );
        break;
      }
      if (pt) {
        prev = pt;
      }
    }
  }

  return { ok: issues.length === 0, issues };
}
