import type * as THREE from 'three';

/**
 * Last pose the animation mixer wrote to the arm and forearm bones.
 *
 * Three's PropertyMixer skips a bone whose mixed value did not change, and
 * bones without a track in Idle or Walk are never written. A talk or wave IK
 * overlay blends from the current pose, so without restoring the mixer output
 * first, a partially authored idle leaves the arm lingering after the gesture.
 */
export interface ArmPose {
  readonly bones: readonly THREE.Bone[];
  readonly quats: readonly THREE.Quaternion[];
  applied: boolean;
}

export function createArmPose(bones: readonly (THREE.Bone | null)[]): ArmPose {
  const present = bones.filter((bone): bone is THREE.Bone => bone !== null);
  return { bones: present, quats: present.map((bone) => bone.quaternion.clone()), applied: false };
}

/** Put the last mixer output back before the mixer runs again. */
export function restoreArmPose(pose: ArmPose | undefined): void {
  if (!pose?.applied) return;
  pose.bones.forEach((bone, i) => {
    const quat = pose.quats[i];
    if (quat) bone.quaternion.copy(quat);
  });
}

/** Remember the mixer output before any procedural overlay changes it. */
export function captureArmPose(pose: ArmPose | undefined): void {
  if (!pose) return;
  pose.bones.forEach((bone, i) => pose.quats[i]?.copy(bone.quaternion));
  pose.applied = true;
}
