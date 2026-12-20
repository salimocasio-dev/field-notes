// @vitest-environment jsdom
import type * as THREE from 'three';
import type { GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { afterEach, describe, expect, it } from 'vitest';
import {
  buildRiggedCharacter,
  DisposableRegistry,
  updateCharacterAnimation,
  type RiggedCharacter,
} from '../src/index.ts';
import { makeNamedClip, makeSkeletonBodyGltf } from './rig-fixtures.ts';

// #1755 follow-up: after a talk or wave IK overlay, a partially authored idle
// must return the arms to the pose the mixer last produced.

const DT = 1 / 60;
const PHASE = 0.75;
type Step = readonly [animation: Parameters<typeof updateCharacterAnimation>[3], frames: number];

const registries: DisposableRegistry[] = [];
afterEach(() => {
  for (const registry of registries.splice(0)) registry.disposeAll();
});

function build(gltf: GLTF): RiggedCharacter {
  const registry = new DisposableRegistry();
  registries.push(registry);
  return buildRiggedCharacter(gltf, null, 'hair_short_messy', null, registry);
}

function armBones(rig: RiggedCharacter): THREE.Bone[] {
  const bones = [rig.leftArmBone, rig.leftForeArmBone, rig.rightArmBone, rig.rightForeArmBone];
  return bones.map((bone) => {
    if (!bone) throw new Error('Missing arm bone');
    return bone;
  });
}

/** Play a script frame by frame; returns the frames played (elapsed = frame * DT). */
function play(rig: RiggedCharacter, script: readonly Step[], start = 0, reducedMotion = false): number {
  let frame = start;
  for (const [animation, frames] of script) {
    for (let i = 0; i < frames; i += 1) {
      frame += 1;
      updateCharacterAnimation(rig, DT, frame * DT, animation, PHASE, reducedMotion);
    }
  }
  return frame;
}

/** Idle until both blends are back at zero, then a few extra frames. */
function settle(rig: RiggedCharacter, start: number): number {
  let frame = start;
  for (let i = 0; i < 400 && (i === 0 || rig.waveBlend > 0 || rig.talkBlend > 0); i += 1) {
    frame = play(rig, [['idle', 1]], frame);
  }
  expect(rig.waveBlend).toBe(0);
  expect(rig.talkBlend).toBe(0);
  return play(rig, [['idle', 12]], frame);
}

function expectArmsMatch(actual: RiggedCharacter, control: RiggedCharacter): void {
  const a = armBones(actual);
  const b = armBones(control);
  a.forEach((bone, i) => {
    const other = b[i];
    expect(other).toBeDefined();
    if (other) expect(bone.quaternion.angleTo(other.quaternion), bone.name).toBeLessThan(1e-3);
  });
}

function scenario(gltf: GLTF, script: readonly Step[], reducedMotion = false): void {
  const rig = build(gltf);
  const control = build(gltf);
  const frames = settle(rig, play(rig, script, 0, reducedMotion));
  play(control, [['idle', frames]]);
  expectArmsMatch(rig, control);
}

const idleOnSpine = () => makeNamedClip('Idle', 'Spine', 0.04, 2.0);
const walkOnRightArm = () => makeNamedClip('Walk', 'RightArm', 0.45, 1.0);

describe('arm blend decay after talk and wave overlays (#1755)', () => {
  it('returns every arm bone to the idle pose when Idle keys only Spine and Walk only RightArm', () => {
    const gltf = makeSkeletonBodyGltf([idleOnSpine(), walkOnRightArm()]);
    const rig = build(gltf);
    const control = build(gltf);
    const talkEnd = play(rig, [['talk', 30]]);
    // The overlay really moves the arm, so the comparison below is not vacuous.
    play(control, [['idle', 30]]);
    const moved = armBones(rig).some((bone, i) => {
      const other = armBones(control)[i];
      return other ? bone.quaternion.angleTo(other.quaternion) > 0.05 : false;
    });
    expect(moved).toBe(true);
    const frames = settle(rig, play(rig, [['wave', 30]], talkEnd));
    play(control, [['idle', frames - 30]], 30);
    expectArmsMatch(rig, control);
  });

  it('survives repeated talk and wave gestures', () => {
    scenario(makeSkeletonBodyGltf([idleOnSpine(), walkOnRightArm()]),
      [['talk', 20], ['wave', 20], ['talk', 15], ['wave', 25]]);
  });

  it('returns to the idle pose after gestures under reduced motion', () => {
    scenario(makeSkeletonBodyGltf([idleOnSpine(), walkOnRightArm()]),
      [['talk', 10], ['wave', 10], ['idle', 5]], true);
  });

  it.each([false, true])('handles the full eight-clip workshop set (reversed: %s)', (reversed) => {
    const names = ['Idle', 'Walk', 'Run', 'Wave', 'Nod', 'Celebrate', 'Look around', 'Point'];
    const clips = names.map((name) => {
      if (name === 'Idle') return idleOnSpine();
      if (name === 'Walk') return walkOnRightArm();
      return makeNamedClip(name, name === 'Nod' ? 'Head' : 'RightForeArm', 0.5, 1.0);
    });
    const gltf = makeSkeletonBodyGltf(reversed ? [...clips].reverse() : clips);
    const rig = build(gltf);
    expect(rig.idleAction?.getClip().name).toBe('Idle');
    expect(rig.walkAction?.getClip().name).toBe('Walk');
    scenario(gltf, [['talk', 25], ['wave', 25]]);
  });

  it('never edits the cached source clips', () => {
    const snapshot = (clips: readonly THREE.AnimationClip[]) => clips.map((clip) => ({
      name: clip.name,
      duration: clip.duration,
      tracks: clip.tracks.map((track) => ({
        name: track.name, times: Array.from(track.times), values: Array.from(track.values),
      })),
    }));
    const names = ['Idle', 'Walk', 'Run', 'Wave', 'Nod', 'Celebrate', 'Look around', 'Point'];
    const gltf = makeSkeletonBodyGltf(names.map((name) => name === 'Idle' ? idleOnSpine()
      : name === 'Walk' ? walkOnRightArm() : makeNamedClip(name, 'RightArm', 0.5)));
    const before = snapshot(gltf.animations);
    const originals = [...gltf.animations];
    const rig = build(gltf);
    expect(rig.sourceClips).not.toBe(gltf.animations);
    expect(rig.sourceClips).toEqual(originals);
    scenario(gltf, [['talk', 25], ['wave', 25]]);
    play(build(gltf), [['walk', 30], ['idle', 30]]);
    expect(snapshot(gltf.animations)).toEqual(before);
    expect(gltf.animations).toEqual(originals);
    expect(rig.sourceClips).toHaveLength(8);
  });
});
