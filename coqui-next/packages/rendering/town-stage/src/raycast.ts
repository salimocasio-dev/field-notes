import type { TownPoint, TownStageTarget, TownStageViewport } from '@coqui/contracts';
import * as THREE from 'three';
import { installMeshBvhExtensions } from './bvh-raycast.ts';
import {
  getUserData,
  HITBOX_LAYER,
  type StageElevationZone,
  type StageFloorSpaceMapping,
  type StageScreenProjection,
  type StageVec3,
  type StageWalkBounds,
} from './types.ts';

export interface RaycastPickResult {
  readonly target: TownStageTarget;
  readonly worldPoint: StageVec3;
  readonly floorPoint: TownPoint;
}

const PLAYER_REACH = 2.35;

const TARGET_PRIORITY: Readonly<Record<'actor' | 'item' | 'doorway', number>> = {
  actor: 4,
  item: 3,
  doorway: 2,
};

export function worldPointToLayout(
  floorSpace: StageFloorSpaceMapping,
  point: Pick<StageVec3, 'x' | 'z'>,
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

export function layoutPointToWorld(
  floorSpace: StageFloorSpaceMapping,
  point: TownPoint,
  y = 0,
): StageVec3 {
  const world = layoutPointToWorldUnclamped(floorSpace, point, y);
  return {
    x: THREE.MathUtils.clamp(world.x, floorSpace.minWx, floorSpace.maxWx),
    y,
    z: THREE.MathUtils.clamp(world.z, floorSpace.minWz, floorSpace.maxWz),
  };
}

// Walk requests need the original distance from the room before any clamping.
export function layoutPointToWorldUnclamped(
  floorSpace: StageFloorSpaceMapping,
  point: TownPoint,
  y = 0,
): StageVec3 {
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

function isTargetRecord(value: unknown): value is TownStageTarget {
  if (typeof value !== 'object' || value === null) return false;
  const rec = value as Record<string, unknown>;
  const kind = rec['kind'];
  const id = rec['id'];
  return (kind === 'actor' || kind === 'item' || kind === 'doorway') && typeof id === 'string';
}

function targetKey(target: TownStageTarget): string {
  if (target.kind === 'point') return 'point';
  return `${target.kind}:${target.id}`;
}

function intersectFloor(
  ray: THREE.Ray,
  getFloorY: (x: number, z: number) => number,
  zones: readonly StageElevationZone[] | undefined,
): THREE.Vector3 | null {
  const plane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);
  const street = ray.intersectPlane(plane, new THREE.Vector3());
  if (!street) return null;

  // The street projection can be *behind* a deck. Try its top independently,
  // nearest first. For callers without a descriptor, sample the room center.
  const streetFloor = getFloorY(street.x, street.z);
  const heights = zones?.map((zone) => zone.y) ?? [getFloorY(0, 0)];
  heights.push(streetFloor);
  const hit = new THREE.Vector3();
  for (const height of heights.sort((a, b) => b - a)) {
    if (height === 0) continue;
    plane.constant = -height;
    if (!ray.intersectPlane(plane, hit)) continue;
    if (Math.abs(getFloorY(hit.x, hit.z) - height) < 1e-6) return hit;
  }

  // On a ramp the height changes with every reprojection. Bisect along the
  // ray, accepting only a point on the floor (never a vertical step face).
  if (streetFloor === 0) return street;
  let low = Math.min(0, ...heights);
  let high = Math.max(0, ...heights);
  for (let i = 0; i < 24; i++) {
    const y = (low + high) / 2;
    plane.constant = -y;
    if (!ray.intersectPlane(plane, hit)) break;
    const error = getFloorY(hit.x, hit.z) - y;
    if (Math.abs(error) < 1e-6) return hit;
    if (error > 0) low = y;
    else high = y;
  }
  return street;
}

export function canvasPoint(event: PointerEvent, canvas: HTMLCanvasElement, viewport: TownStageViewport) {
  const rect = canvas.getBoundingClientRect();
  return {
    x: rect.width > 0 ? (event.clientX - rect.left) * viewport.width / rect.width : event.clientX,
    y: rect.height > 0 ? (event.clientY - rect.top) * viewport.height / rect.height : event.clientY,
  };
}

export function pickTargetAtScreenPos(
  x: number,
  y: number,
  width: number,
  height: number,
  camera: THREE.Camera,
  sceneRoot: THREE.Object3D,
  getFloorY: (wx: number, wz: number) => number,
  floorSpace: StageFloorSpaceMapping,
  raycaster = new THREE.Raycaster(),
  elevationZones?: readonly StageElevationZone[],
  streetBounds?: StageWalkBounds,
): RaycastPickResult | null {
  installMeshBvhExtensions();

  const safeW = Math.max(1, width);
  const safeH = Math.max(1, height);
  const ndcX = (x / safeW) * 2 - 1;
  const ndcY = -(y / safeH) * 2 + 1;

  camera.updateMatrixWorld();
  sceneRoot.updateMatrixWorld(true);
  raycaster.near = 0.05;
  raycaster.far = 200;
  raycaster.firstHitOnly = true;
  raycaster.layers.set(HITBOX_LAYER);
  raycaster.setFromCamera(new THREE.Vector2(ndcX, ndcY), camera);

  const hits = raycaster.intersectObject(sceneRoot, true);
  interface CandidateHit {
    readonly target: TownStageTarget;
    readonly distance: number;
    readonly priority: number;
    readonly isProxy: boolean;
    readonly isPlayerActor: boolean;
    readonly floorMarker: boolean;
    readonly point: THREE.Vector3;
  }
  const hitByKey = new Map<string, CandidateHit>();
  let guide: CandidateHit | undefined;
  let shutter: CandidateHit | undefined;
  let bistroHit: CandidateHit | undefined;
  let bistroDistance = Infinity;
  let centeredDoor: CandidateHit | undefined;
  let doorCenterDistance = Infinity;

  for (const hit of hits) {
    let ptr: THREE.Object3D | null = hit.object;
    let disabled = false;
    let resolvedTarget: TownStageTarget | null = null;
    let priorityOverride: number | null = null;
    let isPlayerActor = false;
    const isProxy = getUserData(hit.object)['isHitProxy'] === true;

    while (ptr) {
      if (!ptr.visible) {
        disabled = true;
        break;
      }
      const ud = getUserData(ptr);
      if (ud['hitDisabled'] === true) {
        disabled = true;
        break;
      }
      if (ud['isPlayerActor'] === true) {
        isPlayerActor = true;
      }
      if (resolvedTarget === null && isTargetRecord(ud['stageTarget'])) {
        resolvedTarget = ud['stageTarget'];
        if (typeof ud['hitPriority'] === 'number') {
          priorityOverride = ud['hitPriority'];
        }
      }
      if (ptr === sceneRoot) break;
      ptr = ptr.parent;
    }

    if (disabled || !resolvedTarget || resolvedTarget.kind === 'point') {
      continue;
    }

    // The street exit is opt-in: accept its authored box or an explicit
    // quest guide, never an overhanging decorative mesh.
    if (streetBounds && resolvedTarget.kind === 'doorway' && resolvedTarget.id === 'exit_to_town_map' &&
        !isProxy && getUserData(hit.object)['isGuide'] !== true) continue;

    const key = targetKey(resolvedTarget);
    const priority = priorityOverride ?? TARGET_PRIORITY[resolvedTarget.kind];
    const existing = hitByKey.get(key);
    const shouldReplace =
      !existing ||
      (existing.isProxy && !isProxy) ||
      (existing.isProxy === isProxy && hit.distance < existing.distance);

    const candidate = {
      target: resolvedTarget,
      distance: hit.distance,
      priority,
      isProxy,
      isPlayerActor: isPlayerActor || (existing?.isPlayerActor ?? false),
      floorMarker: getUserData(hit.object)['floorMarker'] === true,
      point: hit.point,
    };
    if (shouldReplace) hitByKey.set(key, candidate);
    if (getUserData(hit.object)['isGuide'] === true) guide = candidate;
    if (getUserData(hit.object)['shutterLeaf'] === true) shutter = candidate;
    if (getUserData(hit.object)['bistroTarget'] === true) {
      // The table and adjacent vessels share a tap margin. Split it by projected center
      // instead of awarding every overlap to the front glass.
      const center = hit.object.getWorldPosition(new THREE.Vector3()).project(camera);
      const distance = Math.hypot((center.x - ndcX) * safeW, (center.y - ndcY) * safeH);
      if (distance < bistroDistance) {
        bistroDistance = distance;
        bistroHit = candidate;
      }
    }
    if (isProxy && resolvedTarget.kind === 'doorway') {
      // A cutaway wall can leave two invisible door boxes under one tap.
      const center = hit.object.getWorldPosition(new THREE.Vector3());
      const distance = raycaster.ray.distanceSqToPoint(center);
      if (distance < doorCenterDistance) {
        doorCenterDistance = distance;
        centeredDoor = candidate;
      }
    }
  }

  if (hitByKey.size > 0) {
    // Look past the player's collider first, then apply the ordinary
    // overlap policy among nearby interactives. A distant wall across
    // the room must not steal an otherwise unambiguous player tap.
    const all = Array.from(hitByKey.values());
    const player = all.find((c) => c.isPlayerActor);
    const nearby = player ? all.filter((c) => !c.isPlayerActor && !c.floorMarker && c.distance <= player.distance + PLAYER_REACH) : [];
    const candidates = nearby.length ? nearby : player ? [player] : all;
    const minDist = Math.min(...candidates.map((c) => c.distance));
    const eligible = candidates.filter((c) => c.distance <= minDist + 0.85);
    eligible.sort((a, b) => {
      if (b.priority !== a.priority) return b.priority - a.priority;
      return a.distance - b.distance;
    });

    let winner = eligible[0];
    // Match depthTest:false even with nearer actors and overlapping glasses.
    if (guide) {
      winner = guide;
    } else if (shutter && winner?.target.kind === 'item' && shutter.distance <= winner.distance + 0.1) {
      // Prefer the real leaf to the large facade vocabulary box behind it.
      winner = shutter;
    } else if (bistroHit && bistroHit.distance <= minDist + 0.85 && winner?.target.kind === 'item') {
      winner = bistroHit;
    } else if (centeredDoor && winner?.isProxy && winner.target.kind === 'doorway' &&
        (!player || centeredDoor.distance <= player.distance + PLAYER_REACH)) {
      winner = centeredDoor;
    }
    if (winner) {
      const worldPoint: StageVec3 = {
        x: winner.point.x,
        y: getFloorY(winner.point.x, winner.point.z),
        z: winner.point.z,
      };
      return {
        target: winner.target,
        worldPoint,
        floorPoint: worldPointToLayout(floorSpace, worldPoint),
      };
    }
  }

  const hit = intersectFloor(raycaster.ray, getFloorY, elevationZones);
  if (!hit) return null;
  // Only screen taps on the extended foreground street get folded onto
  // its edge. The normal walk command still checks clearance and connectivity.
  // Leave 10 cm before the map threshold at z=2.75. Direct doorway
  // commands still use the original walk bounds and authored destination.
  const streetLimit = streetBounds ? Math.min(2.65, streetBounds.maxZ) : Infinity;
  if (streetBounds && hit.z > streetLimit && Math.abs(hit.y) < 1e-6) {
    hit.x = THREE.MathUtils.clamp(hit.x, streetBounds.minX, streetBounds.maxX);
    hit.z = streetLimit;
  }
  const worldPoint: StageVec3 = { x: hit.x, y: hit.y, z: hit.z };
  const floorPoint = worldPointToLayout(floorSpace, worldPoint);
  return {
    target: { kind: 'point', point: floorPoint },
    worldPoint,
    floorPoint,
  };
}

export function projectTargetToScreen(
  targetObject: THREE.Object3D,
  camera: THREE.Camera,
  width: number,
  height: number,
): StageScreenProjection {
  camera.updateMatrixWorld();
  let ancestor: THREE.Object3D = targetObject;
  while (ancestor.parent) {
    ancestor = ancestor.parent;
  }
  ancestor.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(targetObject);
  const center = new THREE.Vector3();
  if (box.isEmpty()) {
    targetObject.getWorldPosition(center);
  } else {
    box.getCenter(center);
  }
  center.project(camera);

  const w = Math.max(1, width);
  const h = Math.max(1, height);
  const x = (center.x * 0.5 + 0.5) * w;
  const y = (-center.y * 0.5 + 0.5) * h;
  const visible =
    center.z >= -1 && center.z <= 1 && x >= 0 && x <= w && y >= 0 && y <= h;

  return {
    x: Math.round(x),
    y: Math.round(y),
    visible,
  };
}
