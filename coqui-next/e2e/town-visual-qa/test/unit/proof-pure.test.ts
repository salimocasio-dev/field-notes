// Unit tests of the pure parts of the proof harness. Run by the default `test` with `node --test`.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { judgeCat, type CatSample } from '../proof-cat.ts';
import { bodyTracks, morphTracks, type MotionTrack } from '../proof-motion-tracks.ts';
import { cameraSettled, type CameraReading } from '../proof-settle.ts';
import { parseSelection } from '../proof-select.ts';
import { judgeCoverage, type PageAssets } from '../proof-coverage.ts';

const sample = (t: number, clip: string, x: number, z = 0): CatSample => ({ t, clip, x, z });
/** stand at 0, walk out to 0.6, stand at 0.6, walk back to 0, stand at 0 (a correct round trip). */
const roundTrip = (): CatSample[] => [
  sample(0, 'stand', 0), sample(1, 'stand', 0),
  ...[0, 1, 2, 3, 4, 5].map((i) => sample(2 + i, 'walk', 0.12 * i)),
  sample(8, 'stand', 0.6), sample(9, 'stand', 0.6),
  ...[0, 1, 2, 3, 4, 5].map((i) => sample(10 + i, 'walk', 0.6 - 0.12 * i)),
  sample(16, 'stand', 0), sample(17, 'stand', 0),
];

void test('cat: a round trip passes (net displacement ~0, stands 60 cm apart)', () => {
  const verdict = judgeCat(roundTrip());
  assert.deepEqual(verdict.problems, []);
  assert.equal(verdict.moved, true);
  assert.equal(verdict.stillWhenStopped, true);
  assert.equal(verdict.measuredWalks, 2);
});

void test('cat: the previous first-to-last measure called that same round trip wrong (negative control)', () => {
  const walking = roundTrip().filter((item) => item.clip === 'walk');
  const first = walking[0]; const last = walking.at(-1);
  assert(first && last);
  assert(Math.hypot(last.x - first.x, last.z - first.z) < 0.05, 'first-to-last displacement of a round trip is ~0');
  const stands = roundTrip().filter((item) => item.clip === 'stand');
  const anchor = stands[0];
  assert(anchor && stands.some((item) => Math.hypot(item.x - anchor.x, item.z - anchor.z) >= 0.02), 'one anchor for every stand sees the 60 cm pause as sliding');
});

void test('cat: a stand that slides fails', () => {
  const sliding = roundTrip().map((item) => (item.t === 8 || item.t === 9 ? { ...item, x: 0.6 + (item.t - 8) * 0.05 } : item));
  const verdict = judgeCat(sliding);
  assert.equal(verdict.stillWhenStopped, false);
  assert.match(verdict.problems.join(' '), /stand interval/);
});

void test('cat: no walk fails', () => {
  const verdict = judgeCat([sample(0, 'stand', 0), sample(1, 'stand', 0), sample(2, 'sit', 0)]);
  assert.equal(verdict.moved, false);
  assert.match(verdict.problems.join(' '), /no walk leg/);
});

void test('cat: a walk that does not travel fails even when another walk does', () => {
  const stuck = [...roundTrip(), sample(18, 'walk', 0), sample(19, 'walk', 0.01)];
  assert.equal(judgeCat(stuck).moved, false);
});

const track = (name: string, type: string, values: number[], morphs?: string[]): MotionTrack =>
  ({ name, type, times: [0, 1], values, ...morphs ? { morphs } : {} });

void test('motion: body tracks keep the exported name (no cast prefix is added)', () => {
  const tracks = bodyTracks([track('Hips.position', 'vector', [0, 1, 0, 0, 2, 0]), track('Spine.quaternion', 'quaternion', [0, 0, 0, 1, 0, 0, 0, 1])]);
  assert.deepEqual(tracks.map((item) => item.name), ['Hips.position', 'Spine.quaternion']);
  assert.deepEqual(tracks.map((item) => item.constructor.name), ['VectorKeyframeTrack', 'QuaternionKeyframeTrack']);
});

void test('motion: a flat weights array becomes one track per target, per column', () => {
  const source = track('hair_braids.morphTargetInfluences', 'number', [1, 2, 3, 4, 5, 6, 7, 8], ['a', 'b', 'c', 'd']);
  const { tracks, skipped } = morphTracks([source], () => ['a', 'b', 'c', 'd']);
  assert.deepEqual(skipped, []);
  assert.deepEqual(tracks.map((item) => item.name), ['hair_braids.morphTargetInfluences[a]', 'hair_braids.morphTargetInfluences[b]', 'hair_braids.morphTargetInfluences[c]', 'hair_braids.morphTargetInfluences[d]']);
  assert.deepEqual([...tracks[1]?.values ?? []], [2, 6]);
  assert.deepEqual([...tracks[3]?.values ?? []], [4, 8]);
});

void test('motion: morphs bind only where the mesh has the same ordered targets', () => {
  const source = track('char1.morphTargetInfluences', 'number', [1, 2, 3, 4], ['smile', 'blink']);
  assert.equal(morphTracks([source], () => ['blink', 'smile']).tracks.length, 0, 'reordered targets are not the same layout');
  assert.equal(morphTracks([source], () => ['smile']).tracks.length, 0, 'fewer targets');
  assert.equal(morphTracks([source], () => null).skipped[0]?.reason, 'rig has no mesh char1');
  assert.equal(morphTracks([track('char1.morphTargetInfluences', 'number', [1, 2, 3], ['smile', 'blink'])], () => ['smile', 'blink']).skipped[0]?.reason, 'weights do not match times x targets');
  assert.equal(morphTracks([track('char1.morphTargetInfluences', 'number', [1, 2], [])], () => ['x']).tracks.length, 0, 'no exported target names');
});

const reading = (over: Partial<CameraReading> = {}): CameraReading => ({ zoomStep: 1, corner: 'se', fade: 1, position: [1, 2, 3], target: [0, 0, 0], rendered: [1, 2, 3], fov: 40, ...over });

void test('settle: a moving camera is not settled, a still one is', () => {
  const moving = [0, 1, 2, 3, 4, 5, 6].map((i) => reading({ position: [1 + i * 0.01, 2, 3] }));
  assert.equal(cameraSettled(moving), false);
  assert.equal(cameraSettled([...moving, ...[0, 1, 2, 3, 4, 5].map(() => reading({ position: [1.07, 2, 3] }))]), true);
  assert.equal(cameraSettled([reading(), reading()]), false, 'too few readings');
  assert.equal(cameraSettled(Array.from({ length: 8 }, () => reading({ fade: 0.5 }))), false, 'a fade is running');
  assert.equal(cameraSettled([...Array.from({ length: 5 }, () => reading()), reading({ fov: 41 })]), false, 'fov changed in the last reading');
});

const ALL = { scenarios: ['s1', 's2', 's3'], modes: ['procedural', 'starter', 'enhanced'], profiles: ['a', 'b'], rooms: ['front', 'living'] } as const;

void test('selection: no filters is a full run', () => {
  const chosen = parseSelection(undefined, undefined, ALL);
  assert.equal(chosen.narrowed, false);
  assert.deepEqual(chosen.modes, ALL.modes);
  assert.equal(chosen.cases, null);
});

void test('selection: either filter marks the run narrowed', () => {
  assert.equal(parseSelection('s1,enhanced', undefined, ALL).narrowed, true);
  const byCases = parseSelection(undefined, 'sit-chair,balls', ALL);
  assert.equal(byCases.narrowed, true);
  assert.deepEqual(byCases.cases, ['sit-chair', 'balls']);
  assert.deepEqual(parseSelection('s1,enhanced', undefined, ALL).modes, ['enhanced']);
});

void test('selection: a token that names nothing is reported', () => {
  assert.deepEqual(parseSelection('s1,enhancd', undefined, ALL).unknown, ['enhancd']);
  assert.deepEqual(parseSelection('s1,front', undefined, ALL).unknown, []);
});

const page = (over: Partial<PageAssets> = {}): PageAssets => ({ requestedModels: ['a', 'b'], decodedModels: ['a', 'b'], missing: [], failed: [], notDecodedExpected: [], notMeshopt: [], ...over });

void test('coverage: starter needs every requested model decoded', () => {
  assert.equal(judgeCoverage(page(), 'starter').state, 'complete');
  const gap = judgeCoverage(page({ decodedModels: ['a'], missing: ['b'] }), 'starter');
  assert.equal(gap.state, 'incomplete');
  assert.deepEqual([gap.missing, gap.failed], [1, 0], 'missing and failed are separate counts');
  assert.equal(gap.gaps[0]?.code, 'E_STARTER_INCOMPLETE');
  const failed = judgeCoverage(page({ decodedModels: ['a'], failed: ['b'] }), 'starter');
  assert.deepEqual([failed.missing, failed.failed], [0, 1]);
});

void test('coverage: an empty request set (an inventory of unrelated files) is incomplete, never complete', () => {
  const empty = judgeCoverage(page({ requestedModels: [], decodedModels: [] }), 'starter');
  assert.equal(empty.state, 'incomplete');
  assert.match(empty.gaps[0]?.message ?? '', /requested no models/);
});

void test('coverage: a requested model that never decoded (not missing, not failed) is incomplete', () => {
  assert.equal(judgeCoverage(page({ decodedModels: ['a'] }), 'starter').neverDecoded, 1);
  assert.equal(judgeCoverage(page({ decodedModels: ['a'] }), 'enhanced').state, 'incomplete');
});

void test('coverage: procedural is not judged', () => {
  assert.equal(judgeCoverage(page({ requestedModels: [], decodedModels: [], missing: ['a'] }), 'procedural').state, 'not judged');
});
