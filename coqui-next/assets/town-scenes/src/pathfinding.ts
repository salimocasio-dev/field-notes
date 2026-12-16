import type { SceneObstacle, Vec3, WalkBounds } from './types.ts';

export interface Vec2 {
  readonly x: number;
  readonly z: number;
}

export interface PathResult {
  readonly reachable: boolean;
  readonly points: readonly Vec3[];
}

export const GRID_STEP = 0.25;
export const AVATAR_RADIUS = 0.26;

interface GridNode {
  gx: number;
  gz: number;
  g: number;
  f: number;
  parent: GridNode | null;
  isGoal?: boolean;
}

function keyOf(gx: number, gz: number): number {
  return ((gx + 512) << 12) | (gz + 512);
}

export function pointBlocked(
  x: number,
  z: number,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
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
    if (ob.surfaceGroup !== undefined) continue;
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

function segmentIntersectsRect(
  ax: number,
  az: number,
  bx: number,
  bz: number,
  minX: number,
  maxX: number,
  minZ: number,
  maxZ: number,
): boolean {
  const dx = bx - ax;
  const dz = bz - az;
  let tMin = 0;
  let tMax = 1;

  if (Math.abs(dx) < 1e-9) {
    if (ax < minX || ax > maxX) return false;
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
    if (tMin > tMax) return false;
  }

  if (Math.abs(dz) < 1e-9) {
    if (az < minZ || az > maxZ) return false;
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
    if (tMin > tMax) return false;
  }

  return tMax >= tMin;
}

export function hasClearLineOfSight(
  a: Vec2,
  b: Vec2,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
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
    if (ob.surfaceGroup !== undefined) continue;
    if (
      segmentIntersectsRect(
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
  pt: Vec3,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
  maxRadius = 1.5,
): Vec3 | null {
  const clampedX = Math.max(bounds.minX + AVATAR_RADIUS, Math.min(bounds.maxX - AVATAR_RADIUS, pt.x));
  const clampedZ = Math.max(bounds.minZ + AVATAR_RADIUS, Math.min(bounds.maxZ - AVATAR_RADIUS, pt.z));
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
  startRaw: Vec3 | Vec2,
  goalRaw: Vec3 | Vec2,
  bounds: WalkBounds,
  obstacles: readonly SceneObstacle[],
): PathResult {
  const startY = 'y' in startRaw ? startRaw.y : 0;
  const goalY = 'y' in goalRaw ? goalRaw.y : startY;
  const start: Vec3 = { x: startRaw.x, y: startY, z: startRaw.z };
  const goal: Vec3 = { x: goalRaw.x, y: goalY, z: goalRaw.z };

  if (
    pointBlocked(start.x, start.z, bounds, obstacles, AVATAR_RADIUS) ||
    pointBlocked(goal.x, goal.z, bounds, obstacles, AVATAR_RADIUS)
  ) {
    return { reachable: false, points: [] };
  }

  const dist = Math.hypot(goal.x - start.x, goal.z - start.z);
  if (dist < 1e-6 || hasClearLineOfSight(start, goal, bounds, obstacles, AVATAR_RADIUS)) {
    return { reachable: true, points: [goal] };
  }

  const cols = Math.max(1, Math.floor((bounds.maxX - bounds.minX) / GRID_STEP));
  const rows = Math.max(1, Math.floor((bounds.maxZ - bounds.minZ) / GRID_STEP));

  const toWorld = (gx: number, gz: number): Vec3 => ({
    x: bounds.minX + gx * GRID_STEP,
    y: goalY,
    z: bounds.minZ + gz * GRID_STEP,
  });

  const walkCache = new Map<number, boolean>();
  const isCellWalkable = (gx: number, gz: number): boolean => {
    if (gx < 0 || gx > cols || gz < 0 || gz > rows) return false;
    const k = keyOf(gx, gz);
    const cached = walkCache.get(k);
    if (cached !== undefined) return cached;
    const wp = toWorld(gx, gz);
    const ok = !pointBlocked(wp.x, wp.z, bounds, obstacles, AVATAR_RADIUS);
    walkCache.set(k, ok);
    return ok;
  };

  const open: GridNode[] = [];
  const bestG = new Map<number, number>();
  const closed = new Set<number>();

  const fx = Math.floor((start.x - bounds.minX) / GRID_STEP);
  const fz = Math.floor((start.z - bounds.minZ) / GRID_STEP);
  for (let ox = -1; ox <= 2; ox += 1) {
    for (let oz = -1; oz <= 2; oz += 1) {
      const cx = Math.max(0, Math.min(cols, fx + ox));
      const cz = Math.max(0, Math.min(rows, fz + oz));
      if (!isCellWalkable(cx, cz)) continue;
      const wp = toWorld(cx, cz);
      if (!hasClearLineOfSight(start, wp, bounds, obstacles, AVATAR_RADIUS)) continue;
      const ck = keyOf(cx, cz);
      const distStart = Math.hypot(wp.x - start.x, wp.z - start.z);
      const prevG = bestG.get(ck);
      if (prevG !== undefined && distStart >= prevG) continue;
      bestG.set(ck, distStart);
      open.push({
        gx: cx,
        gz: cz,
        g: distStart,
        f: distStart + Math.hypot(goal.x - wp.x, goal.z - wp.z),
        parent: null,
      });
    }
  }

  const dirs: ReadonlyArray<readonly [number, number, number]> = [
    [1, 0, GRID_STEP],
    [-1, 0, GRID_STEP],
    [0, 1, GRID_STEP],
    [0, -1, GRID_STEP],
    [1, 1, GRID_STEP * Math.SQRT2],
    [-1, 1, GRID_STEP * Math.SQRT2],
    [1, -1, GRID_STEP * Math.SQRT2],
    [-1, -1, GRID_STEP * Math.SQRT2],
  ];

  const GOAL_KEY = -99999999;
  let foundNode: GridNode | null = null;
  let iterations = 0;

  while (open.length > 0 && iterations < 8000) {
    iterations += 1;
    let bestIdx = 0;
    for (let i = 1; i < open.length; i += 1) {
      const candidate = open[i];
      const best = open[bestIdx];
      if (candidate !== undefined && best !== undefined && candidate.f < best.f) {
        bestIdx = i;
      }
    }
    const spliced = open.splice(bestIdx, 1);
    const cur = spliced[0];
    if (cur === undefined) break;
    if (cur.isGoal === true) {
      foundNode = cur;
      break;
    }

    const ck = keyOf(cur.gx, cur.gz);
    if (closed.has(ck)) continue;
    closed.add(ck);

    const curWorld = toWorld(cur.gx, cur.gz);
    const distToGoal = Math.hypot(goal.x - curWorld.x, goal.z - curWorld.z);
    if (
      distToGoal <= GRID_STEP * 2.2 &&
      hasClearLineOfSight(curWorld, goal, bounds, obstacles, AVATAR_RADIUS)
    ) {
      const ng = cur.g + distToGoal;
      const prevGoalG = bestG.get(GOAL_KEY);
      if (prevGoalG === undefined || ng < prevGoalG) {
        bestG.set(GOAL_KEY, ng);
        open.push({
          gx: cur.gx,
          gz: cur.gz,
          g: ng,
          f: ng,
          parent: cur,
          isGoal: true,
        });
      }
    }

    for (const [dx, dz, cost] of dirs) {
      const nx = cur.gx + dx;
      const nz = cur.gz + dz;
      if (nx < 0 || nx > cols || nz < 0 || nz > rows) continue;
      const nk = keyOf(nx, nz);
      if (closed.has(nk)) continue;

      if (!isCellWalkable(nx, nz)) continue;

      if (dx !== 0 && dz !== 0) {
        if (!isCellWalkable(cur.gx + dx, cur.gz) || !isCellWalkable(cur.gx, cur.gz + dz)) {
          continue;
        }
        const nextWorld = toWorld(nx, nz);
        if (!hasClearLineOfSight(curWorld, nextWorld, bounds, obstacles, AVATAR_RADIUS)) {
          continue;
        }
      }

      const ng = cur.g + cost;
      const prevG = bestG.get(nk);
      if (prevG !== undefined && ng >= prevG) continue;
      bestG.set(nk, ng);
      const nextWorld = toWorld(nx, nz);
      open.push({
        gx: nx,
        gz: nz,
        g: ng,
        f: ng + Math.hypot(goal.x - nextWorld.x, goal.z - nextWorld.z),
        parent: cur,
      });
    }
  }

  if (foundNode === null) {
    return { reachable: false, points: [] };
  }

  const rawPoints: Vec3[] = [start];
  const gridChain: Vec3[] = [];
  let ptr: GridNode | null = foundNode.isGoal === true ? foundNode.parent : foundNode;
  while (ptr !== null) {
    gridChain.push(toWorld(ptr.gx, ptr.gz));
    ptr = ptr.parent;
  }
  gridChain.reverse();
  rawPoints.push(...gridChain, goal);

  const smoothed: Vec3[] = [];
  let anchorIdx = 0;
  while (anchorIdx < rawPoints.length - 1) {
    let farthest = anchorIdx + 1;
    const anchor = rawPoints[anchorIdx];
    if (anchor === undefined) break;
    for (let probe = rawPoints.length - 1; probe > anchorIdx + 1; probe -= 1) {
      const target = rawPoints[probe];
      if (
        target !== undefined &&
        hasClearLineOfSight(anchor, target, bounds, obstacles, AVATAR_RADIUS)
      ) {
        farthest = probe;
        break;
      }
    }
    const chosen = rawPoints[farthest];
    if (chosen !== undefined) {
      smoothed.push(chosen);
    }
    anchorIdx = farthest;
  }

  let prev: Vec3 = start;
  for (const pt of smoothed) {
    if (!hasClearLineOfSight(prev, pt, bounds, obstacles, AVATAR_RADIUS)) {
      return { reachable: false, points: [] };
    }
    prev = pt;
  }

  return { reachable: true, points: smoothed.length > 0 ? smoothed : [goal] };
}

/** Proves `findPath` returns `reachable: false` across solid barriers and diagonally pinched corners. */
export function runDisconnectedBarrierCheck(): boolean {
  const bounds: WalkBounds = { minX: -3, maxX: 3, minZ: -3, maxZ: 3 };
  const wall: SceneObstacle[] = [
    { id: 'solid_wall', minX: -3.5, maxX: 3.5, minZ: -0.25, maxZ: 0.25 },
  ];
  const blocked = findPath({ x: 0, y: 0, z: 1.5 }, { x: 0, y: 0, z: -1.5 }, bounds, wall);
  if (blocked.reachable || blocked.points.length !== 0) {
    return false;
  }

  const diagObstacles: SceneObstacle[] = [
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
