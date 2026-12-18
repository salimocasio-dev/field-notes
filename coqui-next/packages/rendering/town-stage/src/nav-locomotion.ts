import {
  addOffMeshConnection,
  addTile,
  buildTile,
  createFindNearestPolyResult,
  createNavMesh,
  findNearestPoly,
  findPath as navcatFindPath,
  FindPathResultFlags,
  getNodeByRef,
  isValidNodeRef,
  moveAlongSurface as navcatMoveAlongSurface,
  type NavMesh,
  type NavMeshTileParams,
  type NodeRef,
  NodeType,
  OffMeshConnectionDirection,
  polygonsToNavMeshTilePolys,
  polysToTileDetailMesh,
  type QueryFilter,
  raycast as navcatRaycast,
  StraightPathPointFlags,
} from 'navcat';
import type { StageSceneObstacle, StageVec3, StageWalkBounds } from './types.ts';

export const NAV_AREA_WALKABLE = 0;
export const NAV_AREA_DOOR_OPEN = 10;
export const NAV_AREA_DOOR_LOCKED = 11;

export const NAV_FLAG_WALKABLE = 0x01;
export const NAV_FLAG_DOOR_OPEN = 0x02;
export const NAV_FLAG_DOOR_LOCKED = 0x04;
export const NAV_POINT_TOLERANCE = 1e-3;

const DEFAULT_WALK_PADDING = 0.26;
const WALK_GOAL_RADIUS = 2.5;
const DEFAULT_HALF_EXTENTS: [number, number, number] = [0.5, 2.0, 0.5];
const STRICT_HALF_EXTENTS: [number, number, number] = [0.05, 2.0, 0.05];

export interface StageNavPortal {
  readonly doorId: string;
  readonly fromRoomId: string;
  readonly toRoomId: string;
  readonly start: StageVec3;
  readonly end: StageVec3;
  readonly radius?: number;
  readonly traversal: 'oneWay' | 'bidirectional';
  readonly locked?: boolean;
}

export interface NavWaypoint {
  readonly position: StageVec3;
  readonly nodeRef: NodeRef | null;
  readonly isOffMesh: boolean;
  readonly doorId: string | null;
}

export interface NavPathResult {
  readonly reachable: boolean;
  readonly points: readonly StageVec3[];
  readonly waypoints: readonly NavWaypoint[];
}

export interface NavMoveResult {
  readonly success: boolean;
  readonly position: StageVec3;
  readonly nodeRef: NodeRef | null;
  readonly visited: readonly NodeRef[];
  readonly clipped: boolean;
}

export interface ComposedRoomInput {
  readonly roomId: string;
  readonly navMesh: NavMesh | string;
  readonly offset?: StageVec3;
}

interface InflatedRect {
  readonly minX: number;
  readonly maxX: number;
  readonly minZ: number;
  readonly maxZ: number;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function assertNavMeshShape(raw: unknown): NavMesh {
  if (!isPlainObject(raw)) {
    throw new Error('Invalid baked NavMesh: expected an object');
  }
  if (
    !isPlainObject(raw['tiles']) ||
    !Array.isArray(raw['nodes']) ||
    !Array.isArray(raw['links']) ||
    !isPlainObject(raw['offMeshConnections'])
  ) {
    throw new Error(
      'Invalid baked NavMesh: missing required tiles, nodes, links, or offMeshConnections fields',
    );
  }
  return raw as unknown as NavMesh;
}

/**
 * Parses a serialized `navcat` NavMesh JSON string or deep-clones an existing
 * `NavMesh` object without mutating caller input.
 */
export function parseBakedNavMesh(input: NavMesh | string): NavMesh {
  const parsed: unknown = typeof input === 'string' ? JSON.parse(input) : structuredClone(input);
  return assertNavMeshShape(parsed);
}

function pushUniqueSortedCoord(target: number[], value: number, eps = 1e-9): void {
  for (const existing of target) {
    if (Math.abs(existing - value) <= eps) {
      return;
    }
  }
  target.push(value);
}

/**
 * Builds an exact pure-TS `navcat` NavMesh from rectangular walk bounds and
 * floor obstacles via X-Z coordinate decomposition (zero T-junctions, +Y facing).
 */
export function buildNavMeshFromDescriptor(
  bounds: StageWalkBounds,
  obstacles: readonly StageSceneObstacle[],
  padding = DEFAULT_WALK_PADDING,
): NavMesh {
  const minX = bounds.minX + padding;
  const maxX = bounds.maxX - padding;
  const minZ = bounds.minZ + padding;
  const maxZ = bounds.maxZ - padding;

  if (maxX <= minX + 1e-6 || maxZ <= minZ + 1e-6) {
    return createNavMesh();
  }

  const blocked: InflatedRect[] = [];
  const xCuts: number[] = [minX, maxX];
  const zCuts: number[] = [minZ, maxZ];

  for (const ob of obstacles) {
    if (ob.surfaceGroup) continue;
    const obMinX = Math.max(minX, ob.minX - padding);
    const obMaxX = Math.min(maxX, ob.maxX + padding);
    const obMinZ = Math.max(minZ, ob.minZ - padding);
    const obMaxZ = Math.min(maxZ, ob.maxZ + padding);
    if (obMaxX <= obMinX + 1e-7 || obMaxZ <= obMinZ + 1e-7) {
      continue;
    }
    blocked.push({ minX: obMinX, maxX: obMaxX, minZ: obMinZ, maxZ: obMaxZ });
    pushUniqueSortedCoord(xCuts, obMinX);
    pushUniqueSortedCoord(xCuts, obMaxX);
    pushUniqueSortedCoord(zCuts, obMinZ);
    pushUniqueSortedCoord(zCuts, obMaxZ);
  }

  xCuts.sort((a, b) => a - b);
  zCuts.sort((a, b) => a - b);

  const zCount = zCuts.length;
  const vertexGrid = new Int32Array(xCuts.length * zCount).fill(-1);
  const vertices: number[] = [];

  const getVertexIndex = (ix: number, iz: number): number => {
    const slot = ix * zCount + iz;
    const existing = vertexGrid[slot];
    if (existing !== undefined && existing >= 0) {
      return existing;
    }
    const idx = vertices.length / 3;
    const vx = xCuts[ix] ?? minX;
    const vz = zCuts[iz] ?? minZ;
    vertices.push(vx, 0, vz);
    vertexGrid[slot] = idx;
    return idx;
  };

  const rawPolys: Array<{ vertices: number[]; flags: number; area: number }> = [];

  for (let ix = 0; ix < xCuts.length - 1; ix += 1) {
    const x0 = xCuts[ix];
    const x1 = xCuts[ix + 1];
    if (x0 === undefined || x1 === undefined || x1 - x0 <= 1e-7) continue;
    const mx = (x0 + x1) * 0.5;

    for (let iz = 0; iz < zCuts.length - 1; iz += 1) {
      const z0 = zCuts[iz];
      const z1 = zCuts[iz + 1];
      if (z0 === undefined || z1 === undefined || z1 - z0 <= 1e-7) continue;
      const mz = (z0 + z1) * 0.5;

      let covered = false;
      for (const rect of blocked) {
        if (mx > rect.minX && mx < rect.maxX && mz > rect.minZ && mz < rect.maxZ) {
          covered = true;
          break;
        }
      }
      if (covered) continue;

      // Positive triArea2D / +Y facing quad order: (x0,z0) -> (x0,z1) -> (x1,z1) -> (x1,z0)
      rawPolys.push({
        vertices: [
          getVertexIndex(ix, iz),
          getVertexIndex(ix, iz + 1),
          getVertexIndex(ix + 1, iz + 1),
          getVertexIndex(ix + 1, iz),
        ],
        flags: NAV_FLAG_WALKABLE,
        area: NAV_AREA_WALKABLE,
      });
    }
  }

  if (rawPolys.length === 0) {
    return createNavMesh();
  }

  const tileBounds: [number, number, number, number, number, number] = [
    minX,
    0,
    minZ,
    maxX,
    0.2,
    maxZ,
  ];
  const { polys } = polygonsToNavMeshTilePolys(rawPolys, vertices, 0, tileBounds);
  const { detailMeshes, detailVertices, detailTriangles } = polysToTileDetailMesh(polys);

  const tile = buildTile({
    bounds: tileBounds,
    vertices,
    polys,
    detailMeshes,
    detailVertices,
    detailTriangles,
    tileX: 0,
    tileY: 0,
    tileLayer: 0,
    cellSize: 0.1,
    cellHeight: 0.05,
    walkableHeight: 1.8,
    walkableRadius: padding,
    walkableClimb: 0.05,
  });

  const navMesh = createNavMesh();
  navMesh.origin = [minX, 0, minZ];
  navMesh.tileWidth = Math.max(1, maxX - minX);
  navMesh.tileHeight = Math.max(1, maxZ - minZ);
  addTile(navMesh, tile);
  return navMesh;
}

/**
 * Creates a `navcat` QueryFilter enforcing locked-door area/flag exclusion and
 * per-door lock-set overrides on off-mesh connections.
 */
export function createStageQueryFilter(
  lockedDoorIds?: ReadonlySet<string>,
  offMeshIdToDoorId?: ReadonlyMap<number, string>,
): QueryFilter {
  return {
    passFilter(nodeRef, navMesh): boolean {
      const node = getNodeByRef(navMesh, nodeRef);
      if (!node.allocated) return false;
      if ((node.flags & NAV_FLAG_DOOR_LOCKED) !== 0 || node.area === NAV_AREA_DOOR_LOCKED) {
        return false;
      }
      if (node.type === NodeType.OFFMESH && lockedDoorIds && offMeshIdToDoorId) {
        const doorId = offMeshIdToDoorId.get(node.offMeshConnectionId);
        if (doorId !== undefined && lockedDoorIds.has(doorId)) {
          return false;
        }
      }
      return node.flags !== 0;
    },
    getCost(pa, pb): number {
      return Math.hypot(pb[0] - pa[0], pb[1] - pa[1], pb[2] - pa[2]);
    },
  };
}

function toStageVec3(v: readonly [number, number, number]): StageVec3 {
  return { x: v[0], y: v[1], z: v[2] };
}

function toNavTuple(v: StageVec3): [number, number, number] {
  return [v.x, v.y, v.z];
}

export class RoomNavController {
  readonly navMesh: NavMesh;
  private readonly doorIdToOffMeshId = new Map<string, number>();
  private readonly offMeshIdToDoorId = new Map<number, string>();
  private readonly lockedDoorIds = new Set<string>();
  private readonly queryFilter: QueryFilter;

  private constructor(
    navMesh: NavMesh,
    portals: readonly StageNavPortal[] = [],
    lockedDoorIds?: Iterable<string>,
  ) {
    this.navMesh = navMesh;
    if (lockedDoorIds) {
      for (const id of lockedDoorIds) {
        this.lockedDoorIds.add(id);
      }
    }
    this.queryFilter = createStageQueryFilter(this.lockedDoorIds, this.offMeshIdToDoorId);
    for (const portal of portals) {
      this.registerPortal(portal);
    }
  }

  static fromBakedNavMesh(
    baked: NavMesh | string,
    portals: readonly StageNavPortal[] = [],
    lockedDoorIds?: Iterable<string>,
  ): RoomNavController {
    return new RoomNavController(parseBakedNavMesh(baked), portals, lockedDoorIds);
  }

  static fromDescriptor(
    bounds: StageWalkBounds,
    obstacles: readonly StageSceneObstacle[],
    portals: readonly StageNavPortal[] = [],
    lockedDoorIds?: Iterable<string>,
    padding = DEFAULT_WALK_PADDING,
  ): RoomNavController {
    return new RoomNavController(
      buildNavMeshFromDescriptor(bounds, obstacles, padding),
      portals,
      lockedDoorIds,
    );
  }

  static composeRooms(
    rooms: readonly ComposedRoomInput[],
    portals: readonly StageNavPortal[],
    lockedDoorIds?: Iterable<string>,
  ): RoomNavController {
    const globalNavMesh = createNavMesh();
    const pendingParams: NavMeshTileParams[] = [];
    let globalMinX = Infinity;
    let globalMinY = Infinity;
    let globalMinZ = Infinity;
    let globalMaxX = -Infinity;
    let globalMaxY = -Infinity;
    let globalMaxZ = -Infinity;
    let nextTileLayer = 0;

    for (const room of rooms) {
      const parsed = parseBakedNavMesh(room.navMesh);
      const ox = room.offset?.x ?? 0;
      const oy = room.offset?.y ?? 0;
      const oz = room.offset?.z ?? 0;
      const roomTiles = Object.values(parsed.tiles);

      for (const srcTile of roomTiles) {
        const shiftedVertices: number[] = new Array<number>(srcTile.vertices.length);
        for (let i = 0; i < srcTile.vertices.length; i += 3) {
          shiftedVertices[i] = (srcTile.vertices[i] ?? 0) + ox;
          shiftedVertices[i + 1] = (srcTile.vertices[i + 1] ?? 0) + oy;
          shiftedVertices[i + 2] = (srcTile.vertices[i + 2] ?? 0) + oz;
        }

        const shiftedDetailVertices: number[] = new Array<number>(srcTile.detailVertices.length);
        for (let i = 0; i < srcTile.detailVertices.length; i += 3) {
          shiftedDetailVertices[i] = (srcTile.detailVertices[i] ?? 0) + ox;
          shiftedDetailVertices[i + 1] = (srcTile.detailVertices[i + 1] ?? 0) + oy;
          shiftedDetailVertices[i + 2] = (srcTile.detailVertices[i + 2] ?? 0) + oz;
        }

        const shiftedBounds: [number, number, number, number, number, number] = [
          srcTile.bounds[0] + ox,
          srcTile.bounds[1] + oy,
          srcTile.bounds[2] + oz,
          srcTile.bounds[3] + ox,
          srcTile.bounds[4] + oy,
          srcTile.bounds[5] + oz,
        ];
        globalMinX = Math.min(globalMinX, shiftedBounds[0]);
        globalMinY = Math.min(globalMinY, shiftedBounds[1]);
        globalMinZ = Math.min(globalMinZ, shiftedBounds[2]);
        globalMaxX = Math.max(globalMaxX, shiftedBounds[3]);
        globalMaxY = Math.max(globalMaxY, shiftedBounds[4]);
        globalMaxZ = Math.max(globalMaxZ, shiftedBounds[5]);

        const polys = srcTile.polys.map((p) => ({
          vertices: [...p.vertices],
          neis: [...p.neis],
          flags: p.flags,
          area: p.area,
        }));
        const detailMeshes = srcTile.detailMeshes.map((dm) => ({ ...dm }));

        pendingParams.push({
          tileX: 0,
          tileY: 0,
          tileLayer: nextTileLayer,
          bounds: shiftedBounds,
          vertices: shiftedVertices,
          detailMeshes,
          detailVertices: shiftedDetailVertices,
          detailTriangles: [...srcTile.detailTriangles],
          polys,
          cellSize: srcTile.cellSize,
          cellHeight: srcTile.cellHeight,
          walkableHeight: srcTile.walkableHeight,
          walkableRadius: srcTile.walkableRadius,
          walkableClimb: srcTile.walkableClimb,
        });
        nextTileLayer += 1;
      }
    }

    if (pendingParams.length > 0 && Number.isFinite(globalMinX)) {
      globalNavMesh.origin = [globalMinX - 10, globalMinY, globalMinZ - 10];
      globalNavMesh.tileWidth = Math.max(1, globalMaxX - globalMinX + 20);
      globalNavMesh.tileHeight = Math.max(1, globalMaxZ - globalMinZ + 20);
      for (const params of pendingParams) {
        addTile(globalNavMesh, buildTile(params));
      }
    }

    return new RoomNavController(globalNavMesh, portals, lockedDoorIds);
  }

  registerPortal(portal: StageNavPortal): number {
    const locked = portal.locked === true || this.lockedDoorIds.has(portal.doorId);
    if (portal.locked === true) {
      this.lockedDoorIds.add(portal.doorId);
    }
    const flags = locked ? NAV_FLAG_DOOR_LOCKED : NAV_FLAG_DOOR_OPEN;
    const area = locked ? NAV_AREA_DOOR_LOCKED : NAV_AREA_DOOR_OPEN;

    const id = addOffMeshConnection(this.navMesh, {
      start: toNavTuple(portal.start),
      end: toNavTuple(portal.end),
      radius: portal.radius ?? 0.5,
      direction:
        portal.traversal === 'bidirectional'
          ? OffMeshConnectionDirection.BIDIRECTIONAL
          : OffMeshConnectionDirection.START_TO_END,
      flags,
      area,
    });

    this.doorIdToOffMeshId.set(portal.doorId, id);
    this.offMeshIdToDoorId.set(id, portal.doorId);
    this.syncOffMeshLockState(id, locked);
    return id;
  }

  private syncOffMeshLockState(offMeshId: number, locked: boolean): void {
    const flags = locked ? NAV_FLAG_DOOR_LOCKED : NAV_FLAG_DOOR_OPEN;
    const area = locked ? NAV_AREA_DOOR_LOCKED : NAV_AREA_DOOR_OPEN;
    const conn = this.navMesh.offMeshConnections[String(offMeshId)];
    if (conn) {
      conn.flags = flags;
      conn.area = area;
    }
    const attachment = this.navMesh.offMeshConnectionAttachments[String(offMeshId)];
    if (attachment && isValidNodeRef(this.navMesh, attachment.offMeshNode)) {
      const node = getNodeByRef(this.navMesh, attachment.offMeshNode);
      node.flags = flags;
      node.area = area;
    }
  }

  setDoorLocked(doorId: string, locked: boolean): void {
    if (locked) {
      this.lockedDoorIds.add(doorId);
    } else {
      this.lockedDoorIds.delete(doorId);
    }
    const offMeshId = this.doorIdToOffMeshId.get(doorId);
    if (offMeshId !== undefined) {
      this.syncOffMeshLockState(offMeshId, locked);
    }
  }

  setLockedDoorIds(ids: Iterable<string>): void {
    this.lockedDoorIds.clear();
    for (const id of ids) {
      this.lockedDoorIds.add(id);
    }
    for (const [doorId, offMeshId] of this.doorIdToOffMeshId) {
      this.syncOffMeshLockState(offMeshId, this.lockedDoorIds.has(doorId));
    }
  }

  isDoorLocked(doorId: string): boolean {
    return this.lockedDoorIds.has(doorId);
  }

  findNearestWalkable(
    point: StageVec3,
    maxRadius = 0.5,
  ): { readonly position: StageVec3; readonly nodeRef: NodeRef } | null {
    const halfExtents: [number, number, number] = [maxRadius, 2.0, maxRadius];
    const nearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(point),
      halfExtents,
      this.queryFilter,
    );
    if (!nearest.success) {
      return null;
    }
    const dx = nearest.position[0] - point.x;
    const dz = nearest.position[2] - point.z;
    if (Math.hypot(dx, dz) > maxRadius + 1e-4) {
      return null;
    }
    return {
      position: toStageVec3(nearest.position),
      nodeRef: nearest.nodeRef,
    };
  }

  // coqui-house-3d: snapPointToWalkable. The navmesh already includes avatar
  // clearance. Pick just one goal, then let strict findPath decide connectivity.
  snapWalkGoal(point: StageVec3, bounds: StageWalkBounds): StageVec3 | null {
    const x = Math.max(bounds.minX, Math.min(bounds.maxX, point.x));
    const z = Math.max(bounds.minZ, Math.min(bounds.maxZ, point.z));
    const outside = Math.hypot(x - point.x, z - point.z);
    if (!Number.isFinite(outside) || outside > WALK_GOAL_RADIUS) return null;
    if (this.isPointWalkable(point)) return point;
    return this.findNearestWalkable({ x, y: point.y, z }, WALK_GOAL_RADIUS)?.position ?? null;
  }

  isPointWalkable(point: StageVec3, horizontalTolerance = NAV_POINT_TOLERANCE): boolean {
    const searchRadius = Math.max(0.05, horizontalTolerance);
    const nearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(point),
      [searchRadius, 2.0, searchRadius],
      this.queryFilter,
    );
    if (!nearest.success) {
      return false;
    }
    const dx = nearest.position[0] - point.x;
    const dz = nearest.position[2] - point.z;
    return Math.hypot(dx, dz) <= horizontalTolerance + 1e-6;
  }

  findPath(start: StageVec3, goal: StageVec3): NavPathResult {
    const startNearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(start),
      STRICT_HALF_EXTENTS,
      this.queryFilter,
    );
    if (
      !startNearest.success ||
      Math.hypot(startNearest.position[0] - start.x, startNearest.position[2] - start.z) >
        NAV_POINT_TOLERANCE
    ) {
      return { reachable: false, points: [], waypoints: [] };
    }

    const goalNearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(goal),
      STRICT_HALF_EXTENTS,
      this.queryFilter,
    );
    if (
      !goalNearest.success ||
      Math.hypot(goalNearest.position[0] - goal.x, goalNearest.position[2] - goal.z) >
        NAV_POINT_TOLERANCE
    ) {
      return { reachable: false, points: [], waypoints: [] };
    }

    const res = navcatFindPath(
      this.navMesh,
      toNavTuple(start),
      toNavTuple(goal),
      DEFAULT_HALF_EXTENTS,
      this.queryFilter,
    );

    if (
      !res.success ||
      (res.flags & FindPathResultFlags.COMPLETE_PATH) === 0 ||
      res.path.length === 0
    ) {
      return { reachable: false, points: [], waypoints: [] };
    }

    const lastPt = res.path[res.path.length - 1];
    if (!lastPt) {
      return { reachable: false, points: [], waypoints: [] };
    }
    const goalDist = Math.hypot(lastPt.position[0] - goal.x, lastPt.position[2] - goal.z);
    if (goalDist > 0.08) {
      return { reachable: false, points: [], waypoints: [] };
    }

    const sliced = res.path.length > 1 ? res.path.slice(1) : res.path;
    const waypoints: NavWaypoint[] = sliced.map((sp) => {
      const isOffMesh = (sp.flags & StraightPathPointFlags.OFFMESH) !== 0;
      let doorId: string | null = null;
      if (isOffMesh && sp.nodeRef !== null && isValidNodeRef(this.navMesh, sp.nodeRef)) {
        const node = getNodeByRef(this.navMesh, sp.nodeRef);
        doorId = this.offMeshIdToDoorId.get(node.offMeshConnectionId) ?? null;
      }
      return {
        position: toStageVec3(sp.position),
        nodeRef: sp.nodeRef,
        isOffMesh,
        doorId,
      };
    });

    const points = waypoints.map((wp) => wp.position);
    return { reachable: true, points, waypoints };
  }

  moveAlongSurface(
    startNodeRef: NodeRef | null,
    startPos: StageVec3,
    desiredPos: StageVec3,
  ): NavMoveResult {
    let resolvedRef: NodeRef | null =
      startNodeRef !== null && isValidNodeRef(this.navMesh, startNodeRef) ? startNodeRef : null;
    if (resolvedRef === null || !this.queryFilter.passFilter(resolvedRef, this.navMesh)) {
      const nearest = findNearestPoly(
        createFindNearestPolyResult(),
        this.navMesh,
        toNavTuple(startPos),
        DEFAULT_HALF_EXTENTS,
        this.queryFilter,
      );
      if (!nearest.success) {
        return {
          success: false,
          position: startPos,
          nodeRef: null,
          visited: [],
          clipped: true,
        };
      }
      resolvedRef = nearest.nodeRef;
    }

    const move = navcatMoveAlongSurface(
      this.navMesh,
      resolvedRef,
      toNavTuple(startPos),
      toNavTuple(desiredPos),
      this.queryFilter,
    );

    if (!move.success) {
      return {
        success: false,
        position: startPos,
        nodeRef: resolvedRef,
        visited: move.visited,
        clipped: true,
      };
    }

    const clipped =
      Math.hypot(move.position[0] - desiredPos.x, move.position[2] - desiredPos.z) > 1e-4;

    return {
      success: true,
      position: toStageVec3(move.position),
      nodeRef: move.nodeRef,
      visited: move.visited,
      clipped,
    };
  }

  hasClearSurfaceLine(start: StageVec3, end: StageVec3): boolean {
    const startNearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(start),
      STRICT_HALF_EXTENTS,
      this.queryFilter,
    );
    if (
      !startNearest.success ||
      Math.hypot(startNearest.position[0] - start.x, startNearest.position[2] - start.z) >
        NAV_POINT_TOLERANCE
    ) {
      return false;
    }

    const endNearest = findNearestPoly(
      createFindNearestPolyResult(),
      this.navMesh,
      toNavTuple(end),
      STRICT_HALF_EXTENTS,
      this.queryFilter,
    );
    if (
      !endNearest.success ||
      Math.hypot(endNearest.position[0] - end.x, endNearest.position[2] - end.z) >
        NAV_POINT_TOLERANCE
    ) {
      return false;
    }

    const hit = navcatRaycast(
      this.navMesh,
      startNearest.nodeRef,
      toNavTuple(start),
      toNavTuple(end),
      this.queryFilter,
    );
    return hit.t >= 1 || hit.t === Number.MAX_VALUE;
  }
}
