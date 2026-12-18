import type { TownPoint, TownStageTarget } from '@coqui/contracts';
import * as THREE from 'three';
import { installMeshBvhExtensions } from './bvh-raycast.ts';
import {
  getUserData,
  HITBOX_LAYER,
  type StageFloorSpaceMapping,
  type StageScreenProjection,
  type StageVec3,
} from './types.ts';

export interface RaycastPickResult {
  readonly target: TownStageTarget;
  readonly worldPoint: StageVec3;
  readonly floorPoint: TownPoint;
}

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
    readonly point: THREE.Vector3;
  }
  const hitByKey = new Map<string, CandidateHit>();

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

    const key = targetKey(resolvedTarget);
    const priority = priorityOverride ?? TARGET_PRIORITY[resolvedTarget.kind];
    const existing = hitByKey.get(key);
    const shouldReplace =
      !existing ||
      (existing.isProxy && !isProxy) ||
      (existing.isProxy === isProxy && hit.distance < existing.distance);

    if (shouldReplace) {
      hitByKey.set(key, {
        target: resolvedTarget,
        distance: hit.distance,
        priority,
        isProxy,
        isPlayerActor: isPlayerActor || (existing?.isPlayerActor ?? false),
        point: hit.point.clone(),
      });
    }
  }

  if (hitByKey.size > 0) {
    const candidates = Array.from(hitByKey.values());
    let minDist = Infinity;
    for (const c of candidates) {
      if (c.distance < minDist) minDist = c.distance;
    }
    const eligible = candidates.filter((c) => c.distance <= minDist + 0.85);
    eligible.sort((a, b) => {
      if (b.priority !== a.priority) return b.priority - a.priority;
      return a.distance - b.distance;
    });

    let winner = eligible[0];
    if (winner && winner.isPlayerActor) {
      const currentWinner = winner;
      const closerItem = eligible.find(
        (c) => c.target.kind === 'item' && c.distance <= minDist + 1e-6 && c.distance < currentWinner.distance,
      );
      if (closerItem) {
        winner = closerItem;
      } else if (currentWinner.isProxy) {
        const nearbyRealItem = eligible.find(
          (c) =>
            c.priority === currentWinner.priority &&
            c.target.kind === 'item' &&
            !c.isProxy &&
            c.distance <= currentWinner.distance + 0.12,
        );
        if (nearbyRealItem) {
          winner = nearbyRealItem;
        }
      }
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

  // TownStageImpl: start on the street. A raised plane is valid only if
  // the ray still lands on that surface after reprojection.
  const plane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);
  const street = raycaster.ray.intersectPlane(plane, new THREE.Vector3());
  if (!street) return null;
  let hit = street;
  const elevation = getFloorY(street.x, street.z);
  if (Math.abs(elevation) > 0.02) {
    plane.constant = -elevation;
    const raised = raycaster.ray.intersectPlane(plane, new THREE.Vector3());
    if (raised && Math.abs(getFloorY(raised.x, raised.z) - elevation) < 0.001) {
      hit = raised;
    }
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
