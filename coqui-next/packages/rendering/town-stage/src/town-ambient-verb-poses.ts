import * as THREE from 'three';
import type { SceneSmartSpot } from './scenes/types.ts';
import { solveCharacterArmToWorldTarget, type RiggedCharacter } from './rigging.ts';
import type { HouseActionKind } from './town-action-catalog.ts';
import type { ActorDimensions, ResolvedTargetInfo } from './town-action-poses.ts';
import type { ActorState } from './stage-helpers.ts';

/**
 * Procedural poses for the ambient verbs (Living Town): cook, wipe a counter, listen to the radio,
 * browse a shelf, tend a cart or a plant, converse. No clips and no new models: a hand target for
 * the IK solver, a head tilt, a small lean. Every pose is a pure function of `env` (how far into
 * the verb the actor is, 0 to 1) and `clock` (seconds), so a sustained verb loops while it holds
 * and reduced motion (a fixed clock) shows one still frame. Scratch vectors only: no per-frame
 * allocation.
 */

export const AMBIENT_ACTION_KINDS = [
  'cook',
  'wipeCounter',
  'listenRadio',
  'browseShelf',
  'tendCart',
  'tendPlant',
  'converse',
] as const;
export type AmbientActionKind = (typeof AMBIENT_ACTION_KINDS)[number];

export function isAmbientKind(kind: HouseActionKind): kind is AmbientActionKind {
  return AMBIENT_ACTION_KINDS.some((known) => known === kind);
}

/** How strongly the verb shows: a bell over a one-shot, a ramp that then holds for a sustained verb. */
export function ambientEnvelope(sustained: boolean, t: number, bell: number): number {
  if (!sustained) return bell;
  const ramp = Math.max(0, Math.min(1, t / 0.35));
  return ramp * ramp * (3 - 2 * ramp);
}

const TAU = Math.PI * 2;
const _forward = new THREE.Vector3();
const _right = new THREE.Vector3();
const _target = new THREE.Vector3();
const _axis = new THREE.Vector3();
const _quat = new THREE.Quaternion();
const _parentQuat = new THREE.Quaternion();
const _rootQuat = new THREE.Quaternion();

/** Where an ambient verb at a Smart Spot works: the stand place, what it faces, at what height. */
export function ambientTargetInfo(
  spot: SceneSmartSpot,
  kind: HouseActionKind | null,
  headHeight: number,
): ResolvedTargetInfo {
  const { position, facing } = spot;
  const high = kind === 'listenRadio' || kind === 'converse';
  const height = high ? headHeight : kind === 'tendPlant' ? 0.35 : 0.9;
  const contact = { x: position.x, y: position.y + height, z: position.z };
  return {
    contactPos: contact,
    approachPos: { ...position },
    facingPos: { ...facing },
    hasSurface: true,
    preferredYaw: Math.hypot(facing.x - position.x, facing.z - position.z) > 0.02
      ? Math.atan2(facing.x - position.x, facing.z - position.z)
      : null,
  };
}

/** Rotates `bone` by `angle` about the actor-local axis (x, y, z), expressed in the bone's parent space. */
function turnBone(
  rig: RiggedCharacter,
  bone: THREE.Bone | null,
  x: number,
  y: number,
  z: number,
  angle: number,
): void {
  if (!bone || angle === 0) return;
  rig.root.getWorldQuaternion(_rootQuat);
  if (bone.parent) {
    bone.parent.getWorldQuaternion(_parentQuat);
    _parentQuat.invert();
  } else {
    _parentQuat.identity();
  }
  _axis.set(x, y, z).applyQuaternion(_rootQuat).applyQuaternion(_parentQuat).normalize();
  bone.quaternion.premultiply(_quat.setFromAxisAngle(_axis, angle));
}

function reach(
  rig: RiggedCharacter,
  side: 'left' | 'right',
  actor: ActorState,
  forward: number,
  sideways: number,
  y: number,
  scale: number,
  weight: number,
): void {
  _target
    .set(actor.position.x, y, actor.position.z)
    .addScaledVector(_forward, forward * scale)
    .addScaledVector(_right, sideways * scale);
  solveCharacterArmToWorldTarget(rig, side, _target, weight, undefined, false);
}

/** The pose of a rigged (skinned) actor doing `kind` at `env` and `clock`. */
export function applyAmbientVerbPose(
  kind: AmbientActionKind,
  actor: ActorState,
  targetInfo: ResolvedTargetInfo,
  dims: ActorDimensions,
  env: number,
  clock: number,
): void {
  const { rig } = actor;
  rig.root.updateMatrixWorld(true);
  _forward.set(0, 0, 1).applyQuaternion(rig.root.quaternion).normalize();
  _right.set(-1, 0, 0).applyQuaternion(rig.root.quaternion).normalize();
  const s = dims.scale;
  const y = targetInfo.contactPos.y;
  const lo = actor.position.y + 0.3;
  const hi = actor.position.y + dims.shoulderY + 0.2;
  const clampY = (value: number): number => Math.max(lo, Math.min(hi, value));
  const wave = (rate: number, phase = 0): number => Math.sin(clock * TAU * rate + phase);

  switch (kind) {
    case 'cook': {
      const turn = clock * TAU * 1.1;
      reach(rig, 'right', actor, 0.36 + Math.sin(turn) * 0.05, Math.cos(turn) * 0.05, clampY(y + 0.04), s, env);
      return;
    }
    case 'wipeCounter':
      reach(rig, 'right', actor, 0.36, wave(0.9) * 0.14, clampY(y), s, env);
      return;
    case 'listenRadio':
      turnBone(rig, rig.headBone, 0, 0, 1, wave(0.22) * 0.07 * env);
      turnBone(rig, rig.headBone, 0, 1, 0, wave(0.13) * 0.06 * env);
      turnBone(rig, rig.spineBone, 0, 0, 1, wave(0.18) * 0.03 * env);
      return;
    case 'browseShelf':
      reach(rig, 'right', actor, 0.42, 0.06, clampY(y + 0.35 * s), s, env);
      turnBone(rig, rig.headBone, 1, 0, 0, wave(0.2) * 0.12 * env);
      return;
    case 'tendCart': {
      const push = wave(0.7) * 0.04;
      reach(rig, 'right', actor, 0.45 + push, 0.17, clampY(y), s, env);
      reach(rig, 'left', actor, 0.45 + push, -0.17, clampY(y), s, env);
      return;
    }
    case 'tendPlant':
      turnBone(rig, rig.spineBone, 1, 0, 0, (0.26 + wave(0.5) * 0.06) * env);
      rig.root.updateMatrixWorld(true);
      reach(rig, 'right', actor, 0.38, 0.08 + wave(0.6) * 0.05, clampY(y), s, env);
      return;
    case 'converse': {
      const gesture = actor.position.y + dims.shoulderY - 0.25 * s;
      reach(rig, 'right', actor, 0.3, 0.1, clampY(gesture + wave(0.8) * 0.04 * s), s, env * 0.6);
      reach(rig, 'left', actor, 0.26, -0.1, clampY(gesture + wave(0.8, Math.PI) * 0.04 * s), s, env * 0.45);
      turnBone(rig, rig.headBone, 1, 0, 0, wave(0.6) * 0.08 * env);
      return;
    }
  }
}

/** The pose of a fallback-limb actor (simple pivot rotations) doing `kind`. */
export function applyAmbientFallbackPose(
  kind: AmbientActionKind,
  rig: RiggedCharacter,
  env: number,
  clock: number,
): void {
  const limbs = rig.fallbackLimbs;
  if (!limbs) return;
  const wave = (rate: number, phase = 0): number => Math.sin(clock * TAU * rate + phase);
  switch (kind) {
    case 'cook':
      limbs.rightArmPivot.rotation.x = -1.0 * env;
      limbs.rightArmPivot.rotation.z = wave(1.1) * 0.12 * env;
      return;
    case 'wipeCounter':
      limbs.rightArmPivot.rotation.x = -1.1 * env;
      limbs.rightArmPivot.rotation.z = wave(0.9) * 0.35 * env;
      return;
    case 'listenRadio':
      limbs.headPivot.rotation.z = wave(0.22) * 0.12 * env;
      limbs.headPivot.rotation.y = wave(0.13) * 0.1 * env;
      return;
    case 'browseShelf':
      limbs.rightArmPivot.rotation.x = -1.6 * env;
      limbs.headPivot.rotation.x = wave(0.2) * 0.15 * env;
      return;
    case 'tendCart': {
      const push = wave(0.7) * 0.08 * env;
      limbs.rightArmPivot.rotation.x = -1.05 * env + push;
      limbs.leftArmPivot.rotation.x = -1.05 * env + push;
      return;
    }
    case 'tendPlant':
      limbs.torso.rotation.x = (0.3 + wave(0.5) * 0.05) * env;
      limbs.rightArmPivot.rotation.x = (-0.9 + wave(0.6) * 0.1) * env;
      return;
    case 'converse':
      limbs.rightArmPivot.rotation.x = (-0.7 + wave(0.8) * 0.25) * env;
      limbs.leftArmPivot.rotation.x = (-0.5 + wave(0.8, Math.PI) * 0.2) * env;
      limbs.headPivot.rotation.x = wave(0.6) * 0.08 * env;
      return;
  }
}
