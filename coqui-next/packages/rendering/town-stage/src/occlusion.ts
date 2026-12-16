import * as THREE from 'three';
import { getUserData, isMesh, type StageVec3 } from './types.ts';

export type CutawayWallSide = 'north' | 'south' | 'east' | 'west';

export interface CutawayWallEntry {
  readonly side: CutawayWallSide;
  readonly object: THREE.Object3D;
  readonly outwardNormal: THREE.Vector3;
}

interface SavedMaterialState {
  readonly opacity: number;
  readonly transparent: boolean;
  readonly depthWrite: boolean;
}

const WALL_NORMALS: Readonly<Record<CutawayWallSide, THREE.Vector3>> = {
  north: new THREE.Vector3(0, 0, -1),
  south: new THREE.Vector3(0, 0, 1),
  east: new THREE.Vector3(1, 0, 0),
  west: new THREE.Vector3(-1, 0, 0),
};

const _camDir = new THREE.Vector3();
const _torso = new THREE.Vector3();
const _rayDir = new THREE.Vector3();

/**
 * Manages two mobile-first 3D diorama visibility behaviors:
 * 1. Cutaway perimeter walls: hides any wall whose outward normal faces toward the camera
 *    (dot > 0.12) so the 2 back walls meet cleanly at the far corner from every view.
 * 2. Active line-of-sight prop occlusion: fades tall foreground props along the
 *    camera-to-player-torso ray to translucent, restoring them once clear.
 */
export class OcclusionManager {
  private readonly walls: CutawayWallEntry[] = [];
  private readonly attachedVisuals: CutawayWallEntry[] = [];
  private readonly occludableProps: THREE.Object3D[] = [];
  private readonly savedMaterials = new Map<THREE.Material, SavedMaterialState>();
  private readonly currentlyFaded = new Set<THREE.Material>();
  private readonly raycaster = new THREE.Raycaster();
  private roomCenter = new THREE.Vector3(0, 0, 0);

  configureRoom(
    center: StageVec3,
    walls: readonly { readonly side: CutawayWallSide; readonly object: THREE.Object3D }[],
    occludableProps: readonly THREE.Object3D[],
    doorwayWallVisuals: readonly {
      readonly side: CutawayWallSide;
      readonly object: THREE.Object3D;
    }[] = [],
  ): void {
    this.reset();
    this.roomCenter.set(center.x, center.y, center.z);
    for (const wall of walls) {
      this.walls.push({
        side: wall.side,
        object: wall.object,
        outwardNormal: WALL_NORMALS[wall.side],
      });
    }
    for (const item of doorwayWallVisuals) {
      this.attachedVisuals.push({
        side: item.side,
        object: item.object,
        outwardNormal: WALL_NORMALS[item.side],
      });
    }
    for (const prop of occludableProps) {
      this.occludableProps.push(prop);
    }
  }

  getVisibleWallSides(): readonly CutawayWallSide[] {
    return this.walls.filter((w) => w.object.visible).map((w) => w.side);
  }

  getHiddenWallSides(): readonly CutawayWallSide[] {
    return this.walls.filter((w) => !w.object.visible).map((w) => w.side);
  }

  update(camera: THREE.Camera, playerPos: StageVec3): void {
    _camDir.set(
      camera.position.x - this.roomCenter.x,
      0,
      camera.position.z - this.roomCenter.z,
    );
    if (_camDir.lengthSq() > 1e-6) {
      _camDir.normalize();
      const hiddenBySide = new Map<CutawayWallSide, boolean>();
      for (const wall of this.walls) {
        const isVisible = wall.outwardNormal.dot(_camDir) <= 0.12;
        wall.object.visible = isVisible;
        hiddenBySide.set(wall.side, !isVisible);
      }
      for (const attached of this.attachedVisuals) {
        const isWallHidden = hiddenBySide.get(attached.side);
        const isVisible =
          isWallHidden !== undefined ? !isWallHidden : attached.outwardNormal.dot(_camDir) <= 0.12;
        attached.object.visible = isVisible;
      }
    }

    const nextFaded = new Set<THREE.Material>();
    if (this.occludableProps.length > 0) {
      for (const prop of this.occludableProps) {
        prop.updateMatrixWorld(true);
      }
      _torso.set(playerPos.x, playerPos.y + 0.9, playerPos.z);
      _rayDir.subVectors(_torso, camera.position);
      const dist = _rayDir.length();
      if (dist > 0.25) {
        _rayDir.divideScalar(dist);
        this.raycaster.set(camera.position, _rayDir);
        this.raycaster.near = 0.05;
        this.raycaster.far = Math.max(0.1, dist - 0.15);

        const hits = this.raycaster.intersectObjects(this.occludableProps, true);
        for (const hit of hits) {
          if (getUserData(hit.object)['isHitProxy'] === true) continue;
          if (!isMesh(hit.object)) continue;
          const mats = Array.isArray(hit.object.material) ? hit.object.material : [hit.object.material];
          for (const mat of mats) {
            nextFaded.add(mat);
          }
        }
      }
    }

    for (const mat of this.currentlyFaded) {
      if (!nextFaded.has(mat)) {
        const saved = this.savedMaterials.get(mat);
        if (saved) {
          mat.opacity = saved.opacity;
          mat.transparent = saved.transparent;
          mat.depthWrite = saved.depthWrite;
          mat.needsUpdate = true;
          this.savedMaterials.delete(mat);
        }
      }
    }
    this.currentlyFaded.clear();

    for (const mat of nextFaded) {
      if (!this.savedMaterials.has(mat)) {
        this.savedMaterials.set(mat, {
          opacity: mat.opacity,
          transparent: mat.transparent,
          depthWrite: mat.depthWrite,
        });
      }
      mat.transparent = true;
      mat.depthWrite = false;
      mat.opacity = 0.28;
      mat.needsUpdate = true;
      this.currentlyFaded.add(mat);
    }
  }

  reset(): void {
    for (const mat of this.currentlyFaded) {
      const saved = this.savedMaterials.get(mat);
      if (saved) {
        mat.opacity = saved.opacity;
        mat.transparent = saved.transparent;
        mat.depthWrite = saved.depthWrite;
        mat.needsUpdate = true;
      }
    }
    this.savedMaterials.clear();
    this.currentlyFaded.clear();
    this.walls.length = 0;
    this.attachedVisuals.length = 0;
    this.occludableProps.length = 0;
  }

  dispose(): void {
    this.reset();
  }
}
