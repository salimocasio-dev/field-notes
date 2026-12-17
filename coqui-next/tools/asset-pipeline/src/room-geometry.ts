import RBush from "rbush";
import { at, expect } from "./io.ts";

export type PlanePoint = [x: number, z: number];
export type RoomPosition = [x: number, y: number, z: number];

interface Circle {
  center: PlanePoint;
  radius: number;
}

export type Footprint = { source: string } & (
  | { kind: "circle"; circle: Circle }
  | { kind: "polygon"; polygon: PlanePoint[] }
);

const epsilon = 1e-10;

export function roundCoordinate(value: number): number {
  return Number(value.toFixed(6)) + 0;
}

export function cross(a: PlanePoint, b: PlanePoint, c: PlanePoint): number {
  return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
}

function edges(points: PlanePoint[]): [PlanePoint, PlanePoint][] {
  return points.map((point, index) => [point, at(points, (index + 1) % points.length, "polygon vertex")]);
}

function onSegment(a: PlanePoint, b: PlanePoint, point: PlanePoint): boolean {
  return Math.abs(cross(a, b, point)) <= epsilon &&
    point[0] >= Math.min(a[0], b[0]) && point[0] <= Math.max(a[0], b[0]) &&
    point[1] >= Math.min(a[1], b[1]) && point[1] <= Math.max(a[1], b[1]);
}

function intersects([a, b]: [PlanePoint, PlanePoint], [c, d]: [PlanePoint, PlanePoint]): boolean {
  const abC = cross(a, b, c);
  const abD = cross(a, b, d);
  const cdA = cross(c, d, a);
  const cdB = cross(c, d, b);
  if (abC * abD < 0 && cdA * cdB < 0) return true;
  return onSegment(a, b, c) || onSegment(a, b, d) || onSegment(c, d, a) || onSegment(c, d, b);
}

export function canonicalPolygon(polygon: PlanePoint[], source: string): PlanePoint[] {
  const error = (reason: string) => `${source}.polygon: ${reason}`;
  const points: PlanePoint[] = polygon.map(([x, z]) => [roundCoordinate(x), roundCoordinate(z)]);
  const segments = edges(points);
  for (const [i, first] of segments.entries()) {
    expect(first[0][0] !== first[1][0] || first[0][1] !== first[1][1], error("repeated adjacent vertex"));
    for (let j = i + 2; j < segments.length; j += 1) {
      if (i === 0 && j === segments.length - 1) continue;
      expect(!intersects(first, at(segments, j, "polygon edge")), error("self-crossing polygon"));
    }
  }

  const corners = points.filter((point, i) => {
    const previous = at(points, (i + points.length - 1) % points.length, "polygon vertex");
    const next = at(points, (i + 1) % points.length, "polygon vertex");
    if (Math.abs(cross(previous, point, next)) > epsilon) return true;
    const dot = (previous[0] - point[0]) * (next[0] - point[0]) +
      (previous[1] - point[1]) * (next[1] - point[1]);
    expect(dot < 0, error("backtracking polygon edge"));
    return false;
  });
  const origin = at(points, 0, "polygon vertex");
  const area = edges(corners).reduce((sum, [a, b]) => sum + cross(origin, a, b), 0);
  expect(corners.length >= 3 && Math.abs(area) > epsilon, error("degenerate polygon"));
  if (area < 0) corners.reverse();

  let start = 0;
  for (const [index, [x, z]] of corners.entries()) {
    const [firstX, firstZ] = at(corners, start, "polygon corner");
    if (x < firstX || (x === firstX && z < firstZ)) start = index;
  }
  return [...corners.slice(start), ...corners.slice(0, start)];
}

function containsPoint(polygon: PlanePoint[], point: PlanePoint): boolean {
  const [x, z] = point;
  let inside = false;
  for (const [a, b] of edges(polygon)) {
    if (onSegment(a, b, point)) return true;
    if ((a[1] > z) === (b[1] > z)) continue;
    if (x < a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1])) inside = !inside;
  }
  return inside;
}

function circleHitsPolygon({ center, radius }: Circle, polygon: PlanePoint[]): boolean {
  if (containsPoint(polygon, center)) return true;
  return edges(polygon).some(([a, b]) => {
    const dx = b[0] - a[0];
    const dz = b[1] - a[1];
    const along = ((center[0] - a[0]) * dx + (center[1] - a[1]) * dz) / (dx * dx + dz * dz);
    const t = Math.max(0, Math.min(1, along));
    return Math.hypot(center[0] - (a[0] + t * dx), center[1] - (a[1] + t * dz)) <= radius + epsilon;
  });
}

function intersectsFootprints(a: Footprint, b: Footprint): boolean {
  if (a.kind === "circle" && b.kind === "circle") {
    const { center: [ax, az], radius: ar } = a.circle;
    const { center: [bx, bz], radius: br } = b.circle;
    return Math.hypot(ax - bx, az - bz) <= ar + br + epsilon;
  }
  if (a.kind === "polygon" && b.kind === "polygon") {
    if (containsPoint(a.polygon, at(b.polygon, 0, "polygon vertex")) ||
        containsPoint(b.polygon, at(a.polygon, 0, "polygon vertex"))) return true;
    const bEdges = edges(b.polygon);
    return edges(a.polygon).some((edge) => bEdges.some((other) => intersects(edge, other)));
  }
  if (a.kind === "circle" && b.kind === "polygon") return circleHitsPolygon(a.circle, b.polygon);
  return b.kind === "circle" && a.kind === "polygon" && circleHitsPolygon(b.circle, a.polygon);
}

export function polygonBounds(points: PlanePoint[]) {
  return {
    minX: Math.min(...points.map(([x]) => x)),
    minY: Math.min(...points.map(([, z]) => z)),
    maxX: Math.max(...points.map(([x]) => x)),
    maxY: Math.max(...points.map(([, z]) => z)),
  };
}

function footprintBounds(shape: Footprint) {
  if (shape.kind === "polygon") return polygonBounds(shape.polygon);
  const { center: [x, z], radius } = shape.circle;
  return { minX: x - radius, minY: z - radius, maxX: x + radius, maxY: z + radius };
}

export function checkClearances(footprints: readonly Footprint[]): void {
  const index = new RBush<Footprint & ReturnType<typeof footprintBounds>>();
  for (const shape of footprints) {
    const entry = { ...shape, ...footprintBounds(shape) };
    const conflict = index.search(entry).find((candidate) => intersectsFootprints(shape, candidate));
    expect(!conflict, `${shape.source}: clearance overlaps ${conflict?.source ?? ""}`);
    index.insert(entry);
  }
}
