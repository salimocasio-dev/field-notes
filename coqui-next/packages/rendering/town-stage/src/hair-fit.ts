import * as THREE from 'three';
import type { DisposableRegistry } from './materials.ts';
import { isMesh } from './types.ts';

export interface HairFit {
  readonly widthRatio: number;
  readonly minSkullWidthFactor: number;
  readonly minSkullDepthFactor: number;
  readonly yStretch: number;
  readonly crownClearanceRatio: number;
  readonly zShiftRatio: number;
  readonly maxHeightOverSkull?: number;
  readonly maxDepthOverSkull?: number;
}

export const HAIR_FIT_TABLE: Readonly<Record<string, HairFit>> = {
  hair_short_messy: {
    widthRatio: 1.4,
    minSkullWidthFactor: 1.28,
    minSkullDepthFactor: 1.28,
    yStretch: 0.96,
    maxHeightOverSkull: 0.99,
    crownClearanceRatio: 0.39,
    zShiftRatio: -0.08,
  },
  hair_curly_afro: {
    widthRatio: 1.52,
    minSkullWidthFactor: 1.28,
    minSkullDepthFactor: 1.26,
    yStretch: 1.08,
    crownClearanceRatio: 0.24,
    zShiftRatio: -0.03,
  },
  hair_ponytail: {
    widthRatio: 1.32,
    minSkullWidthFactor: 1.24,
    minSkullDepthFactor: 1.38,
    yStretch: 1.04,
    crownClearanceRatio: 0.56,
    zShiftRatio: -0.38,
    maxHeightOverSkull: 1.52,
    maxDepthOverSkull: 1.62,
  },
  hair_bun: {
    widthRatio: 1.4,
    minSkullWidthFactor: 1.26,
    minSkullDepthFactor: 1.26,
    yStretch: 0.96,
    crownClearanceRatio: 0.83,
    zShiftRatio: -0.14,
  },
  hair_bob: {
    widthRatio: 1.38,
    minSkullWidthFactor: 1.22,
    minSkullDepthFactor: 1.22,
    yStretch: 1.14,
    crownClearanceRatio: 0.16,
    zShiftRatio: -0.01,
  },
  hair_wavy_mid: {
    widthRatio: 1.42,
    minSkullWidthFactor: 1.24,
    minSkullDepthFactor: 1.24,
    yStretch: 1.12,
    crownClearanceRatio: 0.16,
    zShiftRatio: -0.01,
  },
  hair_side_part: {
    widthRatio: 1.38,
    minSkullWidthFactor: 1.22,
    minSkullDepthFactor: 1.22,
    yStretch: 1.04,
    crownClearanceRatio: 0.23,
    zShiftRatio: -0.07,
  },
  hair_fade: {
    widthRatio: 1.36,
    minSkullWidthFactor: 1.22,
    minSkullDepthFactor: 1.22,
    yStretch: 1.12,
    crownClearanceRatio: 0.15,
    zShiftRatio: -0.01,
  },
  hair_braids: {
    widthRatio: 1.4,
    minSkullWidthFactor: 1.24,
    minSkullDepthFactor: 1.24,
    yStretch: 1.12,
    crownClearanceRatio: 0.3,
    zShiftRatio: -0.02,
  },
};

export const DEFAULT_HAIR_FIT: HairFit = {
  widthRatio: 1.38,
  minSkullWidthFactor: 1.22,
  minSkullDepthFactor: 1.22,
  yStretch: 1.1,
  crownClearanceRatio: 0.14,
  zShiftRatio: -0.02,
};

/**
 * Fit under a cap. The width always tucks in under the brim. Styles with a
 * strong backward shift or a depth limit (ponytail, bun) keep their own depth
 * and shift so the tail stays behind the head; the rest follow the skull.
 */
export function cappedHairFit(
  fit: HairFit,
  skullWidth: number,
  skullDepth: number,
  ownDepth: number,
  ownZShift: number,
): { readonly width: number; readonly depth: number; readonly zShift: number } {
  const ownsDepth = fit.zShiftRatio <= -0.1 || fit.maxDepthOverSkull !== undefined;
  return {
    width: skullWidth * 1.04,
    depth: ownsDepth ? ownDepth : skullDepth * 1.04,
    zShift: ownsDepth ? ownZShift : -0.02,
  };
}

const smooth = (lo: number, hi: number, x: number): number => {
  const u = Math.min(1, Math.max(0, (x - lo) / (hi - lo)));
  return u * u * (3 - 2 * u);
};

/**
 * Lift hair that hangs in front of the face (the fringe) up to the cap brim, so
 * it never drops below the brim. The brim is the lowest cap vertex, measured in
 * the hair group's frame, so a pitched head is handled. `centerX`, `centerZ` and
 * `skullWidth` are in that frame too (metres, Head bone orientation). Meshes are
 * cloned before editing: the source GLB geometry is shared.
 */
export function tuckFringeUnderBrim(
  hairGroup: THREE.Group,
  cap: THREE.Mesh,
  centerX: number,
  centerZ: number,
  skullWidth: number,
  registry: DisposableRegistry,
): void {
  hairGroup.updateWorldMatrix(true, true);
  cap.updateWorldMatrix(true, false);
  const groupInverse = hairGroup.matrixWorld.clone().invert();
  const v = new THREE.Vector3();
  const capToGroup = groupInverse.clone().multiply(cap.matrixWorld);
  const capPosition = cap.geometry.getAttribute('position');
  let brimY = Infinity;
  for (let i = 0; i < capPosition.count; i += 1) {
    brimY = Math.min(brimY, v.fromBufferAttribute(capPosition, i).applyMatrix4(capToGroup).y);
  }
  if (!Number.isFinite(brimY)) return;
  brimY += 0.004;
  hairGroup.traverse((obj) => {
    if (!isMesh(obj)) return;
    const toGroup = groupInverse.clone().multiply(obj.matrixWorld);
    const toMesh = toGroup.clone().invert();
    const source = obj.geometry.getAttribute('position');
    const next = new Float32Array(source.count * 3);
    let changed = false;
    for (let i = 0; i < source.count; i += 1) {
      v.fromBufferAttribute(source, i).applyMatrix4(toGroup);
      if (v.z > centerZ && v.y < brimY) {
        const weight = 1 - smooth(0.38 * skullWidth, 0.5 * skullWidth, Math.abs(v.x - centerX));
        if (weight > 0) {
          v.y += (brimY - v.y) * weight;
          changed = true;
        }
      }
      v.applyMatrix4(toMesh).toArray(next, i * 3);
    }
    if (!changed) return;
    const geometry = obj.geometry.clone();
    // clone() shares userData by reference; give the copy its own object so the
    // cached GLB geometry keeps its shared flag.
    geometry.userData = { ...obj.geometry.userData, isSharedGlbAsset: false };
    geometry.setAttribute('position', new THREE.BufferAttribute(next, 3));
    geometry.computeVertexNormals();
    geometry.computeBoundingBox();
    geometry.computeBoundingSphere();
    obj.geometry = registry.trackGeometry(geometry);
  });
}
