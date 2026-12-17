import * as THREE from 'three';

export const IDLE_CLIP_DURATION = 2.8;
const IDLE_KEYFRAME_COUNT = 13;

export interface RestTransform {
  readonly pos: THREE.Vector3;
  readonly quat: THREE.Quaternion;
  readonly scale: THREE.Vector3;
}

export interface SelectedBodyClips {
  readonly idleClip: THREE.AnimationClip | null;
  readonly walkClip: THREE.AnimationClip | null;
}

const IDLE_QUALIFIER_TOKENS = new Set([
  'idle',
  'standing',
  'stand',
  'pose',
  'loop',
  'cycle',
  'anim',
  'animation',
]);

const WALK_QUALIFIER_TOKENS = new Set([
  'walk',
  'walking',
  'cycle',
  'loop',
  'forward',
  'in',
  'place',
  'anim',
  'animation',
]);

const LEGACY_GENERIC_CLIP_NAMES = new Set([
  '',
  'mixamo.com',
  'layer0',
  'take_001',
  'take001',
  'animation',
  'default',
]);

function extractClipBaseName(name: string): string {
  // Starter clips can end in a layer label, e.g. Armature|walking_man|baselayer.
  const trimmed = name.trim().replace(/[|/:](?:baselayer|layer\d+)$/i, '').trim();
  const lastSep = Math.max(
    trimmed.lastIndexOf('|'),
    trimmed.lastIndexOf('/'),
    trimmed.lastIndexOf(':'),
  );
  const action = lastSep >= 0 ? trimmed.slice(lastSep + 1).trim() : trimmed;
  return action.toLowerCase() === 'walking_man' ? 'walk' : action;
}

function tokenizeClipName(name: string): readonly string[] {
  const base = extractClipBaseName(name)
    .replace(/([a-z0-9])([A-Z])/g, '$1 $2')
    .replace(/([a-z])([0-9])/gi, '$1 $2')
    .toLowerCase();
  return base.split(/[^a-z0-9]+/).filter(Boolean);
}

function idleMatchRank(tokens: readonly string[]): number {
  if (tokens.length === 1 && tokens[0] === 'idle') return 2;
  if (
    tokens.length > 0 &&
    tokens.includes('idle') &&
    tokens.every((token) => IDLE_QUALIFIER_TOKENS.has(token) || /^\d+$/.test(token))
  ) {
    return 1;
  }
  return 0;
}

function walkMatchRank(tokens: readonly string[]): number {
  if (tokens.length === 1 && (tokens[0] === 'walk' || tokens[0] === 'walking')) return 2;
  if (
    tokens.length > 0 &&
    (tokens.includes('walk') || tokens.includes('walking')) &&
    tokens.every((token) => WALK_QUALIFIER_TOKENS.has(token) || /^\d+$/.test(token))
  ) {
    return 1;
  }
  return 0;
}

function isLegacyGenericClipName(name: string): boolean {
  const normalized = extractClipBaseName(name).toLowerCase().replace(/[\s-]+/g, '_');
  return LEGACY_GENERIC_CLIP_NAMES.has(normalized);
}

/**
 * Selects authored Idle and Walk clips by normalized name regardless of order.
 * Retains the legacy single walking clip fallback only for single unnamed/generic clips.
 */
export function selectBodyClips(
  animations: readonly THREE.AnimationClip[],
): SelectedBodyClips {
  let idleClip: THREE.AnimationClip | null = null;
  let bestIdleRank = 0;
  let walkClip: THREE.AnimationClip | null = null;
  let bestWalkRank = 0;

  for (const clip of animations) {
    const tokens = tokenizeClipName(clip.name);
    const idleRank = idleMatchRank(tokens);
    if (idleRank > bestIdleRank) {
      bestIdleRank = idleRank;
      idleClip = clip;
    }
    const walkRank = walkMatchRank(tokens);
    if (walkRank > bestWalkRank) {
      bestWalkRank = walkRank;
      walkClip = clip;
    }
  }

  if (animations.length === 1 && !idleClip && !walkClip) {
    const onlyClip = animations[0];
    if (onlyClip && isLegacyGenericClipName(onlyClip.name)) {
      walkClip = onlyClip;
    }
  }

  return { idleClip, walkClip };
}

export function computeParentSpaceAxis(
  rootWorldQuat: THREE.Quaternion,
  bone: THREE.Object3D | null,
  x: number,
  y: number,
  z: number,
): THREE.Vector3 | null {
  if (!bone) return null;
  const parentInv = new THREE.Quaternion();
  if (bone.parent) {
    bone.parent.getWorldQuaternion(parentInv);
    parentInv.invert();
  }
  return new THREE.Vector3(x, y, z)
    .applyQuaternion(rootWorldQuat)
    .applyQuaternion(parentInv)
    .normalize();
}

function findRelaxedArmQuat(
  nodeName: string,
  relaxedArmQuats: ReadonlyMap<string, THREE.Quaternion>,
): THREE.Quaternion | undefined {
  const exact = relaxedArmQuats.get(nodeName);
  if (exact) return exact;
  const slashIdx = nodeName.lastIndexOf('/');
  if (slashIdx >= 0) {
    return relaxedArmQuats.get(nodeName.slice(slashIdx + 1));
  }
  return undefined;
}

export function buildIdleClip(
  walkClip: THREE.AnimationClip,
  cloned: THREE.Object3D,
  restTransforms: ReadonlyMap<string, RestTransform>,
  relaxedArmQuats: ReadonlyMap<string, THREE.Quaternion>,
  rootWorldQuat: THREE.Quaternion,
): THREE.AnimationClip {
  const times: number[] = [];
  for (let k = 0; k < IDLE_KEYFRAME_COUNT; k += 1) {
    times.push((k / (IDLE_KEYFRAME_COUNT - 1)) * IDLE_CLIP_DURATION);
  }
  const constTimes = [0, IDLE_CLIP_DURATION];
  const tracks: THREE.KeyframeTrack[] = [];
  const coveredTracks = new Set<string>();
  const coveredQuaternionBones = new Set<string>();
  const tmpDelta = new THREE.Quaternion();
  const tmpQuat = new THREE.Quaternion();

  const axisFor = (
    name: string,
    shortName: string,
    x: number,
    y: number,
    z: number,
  ): THREE.Vector3 | null =>
    computeParentSpaceAxis(
      rootWorldQuat,
      cloned.getObjectByName(shortName) ?? cloned.getObjectByName(name) ?? null,
      x,
      y,
      z,
    );

  const addTrackForProperty = (nodeName: string, prop: string): void => {
    const fullName = `${nodeName}.${prop}`;
    if (coveredTracks.has(fullName)) return;
    const slashIdx = nodeName.lastIndexOf('/');
    const shortName = slashIdx >= 0 ? nodeName.slice(slashIdx + 1) : nodeName;
    const rest =
      restTransforms.get(nodeName) ?? (slashIdx >= 0 ? restTransforms.get(shortName) : undefined);
    if (!rest) return;
    coveredTracks.add(fullName);

    if (prop === 'scale') {
      tracks.push(
        new THREE.VectorKeyframeTrack(fullName, constTimes, [
          rest.scale.x,
          rest.scale.y,
          rest.scale.z,
          rest.scale.x,
          rest.scale.y,
          rest.scale.z,
        ]),
      );
      return;
    }

    if (prop === 'position') {
      tracks.push(
        new THREE.VectorKeyframeTrack(fullName, constTimes, [
          rest.pos.x,
          rest.pos.y,
          rest.pos.z,
          rest.pos.x,
          rest.pos.y,
          rest.pos.z,
        ]),
      );
      return;
    }

    if (prop === 'quaternion') {
      coveredQuaternionBones.add(shortName);
      const baseQuat = findRelaxedArmQuat(nodeName, relaxedArmQuats) ?? rest.quat;
      const lower = shortName.toLowerCase();
      const lockGrounded =
        lower.includes('upleg') ||
        lower.includes('leg') ||
        lower.includes('foot') ||
        lower.includes('toebase') ||
        lower.includes('hips');
      if (lockGrounded) {
        tracks.push(
          new THREE.QuaternionKeyframeTrack(fullName, constTimes, [
            baseQuat.x,
            baseQuat.y,
            baseQuat.z,
            baseQuat.w,
            baseQuat.x,
            baseQuat.y,
            baseQuat.z,
            baseQuat.w,
          ]),
        );
        return;
      }

      const pitchAxis = axisFor(nodeName, shortName, 1, 0, 0);
      const yawAxis = axisFor(nodeName, shortName, 0, 1, 0);
      const rollAxis = axisFor(nodeName, shortName, 0, 0, 1);
      const values: number[] = [];

      for (const time of times) {
        const phase = (time / IDLE_CLIP_DURATION) * Math.PI * 2;
        const breath = Math.sin(phase);
        const sway = Math.cos(phase);
        tmpQuat.copy(baseQuat);

        if (shortName === 'Spine02') {
          if (rollAxis) {
            tmpDelta.setFromAxisAngle(rollAxis, breath * 0.012);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (shortName === 'Spine01') {
          if (pitchAxis) {
            tmpDelta.setFromAxisAngle(pitchAxis, breath * 0.018);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (shortName === 'Spine') {
          if (pitchAxis) {
            tmpDelta.setFromAxisAngle(pitchAxis, breath * 0.016);
            tmpQuat.premultiply(tmpDelta);
          }
          if (rollAxis) {
            tmpDelta.setFromAxisAngle(rollAxis, breath * 0.008);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (shortName === 'LeftShoulder' || shortName === 'RightShoulder') {
          if (rollAxis) {
            const sign = shortName === 'LeftShoulder' ? -1 : 1;
            tmpDelta.setFromAxisAngle(rollAxis, sign * breath * 0.014);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (
          shortName === 'LeftArm' ||
          shortName === 'RightArm' ||
          shortName === 'mixamorigLeftArm' ||
          shortName === 'mixamorigRightArm'
        ) {
          if (rollAxis) {
            const sign = shortName.includes('Left') ? -1 : 1;
            tmpDelta.setFromAxisAngle(rollAxis, sign * breath * 0.018);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (
          shortName === 'LeftForeArm' ||
          shortName === 'RightForeArm' ||
          shortName === 'mixamorigLeftForeArm' ||
          shortName === 'mixamorigRightForeArm'
        ) {
          if (pitchAxis) {
            tmpDelta.setFromAxisAngle(pitchAxis, -breath * 0.012);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (shortName === 'neck') {
          if (pitchAxis) {
            tmpDelta.setFromAxisAngle(pitchAxis, -breath * 0.009);
            tmpQuat.premultiply(tmpDelta);
          }
        } else if (shortName === 'Head' || shortName === 'mixamorigHead') {
          if (yawAxis) {
            tmpDelta.setFromAxisAngle(yawAxis, sway * 0.008);
            tmpQuat.premultiply(tmpDelta);
          }
        }

        values.push(tmpQuat.x, tmpQuat.y, tmpQuat.z, tmpQuat.w);
      }
      tracks.push(new THREE.QuaternionKeyframeTrack(fullName, times, values));
    }
  };

  for (const track of walkClip.tracks) {
    const dotIdx = track.name.lastIndexOf('.');
    if (dotIdx <= 0) continue;
    const nodeName = track.name.slice(0, dotIdx);
    const prop = track.name.slice(dotIdx + 1);
    addTrackForProperty(nodeName, prop);
  }

  for (const boneName of relaxedArmQuats.keys()) {
    if (!coveredQuaternionBones.has(boneName)) {
      addTrackForProperty(boneName, 'quaternion');
    }
  }

  return new THREE.AnimationClip('idle_standing', IDLE_CLIP_DURATION, tracks);
}
