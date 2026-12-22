// Pure conversion of one actor's exported motion into Three.js keyframe tracks (no browser, no stage).
// The asset pipeline already exports joint names WITHOUT the scene cast prefix, so body tracks keep
// their exported names. A morph track carries a flat weights array over N targets; Three.js has no
// single track for that, so each target becomes its own `<mesh>.morphTargetInfluences[<target>]` track.
import * as THREE from 'three';

export interface MotionTrack {
  readonly name: string;
  readonly type: string;
  readonly times: readonly number[];
  readonly values: readonly number[];
  /** Morph target names in weight order (only on morph tracks). */
  readonly morphs?: readonly string[];
}

const MORPH_SUFFIX = '.morphTargetInfluences';

export function keyframeTrack(source: MotionTrack, name = source.name): THREE.KeyframeTrack {
  if (source.type === 'quaternion') return new THREE.QuaternionKeyframeTrack(name, [...source.times], [...source.values]);
  if (source.type === 'number') return new THREE.NumberKeyframeTrack(name, [...source.times], [...source.values]);
  return new THREE.VectorKeyframeTrack(name, [...source.times], [...source.values]);
}

/** The mesh a morph track drives, from its exported name (`char1.morphTargetInfluences` -> `char1`). */
export function morphMeshName(source: MotionTrack): string | null {
  return source.name.endsWith(MORPH_SUFFIX) ? source.name.slice(0, -MORPH_SUFFIX.length) : null;
}

/** Body (joint) tracks, named exactly as the pipeline exported them. */
export function bodyTracks(sources: readonly MotionTrack[], rename: (name: string) => string = (name) => name): THREE.KeyframeTrack[] {
  return sources.map((source) => keyframeTrack(source, rename(source.name)));
}

export interface MorphConversion {
  readonly tracks: THREE.KeyframeTrack[];
  /** Morph sources that were not converted, with the reason (no mesh, different target names or order, malformed weights). */
  readonly skipped: { readonly source: string; readonly reason: string }[];
}

/**
 * One NumberKeyframeTrack per morph target. `targetsOf(mesh)` returns the mesh's target names in index
 * order, or null when the rig has no such mesh; a track is converted only where those names equal the
 * `morphs` list of the motion file in the same order (a flat weights array is meaningless over any other layout).
 */
export function morphTracks(sources: readonly MotionTrack[], targetsOf: (mesh: string) => readonly string[] | null): MorphConversion {
  const tracks: THREE.KeyframeTrack[] = [];
  const skipped: { source: string; reason: string }[] = [];
  for (const source of sources) {
    const mesh = morphMeshName(source);
    const names = source.morphs ?? [];
    if (mesh === null || names.length === 0) { skipped.push({ source: source.name, reason: 'not a morph track with target names' }); continue; }
    if (source.values.length !== source.times.length * names.length) { skipped.push({ source: source.name, reason: 'weights do not match times x targets' }); continue; }
    const have = targetsOf(mesh);
    if (have === null) { skipped.push({ source: source.name, reason: `rig has no mesh ${mesh}` }); continue; }
    if (have.length !== names.length || have.some((name, index) => name !== names[index])) {
      skipped.push({ source: source.name, reason: `rig targets [${have.join(',')}] differ from [${names.join(',')}]` });
      continue;
    }
    names.forEach((target, column) => {
      const values = source.times.map((_, row) => source.values[row * names.length + column] ?? 0);
      tracks.push(new THREE.NumberKeyframeTrack(`${mesh}${MORPH_SUFFIX}[${target}]`, [...source.times], values));
    });
  }
  return { tracks, skipped };
}
