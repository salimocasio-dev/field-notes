import {
  BuildContextLogType, DEFAULT_QUERY_FILTER, createFindNearestPolyResult, findNearestPoly,
} from "navcat";
import type { NavMesh } from "navcat";
import { generateSoloNavMesh } from "navcat/blocks";
import { ShapeUtils, Vector2 } from "three";
import { at, expect } from "./io.ts";
import { checkClearances, cross } from "./room-geometry.ts";
import type { Footprint, PlanePoint } from "./room-geometry.ts";
import type { RoomDefinition } from "./room-input.ts";

const cellSize = 0.1;
const cellHeight = 0.05;
const blockerHeight = 0.2;

// Cover the entire circular footprint, including between neighbouring vertices.
function circumscribedPolygon([x, z]: PlanePoint, radius: number): PlanePoint[] {
  const sides = 24;
  const outerRadius = radius / Math.cos(Math.PI / sides);
  return Array.from({ length: sides }, (_, index) => {
    const angle = 2 * Math.PI * index / sides;
    return [x + outerRadius * Math.cos(angle), z + outerRadius * Math.sin(angle)];
  });
}

export function bakeRoomNavMesh(room: RoomDefinition): NavMesh {
  const source = `${room.filename}: room ${room.roomId}`;
  const positions: number[] = [];
  const indices: number[] = [];
  const footprints: Footprint[] = [];
  let minX = Infinity;
  let minZ = Infinity;
  let maxX = -Infinity;
  let maxZ = -Infinity;

  function addSurface(polygon: PlanePoint[], location: string, walkable: boolean): void {
    const base = positions.length / 3;
    for (const [x, z] of polygon) {
      positions.push(x, walkable ? 0 : blockerHeight, z);
      minX = Math.min(minX, x);
      minZ = Math.min(minZ, z);
      maxX = Math.max(maxX, x);
      maxZ = Math.max(maxZ, z);
    }
    const triangles = ShapeUtils.triangulateShape(polygon.map(([x, z]) => new Vector2(x, z)), []);
    expect(triangles.length > 0, `${location}: could not triangulate navmesh input`);
    for (const triangle of triangles) {
      const a = at(triangle, 0, "triangle index");
      const b = at(triangle, 1, "triangle index");
      const c = at(triangle, 2, "triangle index");
      const clockwise = cross(at(polygon, a, "triangle vertex"), at(polygon, b, "triangle vertex"),
        at(polygon, c, "triangle vertex")) < 0;
      // In XZ a clockwise triangle faces +Y. A downward-facing cap cuts out
      // the floor below it through navcat's low-clearance filter.
      if (clockwise === walkable) indices.push(base + a, base + b, base + c);
      else indices.push(base + a, base + c, base + b);
    }
  }

  for (const { value, location } of room.nodes) {
    switch (value.role) {
      case "walkable_floor":
        addSurface(value.polygon, location, true);
        break;
      case "obstacle":
        footprints.push({ kind: "polygon", source: `${location} (${value.entityId})`, polygon: value.polygon });
        addSurface(value.polygon, location, false);
        break;
      case "spawn":
      case "door":
      case "prop": {
        const [x, , z] = value.position;
        const circle = { center: [x, z] satisfies PlanePoint, radius: value.interactRadius };
        footprints.push({ kind: "circle", source: `${location} (${value.entityId})`, circle });
        if (value.role === "prop") addSurface(circumscribedPolygon(circle.center, circle.radius), location, false);
        break;
      }
      case "npc_anchor":
      case "camera_zone":
        break;
    }
  }
  checkClearances(footprints);
  const width = Math.round((maxX - minX) / cellSize);
  const depth = Math.round((maxZ - minZ) / cellSize);
  expect(width >= 1 && depth >= 1 && width <= 512 && depth <= 512 && width * depth <= 131072,
    `${source}: navmesh grid ${String(width)} × ${String(depth)} exceeds supported dimensions (1–512 per axis, 131072 cells)`);

  const { navMesh, intermediates } = generateSoloNavMesh({ positions, indices }, {
    cellSize, cellHeight,
    walkableRadiusVoxels: 2, walkableRadiusWorld: 2 * cellSize,
    walkableClimbVoxels: 1, walkableClimbWorld: cellHeight,
    walkableHeightVoxels: 36, walkableHeightWorld: 36 * cellHeight,
    walkableSlopeAngleDegrees: 45,
    borderSize: 0,
    minRegionArea: 8, mergeRegionArea: 20,
    maxSimplificationError: 0.5, maxEdgeLength: 32,
    maxVerticesPerPoly: 6,
    detailSampleDistance: 0.5, detailSampleMaxError: cellHeight,
  });
  const warnings = intermediates.buildContext.logs.filter(({ type }) => type !== BuildContextLogType.INFO);
  expect(warnings.length === 0, `${source}: navcat bake failed: ${warnings.map(({ message }) => message).join("; ")}`);
  expect(Object.values(navMesh.tiles).some((tile) => tile.polys.length > 0), `${source}: navmesh has no walkable polygons`);
  for (const { value, location } of room.nodes) {
    if (value.role !== "spawn") continue;
    const [x, y, z] = value.position;
    const horizontalTolerance = 1e-6;
    const verticalTolerance = cellHeight + horizontalTolerance;
    const nearest = findNearestPoly(createFindNearestPolyResult(), navMesh, value.position,
      [horizontalTolerance, verticalTolerance, horizontalTolerance], DEFAULT_QUERY_FILTER);
    expect(nearest.success && Math.hypot(x - nearest.position[0], z - nearest.position[2]) <= horizontalTolerance &&
      Math.abs(y - nearest.position[1]) <= verticalTolerance,
    `${location}.position: spawn "${value.entityId}" is outside the baked navmesh`);
  }
  return navMesh;
}
