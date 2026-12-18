import type { TownPoint, TownStageSnapshot } from '@coqui/contracts';
import { getTownScene, type TownSceneDescriptor } from '@coqui/town-scenes';
import { bindingAnchorProp, familyHouseBindingTargets } from './family-house-targets.ts';
import { PLAYER_ACTOR_ID } from './stage-snapshot.ts';

/** Slack, in metres, around a bound prop's footprint that still counts as a tap on it. */
export const BOUND_PROP_TAP_MARGIN = 0.25;

/** Metres past the floor's edge a bound-prop tap may still land (see `boundPropAtPoint`). */
const FLOOR_EDGE_SLACK = 0.5;

/**
 * How far, in metres of floor per metre of prop height, the stage's floor-plane pick lands behind
 * an asked-for prop when the learner taps its visible body. The pick is the camera ray cut with
 * the floor, so a tap at height h on the prop lands about h * cot(camera depression) further from
 * the camera than the prop's base. Measured on the authored `family_house_front` scene with the
 * spawn follow camera (393x852 and 1280x800) at the prop's top edge, the worst case needed
 * 1.29 (big planter, 1280x800; 1.04 on the 393x852 phone; 0.21 at half height). 1.35 keeps a
 * margin over that worst case. See `test/porch-screen-taps.test.ts`.
 */
export const BOUND_PROP_TAP_BODY_REACH = 1.35;

type FloorSpace = TownSceneDescriptor['floorSpace'];

/**
 * Layout to world WITHOUT clamping (the scene package's `layoutPointToWorld` clamps to the floor
 * edges, which would pull a pick far off the playable floor onto the edge and onto a prop).
 */
function unclampedWorld(floor: FloorSpace, point: TownPoint): { readonly x: number; readonly z: number } {
  const tx = (point.x - floor.minLx) / Math.max(1e-6, floor.maxLx - floor.minLx);
  const tz = (point.y - floor.minLy) / Math.max(1e-6, floor.maxLy - floor.minLy);
  return {
    x: floor.minWx + tx * (floor.maxWx - floor.minWx),
    z: floor.minWz + tz * (floor.maxWz - floor.minWz),
  };
}

interface Candidate {
  readonly stageId: string;
  readonly gap: number;
}

function distanceToSegment(
  px: number,
  pz: number,
  ax: number,
  az: number,
  bx: number,
  bz: number,
): number {
  const dx = bx - ax;
  const dz = bz - az;
  const lengthSq = dx * dx + dz * dz;
  const t = lengthSq === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (pz - az) * dz) / lengthSq));
  return Math.hypot(px - (ax + t * dx), pz - (az + t * dz));
}

/**
 * Interim until the porch props are interactive in the scene: the stage then reports a floor point
 * for a tap on them. Returns the stage id of the bound prop that point belongs to, so the tap acts
 * on the target instead of walking. Interactive anchors are never handled here (the stage picks
 * them itself).
 *
 * A prop that is not asked for keeps the tight footprint circle (half extent + margin). The prop
 * that IS asked for (highlighted) also owns the floor behind it: the floor point of a tap on its
 * visible body lies up to `BOUND_PROP_TAP_BODY_REACH * height` further away from the camera, along
 * the camera's ground direction, so its area is a capsule from the footprint centre along that
 * line. When several props match, the one whose area the point is nearest to wins.
 */
export function boundPropAtPoint(snapshot: TownStageSnapshot, point: TownPoint): string | null {
  const scene = snapshot.roomId !== null ? getTownScene(snapshot.roomId) : null;
  if (scene === null) return null;
  const floor = scene.floorSpace;
  const world = unclampedWorld(floor, point);
  // A tap off the room's floor never counts. The props at the floor's edge are the exception for
  // the little the tap on their body can land past it (the small planters' tops land up to ~0.1 m
  // outside), so the floor is allowed `FLOOR_EDGE_SLACK` more on every side.
  if (
    world.x < floor.minWx - FLOOR_EDGE_SLACK ||
    world.x > floor.maxWx + FLOOR_EDGE_SLACK ||
    world.z < floor.minWz - FLOOR_EDGE_SLACK ||
    world.z > floor.maxWz + FLOOR_EDGE_SLACK
  ) {
    return null;
  }
  // The follow camera sits straight behind the player (its x follows the player's x, it looks
  // along -z), so the floor point of a tap on a prop's body lies along the line from the camera
  // through the prop: radially away from the camera's ground position.
  const player = snapshot.actors.find((actor) => actor.id === PLAYER_ACTOR_ID);
  const playerWorld = player === undefined ? null : unclampedWorld(floor, player.position);
  const cameraX = playerWorld?.x ?? scene.camera.position.x;
  const cameraZ = scene.camera.position.z;
  let best: Candidate | null = null;
  for (const binding of familyHouseBindingTargets(snapshot.roomId)) {
    const anchor = bindingAnchorProp(snapshot.roomId, binding);
    if (anchor === undefined || anchor.interactive) continue;
    const stageId = anchor.touchAreaId ?? anchor.id;
    const item = snapshot.items.find((entry) => entry.id === stageId);
    if (item === undefined || item.state === 'hidden') continue;
    const { bounds3d } = anchor;
    const reach =
      Math.max(bounds3d.maxX - bounds3d.minX, bounds3d.maxZ - bounds3d.minZ) / 2 +
      BOUND_PROP_TAP_MARGIN;
    const behind =
      item.state === 'highlighted'
        ? BOUND_PROP_TAP_BODY_REACH * Math.max(0, bounds3d.maxY - bounds3d.minY)
        : 0;
    const radialX = anchor.position.x - cameraX;
    const radialZ = anchor.position.z - cameraZ;
    const radialLength = Math.hypot(radialX, radialZ) || 1;
    const gap = distanceToSegment(
      world.x,
      world.z,
      anchor.position.x,
      anchor.position.z,
      anchor.position.x + (radialX / radialLength) * behind,
      anchor.position.z + (radialZ / radialLength) * behind,
    );
    if (gap <= reach && (best === null || gap < best.gap)) best = { stageId, gap };
  }
  return best?.stageId ?? null;
}
