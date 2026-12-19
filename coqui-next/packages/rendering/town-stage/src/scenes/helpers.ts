import type { TownPoint } from '@coqui/contracts';
import type {
  FloorSpaceMapping,
  SceneNpcAnchor,
  SceneOverlayBinding,
  SceneSignAnchor,
  SceneSpot,
  Vec3,
  WorldBox3,
} from './types.ts';

export function vec3(x: number, y: number, z: number): Vec3 {
  return { x, y, z };
}

export function box3(
  minX: number,
  minY: number,
  minZ: number,
  maxX: number,
  maxY: number,
  maxZ: number,
): WorldBox3 {
  return { minX, minY, minZ, maxX, maxY, maxZ };
}

export function box3FromCenter(
  cx: number,
  floorY: number,
  cz: number,
  width: number,
  height: number,
  depth: number,
): WorldBox3 {
  const hw = width * 0.5;
  const hd = depth * 0.5;
  return {
    minX: cx - hw,
    minY: floorY,
    minZ: cz - hd,
    maxX: cx + hw,
    maxY: floorY + height,
    maxZ: cz + hd,
  };
}

export function layoutPointToWorld(
  floorSpace: FloorSpaceMapping,
  point: TownPoint,
  y = 0,
): Vec3 {
  const world = layoutPointToWorldUnclamped(floorSpace, point, y);
  return {
    x: Math.max(floorSpace.minWx, Math.min(world.x, floorSpace.maxWx)),
    y,
    z: Math.max(floorSpace.minWz, Math.min(world.z, floorSpace.maxWz)),
  };
}

// Walk requests need the original distance from the room before any clamping.
export function layoutPointToWorldUnclamped(
  floorSpace: FloorSpaceMapping,
  point: TownPoint,
  y = 0,
): Vec3 {
  const spanLx = Math.max(1e-6, floorSpace.maxLx - floorSpace.minLx);
  const spanLy = Math.max(1e-6, floorSpace.maxLy - floorSpace.minLy);
  const tx = (point.x - floorSpace.minLx) / spanLx;
  const tz = (point.y - floorSpace.minLy) / spanLy;
  return {
    x: floorSpace.minWx + tx * (floorSpace.maxWx - floorSpace.minWx),
    y,
    z: floorSpace.minWz + tz * (floorSpace.maxWz - floorSpace.minWz),
  };
}

export function worldPointToLayout(
  floorSpace: FloorSpaceMapping,
  point: Pick<Vec3, 'x' | 'z'>,
): TownPoint {
  const spanWx = Math.max(1e-6, floorSpace.maxWx - floorSpace.minWx);
  const spanWz = Math.max(1e-6, floorSpace.maxWz - floorSpace.minWz);
  const tx = (point.x - floorSpace.minWx) / spanWx;
  const ty = (point.z - floorSpace.minWz) / spanWz;
  return {
    x: floorSpace.minLx + tx * (floorSpace.maxLx - floorSpace.minLx),
    y: floorSpace.minLy + ty * (floorSpace.maxLy - floorSpace.minLy),
  };
}

export function canonicalFloorSpace(
  sizeW: number,
  sizeH: number,
  halfW: number,
  halfD: number,
  boundsPx: {
    readonly minLx: number;
    readonly maxLx: number;
    readonly minLy: number;
    readonly maxLy: number;
  } = { minLx: 20, maxLx: 196, minLy: 194, maxLy: 368 },
): FloorSpaceMapping {
  const sx = sizeW / 216;
  const sy = sizeH / 384;
  return {
    minLx: boundsPx.minLx * sx,
    maxLx: boundsPx.maxLx * sx,
    minLy: boundsPx.minLy * sy,
    maxLy: boundsPx.maxLy * sy,
    minWx: -halfW,
    maxWx: halfW,
    minWz: -halfD,
    maxWz: halfD,
  };
}

export function makeSpot(
  id: string,
  floorSpace: FloorSpaceMapping,
  position: Vec3,
  layoutPoint?: TownPoint,
): SceneSpot {
  return {
    id,
    position,
    layoutPoint: layoutPoint ?? worldPointToLayout(floorSpace, position),
  };
}

export function makeSpotsRecord(
  spots: readonly SceneSpot[],
): Readonly<Record<string, SceneSpot>> {
  const out: Record<string, SceneSpot> = {};
  for (const spot of spots) {
    out[spot.id] = spot;
  }
  return out;
}

export function makeSignAnchor(
  id: string,
  textKey: string,
  position: Vec3,
  layoutRect: { readonly x: number; readonly y: number; readonly w: number; readonly h: number },
): SceneSignAnchor {
  return { id, textKey, position, layoutRect };
}

export function makeOverlayBinding(
  id: string,
  kind: string,
  stateFlag: string,
  position: Vec3,
): SceneOverlayBinding {
  return { id, kind, stateFlag, position };
}

export function makeNpcAnchor(input: SceneNpcAnchor): SceneNpcAnchor {
  return input;
}
