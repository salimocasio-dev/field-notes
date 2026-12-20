import type { CharacterAppearance, TownStageAnimation } from '@coqui/contracts';
import * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import { type ArmPose, captureArmPose, createArmPose, restoreArmPose } from './arm-pose.ts';
import { attachGear, buildVisitorPlaceholder, fitFrog } from './character-accessories.ts';
import { tintGarment } from './character-tints.ts';
import { normalizeGearIds, resolveCharacterBodyModelId } from './character-models.ts';
import { findAuthoredParts } from './face-gear.ts';
import { createContactShadowMaterial, type DisposableRegistry } from './materials.ts';
import { resolveGarmentColor, resolveHairColor, resolveSkinToneColor } from './palette.ts';
import {
  buildIdleClip,
  computeParentSpaceAxis,
  IDLE_CLIP_DURATION,
  type RestTransform,
  selectBodyClips,
} from './rigging-clips.ts';
import { mergeColoredParts } from './sculpts.ts';
import { getUserData, isBone, isMesh, isSkinnedMesh } from './types.ts';

interface HairFit {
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

const WALK_CROSSFADE_IN_SEC = 0.18;
const WALK_CROSSFADE_OUT_SEC = 0.22;

export interface FallbackLimbRefs {
  readonly torso: THREE.Group;
  readonly headPivot: THREE.Group;
  readonly leftArmPivot: THREE.Group;
  readonly rightArmPivot: THREE.Group;
  readonly leftLegPivot: THREE.Group;
  readonly rightLegPivot: THREE.Group;
}

export interface RiggedCharacter {
  readonly seatPivot?: THREE.Group;
  readonly root: THREE.Group;
  readonly isFallback: boolean;
  readonly mixer: THREE.AnimationMixer | null;
  readonly idleAction: THREE.AnimationAction | null;
  readonly walkAction: THREE.AnimationAction | null;
  readonly hipsBone: THREE.Bone | null;
  readonly headBone: THREE.Bone | null;
  readonly spineBone: THREE.Bone | null;
  readonly relaxedShift?: {
    readonly lateral: THREE.Vector3;
    readonly yaw: THREE.Vector3;
    readonly spinePose: THREE.Quaternion;
    readonly headPose: THREE.Quaternion;
    applied: boolean;
  };
  readonly armPose?: ArmPose;
  readonly leftArmBone: THREE.Bone | null;
  readonly leftForeArmBone: THREE.Bone | null;
  readonly leftHandBone: THREE.Bone | null;
  readonly rightArmBone: THREE.Bone | null;
  readonly rightForeArmBone: THREE.Bone | null;
  readonly rightHandBone: THREE.Bone | null;
  readonly leftFootBone: THREE.Bone | null;
  readonly rightFootBone: THREE.Bone | null;
  readonly handSocket: THREE.Group;
  readonly baseRightArmQuat: THREE.Quaternion | null;
  readonly baseRightForeArmQuat: THREE.Quaternion | null;
  readonly baseLeftArmQuat: THREE.Quaternion | null;
  readonly baseLeftForeArmQuat: THREE.Quaternion | null;
  readonly restRightArmQuat: THREE.Quaternion | null;
  readonly restRightForeArmQuat: THREE.Quaternion | null;
  readonly restLeftArmQuat: THREE.Quaternion | null;
  readonly restLeftForeArmQuat: THREE.Quaternion | null;
  readonly idleRestQuats: ReadonlyMap<THREE.Bone, THREE.Quaternion>;
  readonly sourceClips: readonly THREE.AnimationClip[];
  readonly baseHeadQuat: THREE.Quaternion | null;
  readonly headYawAxisInParent: THREE.Vector3 | null;
  readonly headPitchAxisInParent: THREE.Vector3 | null;
  readonly fallbackLimbs: FallbackLimbRefs | null;
  heldPropGroup: THREE.Group | null;
  headLookYaw: number;
  waveBlend: number;
  talkBlend: number;
  walkWeight: number;
  wasWalking: boolean;
  idlePhaseApplied: boolean;
  currentAnimation: TownStageAnimation;
}

function findBone(root: THREE.Object3D, candidateNames: readonly string[]): THREE.Bone | null {
  for (const name of candidateNames) {
    const found = root.getObjectByName(name);
    if (found instanceof THREE.Bone) {
      return found;
    }
  }
  let fallback: THREE.Bone | null = null;
  root.traverse((obj) => {
    if (fallback || !(obj instanceof THREE.Bone)) return;
    const lower = obj.name.toLowerCase();
    for (const name of candidateNames) {
      if (lower.includes(name.toLowerCase())) {
        fallback = obj;
        return;
      }
    }
  });
  return fallback;
}

function measureRestHipHalfWidth(
  bodyClone: THREE.Object3D,
  hipsBone: THREE.Bone | null,
  headBone: THREE.Bone | null,
): number {
  if (!hipsBone) return 0.18;
  const hipsWorld = new THREE.Vector3();
  hipsBone.getWorldPosition(hipsWorld);
  const headWorld = new THREE.Vector3();
  if (headBone) {
    headBone.getWorldPosition(headWorld);
  } else {
    headWorld.set(0, hipsWorld.y + 0.45, 0);
  }
  const heightScale = Math.max(0.5, (headWorld.y - hipsWorld.y) / 0.45);
  const minY = hipsWorld.y - 0.18 * heightScale;
  const maxY = hipsWorld.y + 0.05 * heightScale;
  const vtx = new THREE.Vector3();
  let maxAbsX = 0;

  bodyClone.traverse((obj) => {
    if (isMesh(obj) && obj.visible) {
      if (!obj.geometry.hasAttribute('position')) return;
      const pos = obj.geometry.getAttribute('position');
      for (let i = 0; i < pos.count; i += 1) {
        obj.getVertexPosition(i, vtx);
        vtx.applyMatrix4(obj.matrixWorld);
        if (vtx.y >= minY && vtx.y <= maxY && Math.abs(vtx.x) < 0.3) {
          if (Math.abs(vtx.x) > maxAbsX) {
            maxAbsX = Math.abs(vtx.x);
          }
        }
      }
    }
  });

  if (maxAbsX < 0.1) {
    return 0.16 * heightScale;
  }
  return Math.min(0.26, maxAbsX);
}

function measureLowestVertexY(bodyClone: THREE.Object3D): number {
  const vtx = new THREE.Vector3();
  let minY = Infinity;
  bodyClone.traverse((obj) => {
    if (isMesh(obj) && obj.visible) {
      if (!obj.geometry.hasAttribute('position')) return;
      const pos = obj.geometry.getAttribute('position');
      for (let i = 0; i < pos.count; i += 1) {
        obj.getVertexPosition(i, vtx);
        vtx.applyMatrix4(obj.matrixWorld);
        if (vtx.y < minY) {
          minY = vtx.y;
        }
      }
    }
  });
  return minY;
}

const _ikShoulder = new THREE.Vector3();
const _ikElbow = new THREE.Vector3();
const _ikHand = new THREE.Vector3();
const _ikHead = new THREE.Vector3();
const _ikRootPos = new THREE.Vector3();
const _ikForward = new THREE.Vector3();
const _ikRight = new THREE.Vector3();
const _ikOutward = new THREE.Vector3();
const _ikScratch = new THREE.Vector3();
const _ikUp = new THREE.Vector3(0, 1, 0);
const _ikTarget = new THREE.Vector3();
const _ikPole = new THREE.Vector3();
const _ikToTarget = new THREE.Vector3();
const _ikBendDir = new THREE.Vector3();
const _ikDesiredElbow = new THREE.Vector3();
const _ikRestUpperDir = new THREE.Vector3();
const _ikDesiredUpperDir = new THREE.Vector3();
const _ikCurForeDir = new THREE.Vector3();
const _ikDesiredForeDir = new THREE.Vector3();
const _ikRootQuat = new THREE.Quaternion();
const _ikArmWorldQuat = new THREE.Quaternion();
const _ikForeWorldQuat = new THREE.Quaternion();
const _ikParentWorldQuatInv = new THREE.Quaternion();
const _ikDeltaWorld = new THREE.Quaternion();
const _ikTargetLocalQuat = new THREE.Quaternion();
const _ikPrevArmQuat = new THREE.Quaternion();
const _ikPrevForeQuat = new THREE.Quaternion();

interface ArmSolveContext {
  readonly rootPos: THREE.Vector3;
  readonly headPos: THREE.Vector3;
  readonly shoulderPos: THREE.Vector3;
  readonly forward: THREE.Vector3;
  readonly right: THREE.Vector3;
  readonly outward: THREE.Vector3;
  readonly up: THREE.Vector3;
  readonly upperLen: number;
  readonly foreLen: number;
  readonly scale: number;
  readonly outTarget: THREE.Vector3;
  readonly outPole: THREE.Vector3;
}

function solveArmToTarget(
  root: THREE.Object3D,
  headBone: THREE.Bone | null,
  armBone: THREE.Bone | null,
  foreArmBone: THREE.Bone | null,
  handBone: THREE.Bone | null,
  restArmQuat: THREE.Quaternion | null,
  restForeArmQuat: THREE.Quaternion | null,
  side: 'left' | 'right',
  computeTarget: (ctx: ArmSolveContext) => number,
  blendFromCurrent: boolean,
): void {
  if (!armBone || !foreArmBone || !handBone || !restArmQuat || !restForeArmQuat) {
    return;
  }

  _ikPrevArmQuat.copy(armBone.quaternion);
  _ikPrevForeQuat.copy(foreArmBone.quaternion);

  armBone.quaternion.copy(restArmQuat);
  foreArmBone.quaternion.copy(restForeArmQuat);
  root.updateMatrixWorld(true);

  armBone.getWorldPosition(_ikShoulder);
  foreArmBone.getWorldPosition(_ikElbow);
  handBone.getWorldPosition(_ikHand);

  const upperLen = _ikShoulder.distanceTo(_ikElbow);
  const foreLen = _ikElbow.distanceTo(_ikHand);
  if (upperLen < 0.01 || foreLen < 0.01) {
    armBone.quaternion.copy(_ikPrevArmQuat);
    foreArmBone.quaternion.copy(_ikPrevForeQuat);
    return;
  }

  root.getWorldPosition(_ikRootPos);
  root.getWorldQuaternion(_ikRootQuat);
  _ikForward.set(0, 0, 1).applyQuaternion(_ikRootQuat).normalize();
  _ikRight.set(-1, 0, 0).applyQuaternion(_ikRootQuat).normalize();
  _ikOutward.copy(_ikRight).multiplyScalar(side === 'right' ? 1 : -1);

  if (headBone) {
    headBone.getWorldPosition(_ikHead);
  } else {
    _ikHead.copy(_ikRootPos);
    _ikHead.y += 1.0;
  }

  const scale = (upperLen + foreLen) / 0.42;
  const blend = Math.max(
    0,
    Math.min(
      1,
      computeTarget({
        rootPos: _ikRootPos,
        headPos: _ikHead,
        shoulderPos: _ikShoulder,
        forward: _ikForward,
        right: _ikRight,
        outward: _ikOutward,
        up: _ikUp,
        upperLen,
        foreLen,
        scale,
        outTarget: _ikTarget,
        outPole: _ikPole,
      }),
    ),
  );

  if (blend <= 0.001) {
    armBone.quaternion.copy(_ikPrevArmQuat);
    foreArmBone.quaternion.copy(_ikPrevForeQuat);
    root.updateMatrixWorld(true);
    return;
  }

  _ikToTarget.subVectors(_ikTarget, _ikShoulder);
  const rawDist = _ikToTarget.length();
  if (rawDist < 0.005) {
    armBone.quaternion.copy(_ikPrevArmQuat);
    foreArmBone.quaternion.copy(_ikPrevForeQuat);
    root.updateMatrixWorld(true);
    return;
  }

  const minReach = Math.abs(upperLen - foreLen) + 0.01;
  const maxReach = upperLen + foreLen - 0.003;
  const dist = Math.max(minReach, Math.min(maxReach, rawDist));
  _ikToTarget.divideScalar(rawDist);

  const cosAngle = Math.max(
    -1,
    Math.min(1, (upperLen * upperLen + dist * dist - foreLen * foreLen) / (2 * upperLen * dist)),
  );
  const along = upperLen * cosAngle;
  const perp = Math.sqrt(Math.max(0, upperLen * upperLen - along * along));

  _ikBendDir.copy(_ikPole).addScaledVector(_ikToTarget, -_ikPole.dot(_ikToTarget));
  if (_ikBendDir.lengthSq() < 1e-6) {
    _ikBendDir.crossVectors(_ikToTarget, _ikForward);
    if (_ikBendDir.lengthSq() < 1e-6) {
      _ikBendDir.set(0, -1, 0);
    }
  }
  _ikBendDir.normalize();

  _ikDesiredElbow
    .copy(_ikShoulder)
    .addScaledVector(_ikToTarget, along)
    .addScaledVector(_ikBendDir, perp);
  _ikTarget.copy(_ikShoulder).addScaledVector(_ikToTarget, dist);

  _ikRestUpperDir.subVectors(_ikElbow, _ikShoulder).normalize();
  _ikDesiredUpperDir.subVectors(_ikDesiredElbow, _ikShoulder).normalize();

  armBone.getWorldQuaternion(_ikArmWorldQuat);
  _ikDeltaWorld.setFromUnitVectors(_ikRestUpperDir, _ikDesiredUpperDir);
  _ikArmWorldQuat.premultiply(_ikDeltaWorld);
  if (armBone.parent) {
    armBone.parent.getWorldQuaternion(_ikParentWorldQuatInv).invert();
    _ikTargetLocalQuat.multiplyQuaternions(_ikParentWorldQuatInv, _ikArmWorldQuat);
  } else {
    _ikTargetLocalQuat.copy(_ikArmWorldQuat);
  }
  armBone.quaternion
    .copy(blendFromCurrent ? _ikPrevArmQuat : restArmQuat)
    .slerp(_ikTargetLocalQuat, blend);
  armBone.updateMatrixWorld(true);

  foreArmBone.getWorldPosition(_ikElbow);
  handBone.getWorldPosition(_ikHand);
  _ikCurForeDir.subVectors(_ikHand, _ikElbow).normalize();
  _ikDesiredForeDir.subVectors(_ikTarget, _ikElbow).normalize();

  foreArmBone.getWorldQuaternion(_ikForeWorldQuat);
  _ikDeltaWorld.setFromUnitVectors(_ikCurForeDir, _ikDesiredForeDir);
  _ikForeWorldQuat.premultiply(_ikDeltaWorld);
  armBone.getWorldQuaternion(_ikParentWorldQuatInv).invert();
  _ikTargetLocalQuat.multiplyQuaternions(_ikParentWorldQuatInv, _ikForeWorldQuat);
  foreArmBone.quaternion
    .copy(blendFromCurrent ? _ikPrevForeQuat : restForeArmQuat)
    .slerp(_ikTargetLocalQuat, blend);
  foreArmBone.updateMatrixWorld(true);
}

function attachHairToHead(
  bodyClone: THREE.Object3D,
  headBone: THREE.Bone | null,
  headEndBone: THREE.Bone | null,
  hairGltf: GLTF,
  hairId: string,
  hairColor: THREE.Color | null,
  reg: DisposableRegistry,
  shadowsEnabled = false,
): THREE.Group {
  const fit = HAIR_FIT_TABLE[hairId] ?? DEFAULT_HAIR_FIT;
  const capped = headBone?.getObjectByName('gear:acc_cap') !== undefined;
  const hairGroup = new THREE.Group();
  hairGroup.name = `hair_${hairId}`;

  const hairClone = hairGltf.scene.clone(true);
  hairClone.traverse((obj) => {
    if (!(obj instanceof THREE.Mesh)) return;
    obj.castShadow = shadowsEnabled;
    obj.receiveShadow = false;
    if (hairColor && obj.material instanceof THREE.MeshStandardMaterial) {
      const tinted = obj.material.clone();
      getUserData(tinted)['isSharedGlbAsset'] = false;
      tinted.color.copy(hairColor);
      const hsl = { h: 0, s: 0, l: 0 };
      tinted.color.getHSL(hsl);
      if (hsl.l > 0.45 && tinted.map) {
        tinted.map = null;
        tinted.needsUpdate = true;
      }
      tinted.roughness = Math.max(tinted.roughness, 0.78);
      obj.material = reg.trackMaterial(tinted);
    }
  });

  reg.trackObjectTree(hairClone);
  hairGroup.add(hairClone);

  hairClone.updateMatrixWorld(true);
  const hairBox = new THREE.Box3().setFromObject(hairClone);
  const hairSize = new THREE.Vector3();
  const hairCenter = new THREE.Vector3();
  hairBox.getSize(hairSize);
  hairBox.getCenter(hairCenter);
  const hairMaxY = hairBox.max.y;

  if (headBone) {
    bodyClone.updateMatrixWorld(true);
    const headWorldPos = new THREE.Vector3();
    const headWorldScale = new THREE.Vector3();
    const headWorldQuat = new THREE.Quaternion();
    headBone.getWorldPosition(headWorldPos);
    headBone.getWorldScale(headWorldScale);
    headBone.getWorldQuaternion(headWorldQuat);
    const headWorldQuatInv = headWorldQuat.clone().invert();

    // Measure actual skull bounds in unscaled Head-bone local space (meters).
    const skullLocalBox = new THREE.Box3();
    const vtx = new THREE.Vector3();
    bodyClone.traverse((obj) => {
      if (isMesh(obj) && obj.visible && !getUserData(obj)['hitDisabled']) {
        if (!obj.geometry.hasAttribute('position')) return;
        const pos = obj.geometry.getAttribute('position');
        for (let i = 0; i < pos.count; i += 1) {
          obj.getVertexPosition(i, vtx);
          vtx.applyMatrix4(obj.matrixWorld);
          if (vtx.y >= headWorldPos.y) {
            vtx.sub(headWorldPos).applyQuaternion(headWorldQuatInv);
            skullLocalBox.expandByPoint(vtx);
          }
        }
      }
    });

    let fallbackHeight = 0.29;
    if (headEndBone) {
      const endWorldPos = new THREE.Vector3();
      headEndBone.getWorldPosition(endWorldPos);
      const dist = headWorldPos.distanceTo(endWorldPos);
      if (dist > 0.12 && dist < 0.6) {
        fallbackHeight = dist;
      }
    }

    const bodyBox = new THREE.Box3().setFromObject(bodyClone, true);
    const bodyMaxOffset = Math.max(fallbackHeight, bodyBox.max.y - headWorldPos.y);
    const actualSkullTopOffset = skullLocalBox.isEmpty()
      ? bodyMaxOffset
      : Math.max(fallbackHeight, skullLocalBox.max.y);
    const actualSkullWidth = skullLocalBox.isEmpty()
      ? actualSkullTopOffset * 1.12
      : skullLocalBox.max.x - skullLocalBox.min.x;
    const actualSkullDepth = skullLocalBox.isEmpty()
      ? actualSkullTopOffset * 1.04
      : skullLocalBox.max.z - skullLocalBox.min.z;
    const skullCenterX = skullLocalBox.isEmpty()
      ? 0
      : (skullLocalBox.min.x + skullLocalBox.max.x) * 0.5;
    const skullCenterZ = skullLocalBox.isEmpty()
      ? 0
      : (skullLocalBox.min.z + skullLocalBox.max.z) * 0.5;

    const targetHairWidth = Math.max(
      actualSkullTopOffset * fit.widthRatio,
      actualSkullWidth * fit.minSkullWidthFactor,
    );
    // Tuck the hair under the cap, retaining its side and back silhouette.
    const scaleX = (capped ? actualSkullWidth * 1.04 : targetHairWidth) / Math.max(0.05, hairSize.x);
    let scaleY = scaleX * fit.yStretch;
    if (fit.maxHeightOverSkull !== undefined) {
      const maxWorldH = actualSkullTopOffset * fit.maxHeightOverSkull;
      scaleY = Math.min(scaleY, maxWorldH / Math.max(0.05, hairSize.y));
    }
    let targetHairDepth = Math.max(
      hairSize.z * scaleX,
      actualSkullDepth * fit.minSkullDepthFactor,
    );
    if (fit.maxDepthOverSkull !== undefined) {
      targetHairDepth = Math.min(targetHairDepth, actualSkullDepth * fit.maxDepthOverSkull);
    }
    const scaleZ = (capped ? actualSkullDepth * 1.04 : targetHairDepth) / Math.max(0.05, hairSize.z);

    const crownClearance = capped ? 0 : actualSkullTopOffset * fit.crownClearanceRatio;
    const zShift = capped ? -0.02 : actualSkullTopOffset * fit.zShiftRatio;

    // Normalize hairGroup to world meters inside headBone's local coordinate frame.
    hairGroup.scale.set(
      1 / Math.max(0.001, headWorldScale.x),
      1 / Math.max(0.001, headWorldScale.y),
      1 / Math.max(0.001, headWorldScale.z),
    );
    hairClone.scale.set(scaleX, scaleY, scaleZ);
    hairClone.position.set(
      skullCenterX - hairCenter.x * scaleX,
      actualSkullTopOffset + crownClearance - hairMaxY * scaleY,
      skullCenterZ - hairCenter.z * scaleZ + zShift,
    );
    headBone.add(hairGroup);
  } else {
    const box = new THREE.Box3().setFromObject(bodyClone, true);
    const h = Math.max(1, box.max.y - box.min.y);
    const scale = 0.34 / Math.max(0.05, hairSize.x);
    hairClone.scale.set(scale, scale * fit.yStretch, scale);
    hairClone.position.set(
      -hairCenter.x * scale,
      h + 0.03 - hairMaxY * scale * fit.yStretch,
      -hairCenter.z * scale,
    );
    bodyClone.add(hairGroup);
  }

  return hairGroup;
}

export function buildRiggedCharacter(
  bodyGltf: GLTF | null,
  hairGltf: GLTF | null,
  hairId: string,
  hairColor: THREE.Color | null,
  registry: DisposableRegistry,
  shadowsEnabled = false,
  appearance?: CharacterAppearance | null,
  bodyId = resolveCharacterBodyModelId(appearance?.bodyId),
  gearIds: readonly string[] = appearance?.gearIds ?? [],
): RiggedCharacter {
  const root = new THREE.Group();
  const frog = bodyId === 'ani_coqui';
  const cloned = bodyGltf ? SkeletonUtils.clone(bodyGltf.scene) : buildVisitorPlaceholder(frog);
  if (frog) fitFrog(cloned);
  const skin = appearance?.skinToneId ? resolveSkinToneColor(appearance.skinToneId) : null;
  const pants = appearance?.accentColorId ? resolveGarmentColor(appearance.accentColorId) : null;
  const shirt = appearance?.primaryColorId ? resolveGarmentColor(appearance.primaryColorId) : null;

  cloned.traverse((obj) => {
    if (isSkinnedMesh(obj)) {
      obj.frustumCulled = false;
    }
    if (isMesh(obj)) {
      if (obj.name.toLowerCase().includes('icosphere')) {
        obj.visible = false;
        return;
      }
      obj.castShadow = shadowsEnabled;
      obj.receiveShadow = shadowsEnabled;
      if (!frog && bodyId && (shirt || pants || skin)) {
        const tint = (mat: THREE.Material): THREE.Material => tintGarment(mat, obj.name, bodyId, shirt, pants, skin);
        obj.material = Array.isArray(obj.material) ? obj.material.map(tint) : tint(obj.material);
      }
    }
  });

  registry.trackObjectTree(cloned);
  const seatPivot = new THREE.Group();
  seatPivot.add(cloned);
  root.add(seatPivot);

  const shadowGeo = registry.trackGeometry(new THREE.CircleGeometry(frog ? 0.19 : 0.28, 20));
  shadowGeo.rotateX(-Math.PI / 2);
  const shadowMat = createContactShadowMaterial(registry, 0.62, -2);
  const shadowDisc = new THREE.Mesh(shadowGeo, shadowMat);
  shadowDisc.position.set(0, 0.012, 0);
  shadowDisc.castShadow = false;
  shadowDisc.receiveShadow = false;
  getUserData(shadowDisc)['hitDisabled'] = true;
  root.add(shadowDisc);

  root.updateMatrixWorld(true);

  const restTransforms = new Map<string, RestTransform>();
  cloned.traverse((obj) => {
    if (obj.name && !restTransforms.has(obj.name)) {
      restTransforms.set(obj.name, {
        pos: obj.position.clone(),
        quat: obj.quaternion.clone(),
        scale: obj.scale.clone(),
      });
    }
  });

  const hipsBone = findBone(cloned, ['Hips', 'mixamorigHips']);
  const headBone = findBone(cloned, ['Head', 'mixamorigHead']);
  const headEndBone = findBone(cloned, ['head_end', 'HeadTop_End']);
  const spineBone = findBone(cloned, ['Spine01', 'Spine', 'Spine02']);
  const leftArmBone = findBone(cloned, ['LeftArm', 'mixamorigLeftArm']);
  const leftForeArmBone = findBone(cloned, ['LeftForeArm', 'mixamorigLeftForeArm']);
  const leftHandBone = findBone(cloned, [
    'LeftHand',
    'mixamorigLeftHand',
    'LeftForeArm',
    'mixamorigLeftForeArm',
  ]);
  const rightArmBone = findBone(cloned, ['RightArm', 'mixamorigRightArm']);
  const rightForeArmBone = findBone(cloned, ['RightForeArm', 'mixamorigRightForeArm']);
  const rightHandBone = findBone(cloned, [
    'RightHand',
    'mixamorigRightHand',
    'RightForeArm',
    'mixamorigRightForeArm',
  ]);
  const leftFootBone = findBone(cloned, ['LeftFoot', 'mixamorigLeftFoot']);
  const rightFootBone = findBone(cloned, ['RightFoot', 'mixamorigRightFoot']);

  const restRightArmQuat = rightArmBone ? rightArmBone.quaternion.clone() : null;
  const restRightForeArmQuat = rightForeArmBone ? rightForeArmBone.quaternion.clone() : null;
  const restLeftArmQuat = leftArmBone ? leftArmBone.quaternion.clone() : null;
  const restLeftForeArmQuat = leftForeArmBone ? leftForeArmBone.quaternion.clone() : null;

  const rootWorldQuat = new THREE.Quaternion();
  root.getWorldQuaternion(rootWorldQuat);
  const lateral = computeParentSpaceAxis(rootWorldQuat, spineBone, 0, 0, 1);
  const yaw = computeParentSpaceAxis(rootWorldQuat, spineBone, 0, 1, 0);
  const baseHeadQuat = headBone ? headBone.quaternion.clone() : null;
  const headYawAxisInParent = computeParentSpaceAxis(rootWorldQuat, headBone, 0, 1, 0);
  const headPitchAxisInParent = computeParentSpaceAxis(rootWorldQuat, headBone, 1, 0, 0);

  // Solve natural standing-idle relaxed-arm pose for BOTH left and right arms before building idleClip.
  const hipHalfWidth = measureRestHipHalfWidth(cloned, hipsBone, headBone);
  // Dressed workshop bodies already carry hair and gear meshes; add neither twice.
  const authored = findAuthoredParts(cloned);
  const gear = normalizeGearIds(gearIds);
  if (!frog && gear.length) {
    attachGear(cloned, headBone, findBone(cloned, ['Spine', 'Spine02', 'Spine01']),
      rightArmBone, gear, pants ?? shirt, registry, bodyId, {
        hairId, authored,
        mustacheColor: hairColor ?? resolveHairColor(appearance?.hairColorId ?? 'hair_black'),
      });
  }

  const solveRelaxedArm = (
    armBone: THREE.Bone | null,
    foreArmBone: THREE.Bone | null,
    handBone: THREE.Bone | null,
    restArm: THREE.Quaternion | null,
    restFore: THREE.Quaternion | null,
    side: 'left' | 'right',
  ): void => {
    solveArmToTarget(
      root,
      headBone,
      armBone,
      foreArmBone,
      handBone,
      restArm,
      restFore,
      side,
      ({ rootPos, shoulderPos, forward, outward, up, upperLen, foreLen, scale, outTarget, outPole }) => {
        const totalLen = upperLen + foreLen;
        const isAdult = totalLen > 0.35;
        const shoulderOutDist = Math.abs(
          _ikScratch.subVectors(shoulderPos, rootPos).dot(outward),
        );
        const desiredOutFromCenter = isAdult
          ? hipHalfWidth + 0.012 * scale
          : Math.max(shoulderOutDist + 0.055 * scale, hipHalfWidth + 0.036 * scale);
        const dx = isAdult
          ? Math.min(totalLen * 0.14, Math.max(0.008 * scale, desiredOutFromCenter - shoulderOutDist))
          : Math.min(totalLen * 0.32, Math.max(0.042 * scale, desiredOutFromCenter - shoulderOutDist));
        const dz = isAdult ? 0.052 * scale : 0.04;
        const reach = isAdult ? totalLen * 0.976 : totalLen * 0.988;
        const dy = -Math.sqrt(Math.max(0.002, reach * reach - dx * dx - dz * dz));
        outTarget
          .copy(shoulderPos)
          .addScaledVector(outward, dx)
          .addScaledVector(forward, dz)
          .addScaledVector(up, dy);
        outPole
          .copy(outward)
          .multiplyScalar(isAdult ? 0.38 : 0.55)
          .addScaledVector(forward, isAdult ? -0.92 : -0.84)
          .addScaledVector(up, -0.05);
        return 1;
      },
      false,
    );
  };

  solveRelaxedArm(
    leftArmBone,
    leftForeArmBone,
    leftHandBone,
    restLeftArmQuat,
    restLeftForeArmQuat,
    'left',
  );
  solveRelaxedArm(
    rightArmBone,
    rightForeArmBone,
    rightHandBone,
    restRightArmQuat,
    restRightForeArmQuat,
    'right',
  );

  const baseLeftArmQuat = leftArmBone ? leftArmBone.quaternion.clone() : null;
  const baseLeftForeArmQuat = leftForeArmBone ? leftForeArmBone.quaternion.clone() : null;
  const baseRightArmQuat = rightArmBone ? rightArmBone.quaternion.clone() : null;
  const baseRightForeArmQuat = rightForeArmBone ? rightForeArmBone.quaternion.clone() : null;

  const relaxedArmQuats = new Map<string, THREE.Quaternion>();
  if (leftArmBone && baseLeftArmQuat) relaxedArmQuats.set(leftArmBone.name, baseLeftArmQuat);
  if (leftForeArmBone && baseLeftForeArmQuat) {
    relaxedArmQuats.set(leftForeArmBone.name, baseLeftForeArmQuat);
  }
  if (rightArmBone && baseRightArmQuat) relaxedArmQuats.set(rightArmBone.name, baseRightArmQuat);
  if (rightForeArmBone && baseRightForeArmQuat) {
    relaxedArmQuats.set(rightForeArmBone.name, baseRightForeArmQuat);
  }

  const { idleClip: authoredIdleClip, walkClip } = selectBodyClips(bodyGltf?.animations ?? []);
  const idleClip =
    authoredIdleClip ??
    (walkClip
      ? buildIdleClip(walkClip, cloned, restTransforms, relaxedArmQuats, rootWorldQuat)
      : null);

  const mixer = new THREE.AnimationMixer(cloned);
  let idleAction: THREE.AnimationAction | null = null;
  let walkAction: THREE.AnimationAction | null = null;

  if (idleClip) {
    idleAction = mixer.clipAction(idleClip);
    idleAction.setLoop(THREE.LoopRepeat, Infinity);
    idleAction.enabled = true;
    idleAction.setEffectiveWeight(1.0);
    idleAction.play();
  }

  if (walkClip) {
    walkAction = mixer.clipAction(walkClip);
    walkAction.setLoop(THREE.LoopRepeat, Infinity);
    walkAction.enabled = true;
    walkAction.setEffectiveWeight(0.0);
    walkAction.play();
  }

  if (idleAction || walkAction) {
    mixer.update(0);
  }

  const idleRestQuats = new Map<THREE.Bone, THREE.Quaternion>();
  cloned.traverse((obj) => {
    if (isBone(obj)) {
      idleRestQuats.set(obj, obj.quaternion.clone());
    }
  });

  root.updateMatrixWorld(true);
  const minVertexY = measureLowestVertexY(cloned);
  if (Number.isFinite(minVertexY) && Math.abs(minVertexY) > 0.0005 && Math.abs(minVertexY) < 0.5) {
    cloned.position.y -= minVertexY;
    root.updateMatrixWorld(true);
  }

  const handSocket = new THREE.Group();
  handSocket.name = 'hand_socket';
  if (rightHandBone) {
    const handWorldScale = new THREE.Vector3();
    rightHandBone.getWorldScale(handWorldScale);
    handSocket.scale.set(
      1 / Math.max(0.001, handWorldScale.x),
      1 / Math.max(0.001, handWorldScale.y),
      1 / Math.max(0.001, handWorldScale.z),
    );
    rightHandBone.add(handSocket);
  } else {
    handSocket.position.set(0.24, 0.85, 0.16);
    root.add(handSocket);
  }

  if (bodyGltf && !frog && hairGltf && !authored.hasHair) {
    attachHairToHead(
      cloned,
      headBone,
      headEndBone,
      hairGltf,
      hairId,
      hairColor,
      registry,
      shadowsEnabled,
    );
  }

  return {
    root,
    seatPivot,
    isFallback: !bodyGltf,
    mixer,
    idleAction,
    walkAction,
    hipsBone,
    headBone,
    spineBone,
    ...(!bodyGltf ? {} : { armPose: createArmPose([leftArmBone, leftForeArmBone, rightArmBone, rightForeArmBone]) }),
    ...(lateral && yaw ? { relaxedShift: {
      lateral, yaw, spinePose: new THREE.Quaternion(), headPose: new THREE.Quaternion(), applied: false,
    } } : {}),
    leftArmBone,
    leftForeArmBone,
    leftHandBone,
    rightArmBone,
    rightForeArmBone,
    rightHandBone,
    leftFootBone,
    rightFootBone,
    handSocket,
    baseRightArmQuat,
    baseRightForeArmQuat,
    baseLeftArmQuat,
    baseLeftForeArmQuat,
    restRightArmQuat,
    restRightForeArmQuat,
    restLeftArmQuat,
    restLeftForeArmQuat,
    idleRestQuats,
    sourceClips: [...(bodyGltf?.animations ?? [])],
    baseHeadQuat,
    headYawAxisInParent,
    headPitchAxisInParent,
    fallbackLimbs: null,
    heldPropGroup: null,
    headLookYaw: 0,
    waveBlend: 0,
    talkBlend: 0,
    walkWeight: 0,
    wasWalking: false,
    idlePhaseApplied: false,
    currentAnimation: 'idle',
  };
}

export function buildFallbackCharacter(
  appearance: CharacterAppearance | null,
  registry: DisposableRegistry,
  shadowsEnabled = false,
): RiggedCharacter {
  const root = new THREE.Group();
  const skinColor = resolveSkinToneColor(appearance?.skinToneId ?? 'skin_tan');
  const hairColor = resolveHairColor(appearance?.hairColorId ?? 'hair_dark_brown');
  const shirtColor = resolveGarmentColor(appearance?.primaryColorId ?? 'shirt_teal');
  const pantsColor = resolveGarmentColor(appearance?.accentColorId ?? 'shirt_navy');

  const shadowGeo = registry.trackGeometry(new THREE.CircleGeometry(0.28, 16));
  shadowGeo.rotateX(-Math.PI / 2);
  const shadowDisc = new THREE.Mesh(shadowGeo, createContactShadowMaterial(registry, 0.56, -2));
  shadowDisc.position.set(0, 0.012, 0);
  shadowDisc.castShadow = false;
  shadowDisc.receiveShadow = false;
  getUserData(shadowDisc)['hitDisabled'] = true;
  root.add(shadowDisc);

  const hipsBone = new THREE.Bone();
  hipsBone.position.set(0, 0.56, 0);
  root.add(hipsBone);

  const torso = new THREE.Group();
  torso.position.set(0, 0.56, 0);
  root.add(torso);

  const bodyVertexMat = registry.trackMaterial(
    new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.82 }),
  );

  // Merge torso + arms + legs into 1 draw call (<= 2 body meshes + contact shadow disc)
  const chestGeo = new THREE.BoxGeometry(0.32, 0.42, 0.18);
  chestGeo.translate(0, 0.21, 0);
  const leftArmGeo = new THREE.BoxGeometry(0.09, 0.36, 0.09);
  leftArmGeo.translate(-0.21, 0.23, 0);
  const rightArmGeo = new THREE.BoxGeometry(0.09, 0.36, 0.09);
  rightArmGeo.translate(0.21, 0.23, 0);
  const leftLegGeo = new THREE.BoxGeometry(0.11, 0.54, 0.12);
  leftLegGeo.translate(-0.085, -0.29, 0);
  const rightLegGeo = new THREE.BoxGeometry(0.11, 0.54, 0.12);
  rightLegGeo.translate(0.085, -0.29, 0);

  const mergedBodyGeo = registry.trackGeometry(
    mergeColoredParts([
      { geometry: chestGeo, color: shirtColor },
      { geometry: leftArmGeo, color: shirtColor },
      { geometry: rightArmGeo, color: shirtColor },
      { geometry: leftLegGeo, color: pantsColor },
      { geometry: rightLegGeo, color: pantsColor },
    ]),
  );
  const bodyMesh = new THREE.Mesh(mergedBodyGeo, bodyVertexMat);
  bodyMesh.castShadow = shadowsEnabled;
  bodyMesh.receiveShadow = shadowsEnabled;
  torso.add(bodyMesh);

  const headPivot = new THREE.Group();
  headPivot.position.set(0, 0.44, 0);
  torso.add(headPivot);

  const headBone = new THREE.Bone();
  headBone.position.set(0, 0.15, 0);
  headPivot.add(headBone);

  const headMeshGeo = new THREE.BoxGeometry(0.26, 0.26, 0.24);
  headMeshGeo.translate(0, 0.13, 0);
  const hairCapGeo = new THREE.BoxGeometry(0.28, 0.11, 0.26);
  hairCapGeo.translate(0, 0.23, -0.01);
  const mergedHeadGeo = registry.trackGeometry(
    mergeColoredParts([
      { geometry: headMeshGeo, color: skinColor },
      { geometry: hairCapGeo, color: hairColor },
    ]),
  );
  const headMesh = new THREE.Mesh(mergedHeadGeo, bodyVertexMat);
  headMesh.castShadow = shadowsEnabled;
  headMesh.receiveShadow = shadowsEnabled;
  headPivot.add(headMesh);

  const leftArmPivot = new THREE.Group();
  leftArmPivot.position.set(-0.21, 0.39, 0);
  torso.add(leftArmPivot);

  const rightArmPivot = new THREE.Group();
  rightArmPivot.position.set(0.21, 0.39, 0);
  torso.add(rightArmPivot);

  const rightHandBone = new THREE.Bone();
  rightHandBone.position.set(0, -0.34, 0);
  rightArmPivot.add(rightHandBone);

  const handSocket = new THREE.Group();
  handSocket.name = 'hand_socket';
  rightHandBone.add(handSocket);

  const leftLegPivot = new THREE.Group();
  leftLegPivot.position.set(-0.085, 0.56, 0);
  root.add(leftLegPivot);
  const leftFootBone = new THREE.Bone();
  leftFootBone.position.set(0, -0.54, 0);
  leftLegPivot.add(leftFootBone);

  const rightLegPivot = new THREE.Group();
  rightLegPivot.position.set(0.085, 0.56, 0);
  root.add(rightLegPivot);
  const rightFootBone = new THREE.Bone();
  rightFootBone.position.set(0, -0.54, 0);
  rightLegPivot.add(rightFootBone);

  root.updateMatrixWorld(true);

  return {
    root,
    isFallback: true,
    mixer: null,
    idleAction: null,
    walkAction: null,
    hipsBone,
    headBone,
    spineBone: null,
    leftArmBone: null,
    leftForeArmBone: null,
    leftHandBone: null,
    rightArmBone: null,
    rightForeArmBone: null,
    rightHandBone,
    leftFootBone,
    rightFootBone,
    handSocket,
    baseRightArmQuat: null,
    baseRightForeArmQuat: null,
    baseLeftArmQuat: null,
    baseLeftForeArmQuat: null,
    restRightArmQuat: null,
    restRightForeArmQuat: null,
    restLeftArmQuat: null,
    restLeftForeArmQuat: null,
    idleRestQuats: new Map(),
    sourceClips: [],
    baseHeadQuat: headBone.quaternion.clone(),
    headYawAxisInParent: new THREE.Vector3(0, 1, 0),
    headPitchAxisInParent: new THREE.Vector3(1, 0, 0),
    fallbackLimbs: {
      torso,
      headPivot,
      leftArmPivot,
      rightArmPivot,
      leftLegPivot,
      rightLegPivot,
    },
    heldPropGroup: null,
    headLookYaw: 0,
    waveBlend: 0,
    talkBlend: 0,
    walkWeight: 0,
    wasWalking: false,
    idlePhaseApplied: false,
    currentAnimation: 'idle',
  };
}

export function resetCharacterToIdle(char: RiggedCharacter): void {
  if (char.seatPivot) char.seatPivot.position.y = 0;
  char.walkWeight = 0;
  char.wasWalking = false;
  if (char.relaxedShift) char.relaxedShift.applied = false;
  if (char.armPose) char.armPose.applied = false;
  char.headLookYaw = 0;
  char.waveBlend = 0;
  char.talkBlend = 0;
  char.currentAnimation = 'idle';

  if (char.idleAction) {
    char.idleAction.enabled = true;
    char.idleAction.setEffectiveWeight(1);
    char.idleAction.setEffectiveTimeScale(1);
  }
  if (char.walkAction) {
    char.walkAction.enabled = true;
    char.walkAction.setEffectiveWeight(0);
    char.walkAction.time = 0;
  }
  for (const [bone, quat] of char.idleRestQuats) {
    bone.quaternion.copy(quat);
  }
  char.mixer?.update(1e-4);

  if (char.fallbackLimbs) {
    const { torso, headPivot, leftArmPivot, rightArmPivot, leftLegPivot, rightLegPivot } =
      char.fallbackLimbs;
    torso.position.y = 0.56;
    headPivot.rotation.set(0, 0, 0);
    leftArmPivot.rotation.set(0, 0, 0);
    rightArmPivot.rotation.set(0, 0, 0);
    leftLegPivot.rotation.set(0, 0, 0);
    rightLegPivot.rotation.set(0, 0, 0);
  }
}

export function clearHandProp(char: RiggedCharacter): void {
  if (char.heldPropGroup) {
    char.handSocket.remove(char.heldPropGroup);
    char.heldPropGroup = null;
  }
}

export function solveCharacterArmToWorldTarget(
  char: RiggedCharacter,
  side: 'left' | 'right',
  worldTarget: THREE.Vector3,
  blend: number,
  poleDirection?: THREE.Vector3,
  blendFromCurrent = true,
): void {
  const armBone = side === 'right' ? char.rightArmBone : char.leftArmBone;
  const foreArmBone = side === 'right' ? char.rightForeArmBone : char.leftForeArmBone;
  const handBone = side === 'right' ? char.rightHandBone : char.leftHandBone;
  const restArm = side === 'right' ? char.restRightArmQuat : char.restLeftArmQuat;
  const restFore = side === 'right' ? char.restRightForeArmQuat : char.restLeftForeArmQuat;
  solveArmToTarget(
    char.root,
    char.headBone,
    armBone,
    foreArmBone,
    handBone,
    restArm,
    restFore,
    side,
    ({ outward, up, forward, outTarget, outPole }) => {
      outTarget.copy(worldTarget);
      if (poleDirection) {
        outPole.copy(poleDirection);
      } else {
        outPole
          .copy(outward)
          .multiplyScalar(0.65)
          .addScaledVector(up, -0.55)
          .addScaledVector(forward, -0.25);
      }
      return blend;
    },
    blendFromCurrent,
  );
}

export function attachHandProp(
  char: RiggedCharacter,
  propGltf: GLTF,
  targetMaxDim = 0.22,
): void {
  clearHandProp(char);
  const clone = propGltf.scene.clone(true);
  clone.traverse((obj) => {
    getUserData(obj)['hitDisabled'] = true;
    if (obj instanceof THREE.Mesh) {
      obj.castShadow = false;
      obj.receiveShadow = false;
    }
  });

  const box = new THREE.Box3().setFromObject(clone);
  const size = new THREE.Vector3();
  const center = new THREE.Vector3();
  box.getSize(size);
  box.getCenter(center);

  const maxDim = Math.max(size.x, size.y, size.z, 0.001);
  const scale = targetMaxDim / maxDim;

  const holder = new THREE.Group();
  holder.name = 'held_prop_wrapper';
  getUserData(holder)['hitDisabled'] = true;
  clone.scale.setScalar(scale);
  clone.position.set(
    -center.x * scale,
    -center.y * scale + 0.02,
    -center.z * scale + 0.04,
  );
  holder.add(clone);
  char.handSocket.add(holder);
  char.heldPropGroup = holder;
}

// Keep the wrist in front of the chest during a carry. The socket inherits
// wrist roll, so counter-rotate the vessel while the arm moves underneath it.
export function poseCarriedVessel(char: RiggedCharacter, carrying: boolean): void {
  const holder = char.heldPropGroup;
  if (!holder) return;
  if (carrying) {
    if (char.fallbackLimbs) {
      char.fallbackLimbs.rightArmPivot.rotation.x = -1.45;
    } else {
      solveArmToTarget(
        char.root, char.headBone, char.rightArmBone, char.rightForeArmBone, char.rightHandBone,
        char.restRightArmQuat, char.restRightForeArmQuat, 'right',
        ({ shoulderPos, forward, outward, up, scale, outTarget, outPole }) => {
          outTarget.copy(shoulderPos).addScaledVector(forward, 0.25 * scale)
            .addScaledVector(outward, 0.04 * scale).addScaledVector(up, -0.065 * scale);
          outPole.copy(outward).addScaledVector(up, -1);
          return 1;
        }, false,
      );
    }
  }
  char.handSocket.getWorldQuaternion(holder.quaternion).invert();
  holder.quaternion.multiply(char.root.quaternion);
}

function shortestAngle(from: number, to: number): number {
  let diff = (to - from + Math.PI) % (Math.PI * 2);
  if (diff < 0) diff += Math.PI * 2;
  return diff - Math.PI;
}

const _headWorldPos = new THREE.Vector3();
const _yawQuat = new THREE.Quaternion();
const _pitchQuat = new THREE.Quaternion();

export function updateNpcHeadLook(
  char: RiggedCharacter,
  targetWorldPos: THREE.Vector3,
  dt: number,
  reducedMotion = false,
): void {
  if (char.fallbackLimbs) {
    char.root.getWorldPosition(_headWorldPos);
    const dx = targetWorldPos.x - _headWorldPos.x;
    const dz = targetWorldPos.z - _headWorldPos.z;
    const dist = Math.hypot(dx, dz);
    let targetYaw = 0;
    if (!reducedMotion && dist > 0.05 && dist < 4.5) {
      targetYaw = Math.max(-0.55, Math.min(0.55, shortestAngle(char.root.rotation.y, Math.atan2(dx, dz))));
    }
    const blend = reducedMotion ? 1 : 1 - Math.exp(-dt * 6.5);
    char.headLookYaw += (targetYaw - char.headLookYaw) * blend;
    char.fallbackLimbs.headPivot.rotation.y = char.headLookYaw;
    return;
  }

  if (!char.headBone || !char.baseHeadQuat || !char.headYawAxisInParent) return;
  if (reducedMotion) {
    char.headLookYaw = 0;
    return;
  }

  char.root.getWorldPosition(_headWorldPos);
  const dx = targetWorldPos.x - _headWorldPos.x;
  const dz = targetWorldPos.z - _headWorldPos.z;
  const dist = Math.hypot(dx, dz);

  let targetYaw = 0;
  if (dist > 0.05 && dist < 4.5) {
    const relYaw = shortestAngle(char.root.rotation.y, Math.atan2(dx, dz));
    targetYaw = Math.max(-0.55, Math.min(0.55, relYaw));
  }

  const blend = 1 - Math.exp(-dt * 6.5);
  char.headLookYaw += (targetYaw - char.headLookYaw) * blend;

  let pitchAngle = 0;
  if (char.currentAnimation === 'talk') {
    pitchAngle = Math.sin(char.talkBlend * Math.PI * 2) * 0.06;
  }

  if (char.relaxedShift && char.spineBone && Math.abs(char.headLookYaw) > 1e-4) {
    char.spineBone.quaternion.premultiply(_yawQuat.setFromAxisAngle(char.relaxedShift.yaw, char.headLookYaw * 0.22));
  }
  _yawQuat.setFromAxisAngle(char.headYawAxisInParent, char.headLookYaw);
  if (pitchAngle !== 0 && char.headPitchAxisInParent) {
    _pitchQuat.setFromAxisAngle(char.headPitchAxisInParent, pitchAngle);
    _yawQuat.multiply(_pitchQuat);
  }

  if (char.idleAction) {
    char.headBone.quaternion.premultiply(_yawQuat);
  } else {
    char.headBone.quaternion.copy(_yawQuat).multiply(char.baseHeadQuat);
  }
}

export function updateCharacterAnimation(
  char: RiggedCharacter,
  dt: number,
  elapsedSec: number,
  animation: TownStageAnimation,
  idlePhaseOffset: number,
  reducedMotion = false,
): void {
  char.currentAnimation = animation;
  const isWalking = animation === 'walk';

  if (reducedMotion) {
    resetCharacterToIdle(char);
    char.currentAnimation = animation;
    if (char.fallbackLimbs && animation === 'wave') {
      char.fallbackLimbs.rightArmPivot.rotation.z = 2.35;
    }
    return;
  }

  if (char.fallbackLimbs) {
    const { torso, leftArmPivot, rightArmPivot, leftLegPivot, rightLegPivot } = char.fallbackLimbs;
    char.walkWeight = isWalking
      ? Math.min(1, char.walkWeight + dt / WALK_CROSSFADE_IN_SEC)
      : Math.max(0, char.walkWeight - dt / WALK_CROSSFADE_OUT_SEC);

    const stride = Math.sin(elapsedSec * 9.0 + idlePhaseOffset) * 0.55 * char.walkWeight;
    leftLegPivot.rotation.x = stride;
    rightLegPivot.rotation.x = -stride;
    leftArmPivot.rotation.x = -stride * 0.7;
    torso.position.y = 0.56 + Math.abs(Math.sin(elapsedSec * 9.0)) * 0.025 * char.walkWeight;

    if (animation === 'wave') {
      char.waveBlend = Math.min(1, char.waveBlend + dt / 0.18);
      rightArmPivot.rotation.z = 2.35 * char.waveBlend + Math.sin(elapsedSec * 8.5) * 0.28 * char.waveBlend;
      rightArmPivot.rotation.x = 0.15 * char.waveBlend;
    } else if (animation === 'talk') {
      char.waveBlend = Math.max(0, char.waveBlend - dt / 0.2);
      char.talkBlend = Math.min(1, char.talkBlend + dt / 0.2);
      rightArmPivot.rotation.z = 0.18 * char.talkBlend;
      rightArmPivot.rotation.x = (-0.55 + Math.sin(elapsedSec * 5.2) * 0.22) * char.talkBlend;
      leftArmPivot.rotation.x = (-0.35 + Math.cos(elapsedSec * 4.4) * 0.15) * char.talkBlend;
    } else {
      char.waveBlend = Math.max(0, char.waveBlend - dt / 0.2);
      char.talkBlend = Math.max(0, char.talkBlend - dt / 0.2);
      rightArmPivot.rotation.z = 0;
      rightArmPivot.rotation.x = stride * 0.7;
    }
    return;
  }

  if (!char.idlePhaseApplied && char.idleAction) {
    const dur = char.idleAction.getClip().duration || IDLE_CLIP_DURATION;
    char.idleAction.time = ((idlePhaseOffset % dur) + dur) % dur;
    char.idlePhaseApplied = true;
  }

  const walkAction = char.walkAction;
  const canWalk = isWalking && walkAction !== null;
  if (isWalking && walkAction && !char.wasWalking && char.walkWeight <= 0.02) {
    walkAction.time = 0;
  }
  char.wasWalking = canWalk;

  char.walkWeight = canWalk
    ? Math.min(1, char.walkWeight + dt / WALK_CROSSFADE_IN_SEC)
    : Math.max(0, char.walkWeight - dt / WALK_CROSSFADE_OUT_SEC);

  if (char.idleAction) {
    char.idleAction.enabled = true;
    char.idleAction.setEffectiveWeight(walkAction ? 1 - char.walkWeight : 1);
  }
  if (walkAction) {
    walkAction.enabled = true;
    walkAction.setEffectiveWeight(char.walkWeight);
  }
  // Restore the previous mixer pose before applying procedural rotations.
  // Three skips unchanged tracks, so accumulating on a static bone would drift.
  const shift = char.relaxedShift;
  if (shift?.applied) {
    char.spineBone?.quaternion.copy(shift.spinePose);
    char.headBone?.quaternion.copy(shift.headPose);
    shift.applied = false;
  }
  restoreArmPose(char.armPose);
  char.mixer?.update(dt);
  captureArmPose(char.armPose);
  if (shift && char.spineBone) {
    shift.spinePose.copy(char.spineBone.quaternion);
    if (char.headBone) shift.headPose.copy(char.headBone.quaternion);
    shift.applied = true;
    if (animation === 'idle') {
      const angle = Math.sin(elapsedSec * 1.15 + idlePhaseOffset) * 0.036 * (1 - char.walkWeight);
      char.spineBone.quaternion.premultiply(_yawQuat.setFromAxisAngle(shift.lateral, angle));
    }
  }

  char.waveBlend = animation === 'wave'
    ? Math.min(1, char.waveBlend + dt / 0.2)
    : Math.max(0, char.waveBlend - dt / 0.24);
  char.talkBlend = animation === 'talk' && !isWalking
    ? Math.min(1, char.talkBlend + dt / 0.22)
    : Math.max(0, char.talkBlend - dt / 0.26);

  if (char.waveBlend > 0.001) {
    const wave = Math.sin(elapsedSec * 8.5);
    const bob = Math.cos(elapsedSec * 8.5);
    solveArmToTarget(
      char.root,
      char.headBone,
      char.rightArmBone,
      char.rightForeArmBone,
      char.rightHandBone,
      char.restRightArmQuat,
      char.restRightForeArmQuat,
      'right',
      ({ headPos, forward, right, up, scale, outTarget, outPole }) => {
        outTarget
          .copy(headPos)
          .addScaledVector(right, (0.2 + wave * 0.075) * scale)
          .addScaledVector(forward, 0.14 * scale)
          .addScaledVector(up, (-0.02 + bob * 0.025) * scale);
        outPole.copy(right).multiplyScalar(0.9).addScaledVector(up, -0.3).addScaledVector(forward, 0.25);
        return char.waveBlend;
      },
      true,
    );
    return;
  }

  const idleInfluence = 1 - char.walkWeight;
  if (char.talkBlend > 0.001 && idleInfluence > 0.01) {
    const sway = Math.sin(elapsedSec * 4.6);
    const lift = Math.cos(elapsedSec * 3.4);
    solveArmToTarget(
      char.root,
      char.headBone,
      char.rightArmBone,
      char.rightForeArmBone,
      char.rightHandBone,
      char.restRightArmQuat,
      char.restRightForeArmQuat,
      'right',
      ({ headPos, forward, right, up, scale, outTarget, outPole }) => {
        outTarget
          .copy(headPos)
          .addScaledVector(forward, 0.21 * scale)
          .addScaledVector(right, (0.15 + sway * 0.045) * scale)
          .addScaledVector(up, (-0.24 + lift * 0.028) * scale);
        outPole.copy(right).multiplyScalar(0.8).addScaledVector(up, -0.5).addScaledVector(forward, 0.25);
        return char.talkBlend * 0.78 * idleInfluence;
      },
      true,
    );
    if (char.leftArmBone && char.leftForeArmBone && char.leftHandBone) {
      solveArmToTarget(
        char.root,
        char.headBone,
        char.leftArmBone,
        char.leftForeArmBone,
        char.leftHandBone,
        char.restLeftArmQuat,
        char.restLeftForeArmQuat,
        'left',
        ({ headPos, forward, right, up, scale, outTarget, outPole }) => {
          outTarget
            .copy(headPos)
            .addScaledVector(forward, 0.16 * scale)
            .addScaledVector(right, (-0.17 - sway * 0.025) * scale)
            .addScaledVector(up, (-0.29 - lift * 0.02) * scale);
          outPole.copy(right).multiplyScalar(-0.75).addScaledVector(up, -0.55).addScaledVector(forward, 0.25);
          return char.talkBlend * 0.42 * idleInfluence;
        },
        true,
      );
    }
  }
}
