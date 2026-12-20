import type { TownActionRequest } from '@coqui/contracts';
import * as THREE from 'three';
import type { AnimalPropController } from './animal-motion.ts';
import { layoutPointToWorld } from './raycast.ts';
import {
  resetCharacterToIdle,
  type RiggedCharacter,
  solveCharacterArmToWorldTarget,
} from './rigging.ts';
import { computeParentSpaceAxis } from './rigging-clips.ts';
import type { BuiltPropEntry, BuiltScene } from './room-builder.ts';
import type { ActorState } from './stage-helpers.ts';
import { type DynamicItemEntry, resolveStagePropEntry } from './stage-items.ts';
import { resolveHouseActionKind, type BoundActionClip, type HouseActionKind } from './town-action-catalog.ts';
import {
  ambientEnvelope,
  ambientTargetInfo,
  applyAmbientFallbackPose,
  applyAmbientVerbPose,
  isAmbientKind,
} from './town-ambient-verb-poses.ts';
import { getUserData, isMesh, type StageSceneDescriptor, type StageVec3 } from './types.ts';

export interface ActorDimensions {
  readonly height: number;
  readonly hipsY: number;
  readonly shoulderY: number;
  readonly headY: number;
  readonly armLength: number;
  readonly scale: number;
}

export interface ResolvedTargetInfo {
  readonly contactPos: StageVec3;
  readonly approachPos: StageVec3 | null;
  readonly facingPos: StageVec3;
  readonly hasSurface: boolean;
  readonly preferredYaw: number | null;
  readonly cushionFrontZ?: number;
}

export interface LegBones {
  readonly leftUpLeg: THREE.Bone | null;
  readonly rightUpLeg: THREE.Bone | null;
  readonly leftLeg: THREE.Bone | null;
  readonly rightLeg: THREE.Bone | null;
}

export interface SeatedPostureState {
  readonly pivotY: number;
  readonly seatKind: 'sit' | 'bedtime';
  readonly position: StageVec3;
  readonly yaw: number;
  readonly contactPos: StageVec3;
  readonly facingPos: StageVec3 | null;
  readonly actorHeight: number;
  readonly actorDims: ActorDimensions;
  readonly legBones: LegBones;
}

export interface ActionPoseFrameInput {
  readonly kind: HouseActionKind;
  readonly request: TownActionRequest;
  readonly actor: ActorState;
  readonly partner: ActorState | null;
  readonly actorSeated: SeatedPostureState | null;
  readonly partnerSeated: SeatedPostureState | null;
  readonly startActorPos: StageVec3;
  readonly startActorYaw: number;
  readonly targetInfo: ResolvedTargetInfo;
  readonly actorDims: ActorDimensions;
  readonly partnerDims: ActorDimensions | null;
  readonly legBones: LegBones;
  readonly boundClip: BoundActionClip | null;
  readonly mixerAction: THREE.AnimationAction | null;
  readonly builtScene: BuiltScene | null;
  readonly extraRestQuats: WeakMap<THREE.Bone, THREE.Quaternion>;
  /** Seconds the action has run (0 under reduced motion): the time base of looping ambient verbs. */
  readonly cycleSec?: number;
}

const _vecA = new THREE.Vector3();
const _vecB = new THREE.Vector3();
const _vecC = new THREE.Vector3();
const _quatA = new THREE.Quaternion();

export function clampValue(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t;
}

function shortestAngle(from: number, to: number): number {
  let diff = (to - from + Math.PI) % (Math.PI * 2);
  if (diff < 0) diff += Math.PI * 2;
  return diff - Math.PI;
}

function isDescendantOf(obj: THREE.Object3D, ancestor: THREE.Object3D): boolean {
  let ptr: THREE.Object3D | null = obj;
  while (ptr) {
    if (ptr === ancestor) return true;
    ptr = ptr.parent;
  }
  return false;
}

export function resolveAnimalEntry(
  builtScene: BuiltScene | null,
  id: string,
): { readonly animal: AnimalPropController; readonly prop: BuiltPropEntry | null } | null {
  if (!builtScene) return null;
  for (const prop of builtScene.props) {
    if (!prop.animal) continue;
    if (
      prop.animal.id === id ||
      prop.spec.id === id ||
      prop.spec.itemId === id ||
      prop.spec.touchAreaId === id ||
      prop.animal.kind === id
    ) {
      return { animal: prop.animal, prop };
    }
  }
  const direct = builtScene.animals.find((a) => a.id === id || a.kind === id);
  return direct ? { animal: direct, prop: null } : null;
}

export function measureRigDimensions(rig: RiggedCharacter): ActorDimensions {
  rig.root.updateMatrixWorld(true);
  const rootPos = new THREE.Vector3();
  rig.root.getWorldPosition(rootPos);
  const box = new THREE.Box3();
  const meshBox = new THREE.Box3();

  rig.root.traverse((obj) => {
    if (!isMesh(obj) || !obj.visible) return;
    const ud = getUserData(obj);
    if (ud['isHitProxy'] === true || ud['hitDisabled'] === true) return;
    if (rig.heldPropGroup && isDescendantOf(obj, rig.heldPropGroup)) return;
    meshBox.setFromObject(obj);
    if (!meshBox.isEmpty()) {
      box.union(meshBox);
    }
  });

  const height = box.isEmpty() ? 1.25 : Math.max(0.85, Math.min(2.1, box.max.y - box.min.y));
  const worldPos = new THREE.Vector3();

  let hipsY = height * 0.5;
  if (rig.hipsBone) {
    rig.hipsBone.getWorldPosition(worldPos);
    const rel = worldPos.y - rootPos.y;
    if (rel > 0.2 && rel < height) hipsY = rel;
  }

  let shoulderY = height * 0.78;
  if (rig.rightArmBone) {
    rig.rightArmBone.getWorldPosition(worldPos);
    const rel = worldPos.y - rootPos.y;
    if (rel > hipsY && rel < height) shoulderY = rel;
  }

  let headY = height * 0.88;
  if (rig.headBone) {
    rig.headBone.getWorldPosition(worldPos);
    const rel = worldPos.y - rootPos.y;
    if (rel > hipsY && rel <= height + 0.1) headY = rel;
  }

  let armLength = height * 0.36;
  if (rig.rightArmBone && rig.rightForeArmBone && rig.rightHandBone) {
    const s = new THREE.Vector3();
    const e = new THREE.Vector3();
    const h = new THREE.Vector3();
    rig.rightArmBone.getWorldPosition(s);
    rig.rightForeArmBone.getWorldPosition(e);
    rig.rightHandBone.getWorldPosition(h);
    const len = s.distanceTo(e) + e.distanceTo(h);
    if (len > 0.15 && len < 1.2) armLength = len;
  }

  return {
    height,
    hipsY,
    shoulderY,
    headY,
    armLength,
    scale: Math.max(0.75, Math.min(1.5, height / 1.25)),
  };
}

function findBoneByCandidates(root: THREE.Object3D, names: readonly string[]): THREE.Bone | null {
  for (const name of names) {
    const obj = root.getObjectByName(name);
    if (obj instanceof THREE.Bone) return obj;
  }
  return null;
}

export function resolveLegBones(rig: RiggedCharacter): LegBones {
  if (rig.isFallback) {
    return { leftUpLeg: null, rightUpLeg: null, leftLeg: null, rightLeg: null };
  }
  return {
    leftUpLeg: findBoneByCandidates(rig.root, ['LeftUpLeg', 'mixamorigLeftUpLeg']),
    rightUpLeg: findBoneByCandidates(rig.root, ['RightUpLeg', 'mixamorigRightUpLeg']),
    leftLeg: findBoneByCandidates(rig.root, ['LeftLeg', 'mixamorigLeftLeg']),
    rightLeg: findBoneByCandidates(rig.root, ['RightLeg', 'mixamorigRightLeg']),
  };
}

export function recordLegRestQuats(
  rig: RiggedCharacter,
  legs: LegBones,
  extraRestQuats: WeakMap<THREE.Bone, THREE.Quaternion>,
): void {
  for (const bone of [legs.leftUpLeg, legs.rightUpLeg, legs.leftLeg, legs.rightLeg]) {
    if (bone && !extraRestQuats.has(bone)) {
      const fromIdle = rig.idleRestQuats.get(bone);
      extraRestQuats.set(bone, (fromIdle ?? bone.quaternion).clone());
    }
  }
}

function applyBoneAxisRotation(
  rigRoot: THREE.Object3D,
  bone: THREE.Bone | null,
  restQuat: THREE.Quaternion | undefined,
  axisX: number,
  axisY: number,
  axisZ: number,
  angle: number,
): void {
  if (!bone || !restQuat) return;
  const rootQuat = new THREE.Quaternion();
  rigRoot.getWorldQuaternion(rootQuat);
  bone.quaternion.copy(restQuat);
  rigRoot.updateMatrixWorld(true);
  const axis = computeParentSpaceAxis(rootQuat, bone, axisX, axisY, axisZ);
  if (!axis) return;
  _quatA.setFromAxisAngle(axis, angle);
  bone.quaternion.copy(_quatA).multiply(restQuat);
}

export function resolveActionTargetInfo(params: {
  readonly request: TownActionRequest;
  readonly descriptor: StageSceneDescriptor | null;
  readonly builtScene: BuiltScene | null;
  readonly actors: ReadonlyMap<string, ActorState>;
  readonly dynamicItems: ReadonlyMap<string, DynamicItemEntry>;
  readonly actorState: ActorState | null;
  readonly partnerState: ActorState | null;
}): ResolvedTargetInfo {
  const { request, descriptor, builtScene, actors, dynamicItems, actorState, partnerState } = params;
  const target = request.target;
  const anchorForId = (id: string) => descriptor?.interactionAnchors?.[id] ?? null;
  const smartSpot = target?.kind === 'spot' ? descriptor?.smartSpots?.[target.id] : undefined;
  if (smartSpot) {
    const dims = actorState ? measureRigDimensions(actorState.rig) : null;
    return ambientTargetInfo(smartSpot, resolveHouseActionKind(request.action), dims?.headY ?? 1.5);
  }

  if (target?.kind === 'spot' || target?.kind === 'item') {
    const anchor = anchorForId(target.id);
    const dyn = dynamicItems.get(target.id);
    const prop =
      builtScene && descriptor
        ? resolveStagePropEntry(builtScene, descriptor, target.id, { allowInactiveAlias: true })?.prop ?? null
        : null;
    const spot = descriptor?.spots[target.id] ?? null;

    if (anchor) {
      const dx = anchor.facing.x - anchor.contact.x;
      const dz = anchor.facing.z - anchor.contact.z;
      const yaw = Math.hypot(dx, dz) > 0.02 ? Math.atan2(dx, dz) : (prop?.spec.rotationY ?? null);
      return {
        contactPos: { ...anchor.contact },
        ...(anchor.kind === 'seat' && prop?.spec.modelId === 'prop_sofa'
          ? { cushionFrontZ: prop.spec.bounds3d.maxZ } : {}),
        approachPos: { ...anchor.approach },
        facingPos: { ...anchor.facing },
        hasSurface: true,
        preferredYaw: yaw,
      };
    }
    if (dyn) {
      return {
        contactPos: { ...dyn.position },
        approachPos: null,
        facingPos: { ...dyn.position },
        hasSurface: true,
        preferredYaw: null,
      };
    }
    if (prop) {
      return {
        contactPos: {
          x: prop.spec.faceTarget.x + prop.group.position.x,
          y: prop.spec.bounds3d.maxY + prop.group.position.y,
          z: prop.spec.faceTarget.z + prop.group.position.z,
        },
        approachPos: prop.spec.walkTo ? { ...prop.spec.walkTo } : null,
        facingPos: { ...prop.spec.faceTarget },
        hasSurface: true,
        preferredYaw: prop.spec.rotationY,
      };
    }
    if (spot) {
      return {
        contactPos: { ...spot.position },
        approachPos: null,
        facingPos: { ...spot.position },
        hasSurface: true,
        preferredYaw: null,
      };
    }
  }

  if (target?.kind === 'actor') {
    const targetActor = actors.get(target.id);
    if (targetActor) {
      const dims = measureRigDimensions(targetActor.rig);
      const pos = {
        x: targetActor.position.x,
        y: targetActor.position.y + dims.shoulderY * 0.85,
        z: targetActor.position.z,
      };
      return { contactPos: pos, approachPos: null, facingPos: pos, hasSurface: false, preferredYaw: null };
    }
  }

  if (target?.kind === 'animal') {
    const entry = resolveAnimalEntry(builtScene, target.id);
    if (entry) {
      const pos = entry.animal.getWorldPosition();
      return { contactPos: pos, approachPos: null, facingPos: pos, hasSurface: false, preferredYaw: null };
    }
  }

  if (target?.kind === 'point' && descriptor && builtScene) {
    const xz = layoutPointToWorld(descriptor.floorSpace, target.point, 0);
    const pos = { x: xz.x, y: builtScene.getFloorY(xz.x, xz.z), z: xz.z };
    return { contactPos: pos, approachPos: null, facingPos: pos, hasSurface: true, preferredYaw: null };
  }

  if (partnerState) {
    const dims = measureRigDimensions(partnerState.rig);
    const pos = {
      x: partnerState.position.x,
      y: partnerState.position.y + dims.shoulderY * 0.85,
      z: partnerState.position.z,
    };
    return { contactPos: pos, approachPos: null, facingPos: pos, hasSurface: false, preferredYaw: null };
  }

  if (request.vessel) {
    const anchor = anchorForId(request.vessel.id);
    const dyn = dynamicItems.get(request.vessel.id);
    if (anchor) {
      return {
        contactPos: { ...anchor.contact },
        approachPos: { ...anchor.approach },
        facingPos: { ...anchor.facing },
        hasSurface: true,
        preferredYaw: null,
      };
    }
    if (dyn) {
      return {
        contactPos: { ...dyn.position },
        approachPos: null,
        facingPos: { ...dyn.position },
        hasSurface: true,
        preferredYaw: null,
      };
    }
  }

  const basePos = actorState?.position ?? { x: 0, y: 0, z: 0 };
  const baseYaw = actorState?.yaw ?? 0;
  const ahead = {
    x: basePos.x + Math.sin(baseYaw) * 0.4,
    y: basePos.y + 0.7,
    z: basePos.z + Math.cos(baseYaw) * 0.4,
  };
  return { contactPos: ahead, approachPos: null, facingPos: ahead, hasSurface: false, preferredYaw: null };
}

function bendRigLegs(
  rig: RiggedCharacter,
  legBones: LegBones,
  extraRestQuats: WeakMap<THREE.Bone, THREE.Quaternion>,
  factor: number,
): void {
  if (legBones.leftUpLeg) {
    applyBoneAxisRotation(rig.root, legBones.leftUpLeg, extraRestQuats.get(legBones.leftUpLeg), 1, 0, 0, -factor);
  }
  if (legBones.rightUpLeg) {
    applyBoneAxisRotation(rig.root, legBones.rightUpLeg, extraRestQuats.get(legBones.rightUpLeg), 1, 0, 0, -factor);
  }
  if (legBones.leftLeg) {
    applyBoneAxisRotation(rig.root, legBones.leftLeg, extraRestQuats.get(legBones.leftLeg), 1, 0, 0, factor);
  }
  if (legBones.rightLeg) {
    applyBoneAxisRotation(rig.root, legBones.rightLeg, extraRestQuats.get(legBones.rightLeg), 1, 0, 0, factor);
  }
}

function applySeatedRootTransform(actor: ActorState, seated: SeatedPostureState): void {
  actor.position = { ...seated.position };
  actor.yaw = seated.yaw;
  actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
  if (seated.seatKind === 'bedtime') {
    actor.rig.root.rotation.order = 'YXZ';
    actor.rig.root.rotation.set(-Math.PI * 0.48, actor.yaw, 0);
  } else {
    actor.rig.root.rotation.order = 'XYZ';
    actor.rig.root.rotation.set(0, actor.yaw, 0);
  }
}

function restHandsOnLap(actor: ActorState, dims: ActorDimensions, ease: number): void {
  const { rig, position } = actor;
  const hipY = position.y + (rig.seatPivot?.position.y ?? 0) + dims.hipsY;
  for (const side of ['right', 'left'] as const) {
    const lapTarget = _vecC.set(side === 'right' ? -0.12 : 0.12, 0.1, 0.2)
      .multiplyScalar(dims.scale).applyQuaternion(rig.root.quaternion)
      .add(_vecA.set(position.x, hipY, position.z));
    solveCharacterArmToWorldTarget(rig, side, lapTarget, ease);
  }
}

function applySeatedRigPosture(
  actor: ActorState,
  seated: SeatedPostureState,
  extraRestQuats: WeakMap<THREE.Bone, THREE.Quaternion>,
  includeRestArm: boolean,
): void {
  const { rig } = actor;
  if (rig.seatPivot) rig.seatPivot.position.y = seated.pivotY;
  if (rig.fallbackLimbs) {
    if (seated.seatKind === 'sit') {
      rig.fallbackLimbs.leftLegPivot.rotation.x = -Math.PI * 0.45;
      rig.fallbackLimbs.rightLegPivot.rotation.x = -Math.PI * 0.45;
      if (includeRestArm) {
        rig.fallbackLimbs.leftArmPivot.rotation.x = -0.35;
        rig.fallbackLimbs.rightArmPivot.rotation.x = -0.35;
      }
    }
    return;
  }

  rig.root.updateMatrixWorld(true);
  if (seated.seatKind === 'sit') {
    bendRigLegs(rig, seated.legBones, extraRestQuats, Math.PI / 2);
    if (includeRestArm) restHandsOnLap(actor, seated.actorDims, 1);
  } else if (includeRestArm) {
    const right = _vecB.set(-1, 0, 0).applyQuaternion(rig.root.quaternion).normalize();
    const restTarget = _vecC
      .set(actor.position.x, actor.position.y + 0.15 * seated.actorDims.scale, actor.position.z)
      .addScaledVector(right, 0.16 * seated.actorDims.scale);
    solveCharacterArmToWorldTarget(rig, 'right', restTarget, 0.35, undefined, false);
  }
}

function applySeatedHeadTurnToward(
  actor: ActorState,
  targetPos: StageVec3,
  blend = 1,
): void {
  const dx = targetPos.x - actor.position.x;
  const dz = targetPos.z - actor.position.z;
  if (Math.hypot(dx, dz) <= 0.02) return;
  const relYaw = clampValue(shortestAngle(actor.yaw, Math.atan2(dx, dz)), -0.65, 0.65) * blend;
  if (actor.rig.fallbackLimbs) {
    actor.rig.fallbackLimbs.headPivot.rotation.y = relYaw;
    return;
  }
  if (actor.rig.headBone && actor.rig.headYawAxisInParent) {
    _quatA.setFromAxisAngle(actor.rig.headYawAxisInParent, relYaw);
    actor.rig.headBone.quaternion.premultiply(_quatA);
  }
}

export function applyIdleSeatedPose(
  actor: ActorState,
  seated: SeatedPostureState,
  extraRestQuats: WeakMap<THREE.Bone, THREE.Quaternion>,
): void {
  applySeatedRootTransform(actor, seated);
  resetCharacterToIdle(actor.rig);
  if (actor.rig.mixer) {
    actor.rig.mixer.update(0);
  }
  applySeatedRigPosture(actor, seated, extraRestQuats, true);
}

function applyFallbackPose(input: ActionPoseFrameInput, t: number, bell: number, ease: number): void {
  const { kind, actor, partner, actorSeated, partnerSeated, targetInfo, actorDims } = input;
  const limbs = actor.rig.fallbackLimbs;
  if (!limbs) return;
  if (isAmbientKind(kind)) {
    applyAmbientFallbackPose(kind, actor.rig, ambientEnvelope(input.request.mode === 'sustained', t, bell), input.cycleSec ?? 0);
    return;
  }

  if (actorSeated && kind !== 'sit' && kind !== 'bedtime' && kind !== 'stand') {
    if (actorSeated.seatKind === 'sit') {
      limbs.leftLegPivot.rotation.x = -Math.PI * 0.45;
      limbs.rightLegPivot.rotation.x = -Math.PI * 0.45;
    }
  }

  if (kind === 'sit') {
    limbs.leftLegPivot.rotation.x = -Math.PI * 0.45 * ease;
    limbs.rightLegPivot.rotation.x = -Math.PI * 0.45 * ease;
    limbs.leftArmPivot.rotation.x = -0.35 * ease;
    limbs.rightArmPivot.rotation.x = -0.35 * ease;
  } else if (kind === 'stand') {
    const bend = 1 - ease;
    limbs.leftLegPivot.rotation.x = -Math.PI * 0.45 * bend;
    limbs.rightLegPivot.rotation.x = -Math.PI * 0.45 * bend;
  } else if (kind === 'drink' || kind === 'eatGuineo') {
    limbs.rightArmPivot.rotation.x = -1.95 * bell;
    limbs.headPivot.rotation.x = (kind === 'drink' ? -0.22 : 0.1 * Math.sin(t * Math.PI * 3)) * bell;
  } else if (kind === 'handOff') {
    if (actorSeated && partner) {
      applySeatedHeadTurnToward(actor, partner.position, bell);
    }
    limbs.rightArmPivot.rotation.x = -1.3 * bell;
    if (partner?.rig.fallbackLimbs) {
      resetCharacterToIdle(partner.rig);
      if (partnerSeated?.seatKind === 'sit') {
        partner.rig.fallbackLimbs.leftLegPivot.rotation.x = -Math.PI * 0.45;
        partner.rig.fallbackLimbs.rightLegPivot.rotation.x = -Math.PI * 0.45;
      }
      if (partnerSeated) {
        applySeatedHeadTurnToward(partner, actor.position, bell);
      }
      partner.rig.fallbackLimbs.rightArmPivot.rotation.x = -1.3 * bell;
    }
  } else if (kind === 'washHands') {
    const scrub = Math.sin(t * Math.PI * 6) * 0.14 * bell;
    limbs.rightArmPivot.rotation.x = -1.1 * bell;
    limbs.leftArmPivot.rotation.x = -1.1 * bell;
    limbs.rightArmPivot.rotation.z = scrub;
    limbs.leftArmPivot.rotation.z = -scrub;
  } else if (kind === 'pickup' || kind === 'water') {
    limbs.rightArmPivot.rotation.x = (kind === 'water' ? -1.15 : -1.05) * bell;
    limbs.torso.rotation.x = targetInfo.contactPos.y < actorDims.hipsY ? 0.22 * bell : 0;
  }
}

export function applyActionPoseFrame(input: ActionPoseFrameInput, progress: number): void {
  const {
    kind,
    actor,
    partner,
    actorSeated,
    partnerSeated,
    startActorPos,
    startActorYaw,
    targetInfo,
    actorDims,
    partnerDims,
    legBones,
    boundClip,
    mixerAction,
    builtScene,
    extraRestQuats,
  } = input;

  const t = clampValue(progress, 0, 1);
  const bell = Math.sin(Math.PI * t);
  const ease = t * t * (3 - 2 * t);

  let pivotY = 0;
  if (kind === 'sit') {
    const seat = targetInfo.contactPos;
    const floorY = builtScene?.getFloorY(seat.x, seat.z) ?? startActorPos.y;
    // The living-room GLB cushion peaks 8 cm above the authored contact.
    // Place the bent thigh on the surface and the shin outside its front.
    const front = targetInfo.cushionFrontZ;
    const surface = seat.y + (front === undefined ? 0 : 0.08);
    const hipHeight = surface + 0.135 * actorDims.scale;
    const rootY = Math.max(floorY, hipHeight - actorDims.hipsY);
    // Low chairs need a small visual drop for tall rigs while the actor
    // origin and its picking/navigation proxy remain above the floor.
    pivotY = (hipHeight - actorDims.hipsY - rootY) * ease;
    const seatZ = front === undefined ? seat.z :
      Math.max(seat.z, front - 0.27 * actorDims.hipsY);
    actor.position = {
      x: lerp(startActorPos.x, seat.x, ease),
      y: lerp(startActorPos.y, rootY, ease),
      z: lerp(startActorPos.z, seatZ, ease),
    };
    const desiredYaw = targetInfo.preferredYaw ?? startActorYaw;
    actor.yaw = startActorYaw + shortestAngle(startActorYaw, desiredYaw) * ease;
    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    actor.rig.root.rotation.order = 'XYZ';
    actor.rig.root.rotation.set(0, actor.yaw, 0);
  } else if (kind === 'bedtime') {
    const bed = targetInfo.contactPos;
    actor.position = {
      x: lerp(startActorPos.x, bed.x, ease),
      y: lerp(startActorPos.y, bed.y + 0.09 * actorDims.scale, ease),
      z: lerp(startActorPos.z, bed.z, ease),
    };
    const desiredYaw = targetInfo.preferredYaw ?? startActorYaw;
    actor.yaw = startActorYaw + shortestAngle(startActorYaw, desiredYaw) * ease;
    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    actor.rig.root.rotation.order = 'YXZ';
    actor.rig.root.rotation.set(-Math.PI * 0.48 * ease, actor.yaw, 0);
  } else if (kind === 'stand') {
    const standDest = targetInfo.approachPos ?? actor.snapshotPosition ?? {
      x: startActorPos.x,
      y: builtScene ? builtScene.getFloorY(startActorPos.x, startActorPos.z) : 0,
      z: startActorPos.z,
    };
    const floorY = builtScene ? builtScene.getFloorY(standDest.x, standDest.z) : standDest.y;
    actor.position = {
      x: lerp(startActorPos.x, standDest.x, ease),
      y: lerp(startActorPos.y, floorY, ease),
      z: lerp(startActorPos.z, standDest.z, ease),
    };
    actor.rig.root.position.set(actor.position.x, actor.position.y, actor.position.z);
    actor.rig.root.rotation.order = 'XYZ';
    actor.rig.root.rotation.set(0, actor.yaw, 0);
  } else if (kind === 'handOff' && partner) {
    if (actorSeated) {
      applySeatedRootTransform(actor, actorSeated);
    }
    if (partnerSeated) {
      applySeatedRootTransform(partner, partnerSeated);
    }
    const dx = partner.position.x - actor.position.x;
    const dz = partner.position.z - actor.position.z;
    if (Math.hypot(dx, dz) > 0.02) {
      if (!actorSeated) {
        actor.yaw = Math.atan2(dx, dz);
        actor.rig.root.rotation.y = actor.yaw;
      }
      if (!partnerSeated) {
        partner.yaw = Math.atan2(-dx, -dz);
        partner.rig.root.rotation.y = partner.yaw;
      }
    }
  } else if (actorSeated) {
    applySeatedRootTransform(actor, actorSeated);
  } else {
    const dx = targetInfo.facingPos.x - actor.position.x;
    const dz = targetInfo.facingPos.z - actor.position.z;
    if (Math.hypot(dx, dz) > 0.02) {
      actor.yaw = Math.atan2(dx, dz);
      actor.rig.root.rotation.y = actor.yaw;
    }
  }

  const computeHandOffMidTarget = (): THREE.Vector3 | null => {
    if (!partner) return null;
    const pDims = partnerDims ?? actorDims;
    const midY =
      (actor.position.y + actorDims.shoulderY + (partner.position.y + pDims.shoulderY)) * 0.5 -
      0.14 * Math.min(actorDims.scale, pDims.scale);
    return _vecC.set(
      (actor.position.x + partner.position.x) * 0.5,
      midY,
      (actor.position.z + partner.position.z) * 0.5,
    );
  };

  if (mixerAction && boundClip && actor.rig.mixer) {
    mixerAction.time = clampValue(t * boundClip.durationSec, 0, boundClip.durationSec);
    actor.rig.mixer.update(0);
    if (actor.rig.seatPivot) actor.rig.seatPivot.position.y = actorSeated?.pivotY ?? pivotY;
    if (actorSeated?.seatKind === 'sit' && kind !== 'sit' && kind !== 'bedtime' && kind !== 'stand') {
      actor.rig.root.updateMatrixWorld(true);
      bendRigLegs(actor.rig, actorSeated.legBones, extraRestQuats, Math.PI / 2);
    }
    if (kind === 'handOff' && partner && partnerSeated) {
      resetCharacterToIdle(partner.rig);
      if (partner.rig.mixer) partner.rig.mixer.update(0);
      applySeatedRigPosture(partner, partnerSeated, extraRestQuats, false);
      applySeatedHeadTurnToward(partner, actor.position, bell);
      const midTarget = computeHandOffMidTarget();
      if (midTarget) {
        if (partner.rig.fallbackLimbs) {
          partner.rig.fallbackLimbs.rightArmPivot.rotation.x = -1.3 * bell;
        } else {
          solveCharacterArmToWorldTarget(partner.rig, 'right', midTarget, bell, undefined, false);
        }
      }
    }
    return;
  }

  const rig = actor.rig;
  resetCharacterToIdle(rig);
  if (rig.mixer) {
    rig.mixer.update(0);
  }
  if (rig.seatPivot) rig.seatPivot.position.y = actorSeated?.pivotY ?? pivotY;
  if (rig.fallbackLimbs) {
    applyFallbackPose(input, t, bell, ease);
    return;
  }

  rig.root.updateMatrixWorld(true);
  const forward = _vecA.set(0, 0, 1).applyQuaternion(rig.root.quaternion).normalize();
  const right = _vecB.set(-1, 0, 0).applyQuaternion(rig.root.quaternion).normalize();

  if (kind === 'sit') {
    bendRigLegs(rig, legBones, extraRestQuats, Math.PI / 2 * ease);
    restHandsOnLap(actor, actorDims, ease);
    return;
  }

  if (kind === 'bedtime') {
    const restTarget = _vecC
      .set(actor.position.x, actor.position.y + 0.15 * actorDims.scale, actor.position.z)
      .addScaledVector(right, 0.16 * actorDims.scale);
    solveCharacterArmToWorldTarget(rig, 'right', restTarget, 0.35 * ease, undefined, false);
    return;
  }

  if (kind === 'stand') {
    const bend = 1 - ease;
    if (bend > 0.02) {
      bendRigLegs(rig, legBones, extraRestQuats, 1.1 * bend);
    }
    return;
  }

  if (actorSeated) {
    applySeatedRigPosture(actor, actorSeated, extraRestQuats, false);
  }

  if (isAmbientKind(kind)) {
    const env = ambientEnvelope(input.request.mode === 'sustained', t, bell);
    applyAmbientVerbPose(kind, actor, targetInfo, actorDims, env, input.cycleSec ?? 0);
    return;
  }

  if (kind === 'drink' || kind === 'eatGuineo') {
    if (actorSeated) {
      applySeatedHeadTurnToward(actor, targetInfo.facingPos, bell);
    }
    const headPos = new THREE.Vector3();
    if (rig.headBone) {
      rig.headBone.getWorldPosition(headPos);
    } else {
      headPos.set(actor.position.x, actor.position.y + actorDims.headY, actor.position.z);
    }
    const mouthTarget = _vecC
      .copy(headPos)
      .addScaledVector(forward, 0.14 * actorDims.scale)
      .add(new THREE.Vector3(0, -0.05 * actorDims.scale, 0));
    solveCharacterArmToWorldTarget(rig, 'right', mouthTarget, bell, undefined, false);
    if (rig.headBone && rig.baseHeadQuat && rig.headPitchAxisInParent) {
      const tilt = kind === 'drink' ? -0.22 * bell : 0.1 * Math.sin(t * Math.PI * 3) * bell;
      _quatA.setFromAxisAngle(rig.headPitchAxisInParent, tilt);
      rig.headBone.quaternion.premultiply(_quatA);
    }
    return;
  }

  if (kind === 'handOff' && partner) {
    if (actorSeated) {
      applySeatedHeadTurnToward(actor, partner.position, bell);
    }
    const midTarget = computeHandOffMidTarget();
    if (midTarget) {
      solveCharacterArmToWorldTarget(rig, 'right', midTarget, bell, undefined, false);
      resetCharacterToIdle(partner.rig);
      if (partner.rig.mixer) partner.rig.mixer.update(0);
      if (partnerSeated) {
        applySeatedRigPosture(partner, partnerSeated, extraRestQuats, false);
        applySeatedHeadTurnToward(partner, actor.position, bell);
      }
      if (partner.rig.fallbackLimbs) {
        partner.rig.fallbackLimbs.rightArmPivot.rotation.x = -1.3 * bell;
      } else {
        solveCharacterArmToWorldTarget(partner.rig, 'right', midTarget, bell, undefined, false);
      }
    }
    return;
  }

  if (kind === 'washHands') {
    const sink = targetInfo.contactPos;
    const scrubX = Math.sin(t * Math.PI * 6) * 0.05 * actorDims.scale * bell;
    const clampedY = clampValue(
      sink.y + 0.06 * actorDims.scale,
      actor.position.y + actorDims.hipsY * 0.7,
      actor.position.y + actorDims.shoulderY + 0.15,
    );
    solveCharacterArmToWorldTarget(rig, 'right', new THREE.Vector3(sink.x + scrubX, clampedY, sink.z), bell, undefined, false);
    solveCharacterArmToWorldTarget(rig, 'left', new THREE.Vector3(sink.x - scrubX, clampedY, sink.z), bell, undefined, false);
    return;
  }

  const tgt = targetInfo.contactPos;
  const reachY =
    kind === 'water'
      ? clampValue(tgt.y + 0.18 * actorDims.scale, actor.position.y + 0.35, actor.position.y + actorDims.shoulderY + 0.25)
      : clampValue(tgt.y, actor.position.y + 0.25, actor.position.y + actorDims.shoulderY + 0.25);
  const reachVec = _vecC.set(tgt.x, reachY, tgt.z);
  const shoulderPos = new THREE.Vector3(actor.position.x, actor.position.y + actorDims.shoulderY, actor.position.z);
  const toReach = reachVec.clone().sub(shoulderPos);
  const maxReach = Math.max(0.28, actorDims.armLength * 0.96);
  if (toReach.length() > maxReach) {
    toReach.setLength(maxReach);
    reachVec.copy(shoulderPos).add(toReach);
  }
  solveCharacterArmToWorldTarget(rig, 'right', reachVec, bell, undefined, false);
}
