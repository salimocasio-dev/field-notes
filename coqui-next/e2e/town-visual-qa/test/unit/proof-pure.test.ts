// Unit tests of the pure parts of the proof harness. Run by the default `test` with `node --test`.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { containsInOrder, cycleStart, judgeCat, judgeCatCycle, orderTracker, sampleGaps, type CatSample } from '../proof-cat.ts';
import { bodyTracks, morphTracks, type MotionTrack } from '../proof-motion-tracks.ts';
import { cameraSettled, type CameraReading } from '../proof-settle.ts';
import { parseSelection } from '../proof-select.ts';
import { judgeCoverage, type PageAssets } from '../proof-coverage.ts';
import { cuesFor, mapContacts, pickRequest, targetLabel, type AuthoredContact } from '../proof-contacts.ts';
import { judgeStream } from '../proof-stream.ts';
import { judgeWordAdded, judgeWordsKept } from '../proof-words.ts';
import { judgePbr, pbrFiles, textureEdgeViolations, type PbrReading } from '../proof-textures.ts';
import { scrubJson, scrubPaths } from '../proof-scrub.ts';
import { framingDifferences } from '../proof-taps.ts';
import { judgeAction, judgeCancel, judgeDrinkRequests, judgeHeld, lateEvents, judgeOwner, judgeAfterDecline, judgeOwnerAtContact, judgePresentation, judgeRelease, judgeStillHolding, judgeVesselHeld, unlistedRequests, type EventFact, type ExpectedAction, type RequestFact } from '../proof-outcome.ts';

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

const ALL = { scenarios: ['s1', 's2', 's3'], modes: ['procedural', 'starter', 'enhanced'], profiles: ['a', 'b'], rooms: ['front', 'living'], cases: ['sit-chair', 'balls'] } as const;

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

void test('selection: an unknown S6 case id is reported', () => {
  assert.deepEqual(parseSelection('s6,procedural', 'no-such-case', ALL).unknownCases, ['no-such-case']);
  assert.deepEqual(parseSelection('s6', 'sit-chair,balls', ALL).unknownCases, []);
  assert.deepEqual(parseSelection('s6', undefined, ALL).unknownCases, []);
});

const authored = (...pairs: [string, number][]): AuthoredContact[] => pairs.map(([event, seconds]) => ({ event, seconds }));

void test('contacts: transfer is the transfer landmark, not the first one (meet 1.330, transfer 1.653)', () => {
  const map = mapContacts('handOff', ['transfer'], 'house_el_vaso_de_agua', 'kid', authored(['meet', 1.33], ['transfer', 1.653]));
  assert.deepEqual(map.seconds, [1.653]);
  assert.deepEqual(map.unmapped, []);
});

void test('contacts: a sit takes the actor role landmark when the motion has it, otherwise seated', () => {
  const sofa = authored(['mamaSeated', 1.837], ['papaSeated', 4.057]);
  assert.deepEqual(mapContacts('sit', ['seat'], 'house_el_sofa', 'papa', sofa).seconds, [4.057]);
  assert.deepEqual(mapContacts('sit', ['seat'], 'house_el_sofa', 'mama', sofa).seconds, [1.837]);
  assert.deepEqual(mapContacts('sit', ['seat'], 'house_sit', 'kid', authored(['seated', 2.013], ['rise', 4.095])).seconds, [2.013]);
});

void test('contacts: each requested contact maps by name', () => {
  assert.deepEqual(mapContacts('drink', ['sip'], 'house_drink_water', 'kid', authored(['sip', 2.52], ['lower', 2.7045])).seconds, [2.52]);
  assert.deepEqual(mapContacts('pickUp', ['grab'], 'house_pick_up', 'kid', authored(['lift', 0.315])).seconds, [0.315]);
  assert.deepEqual(mapContacts('place', ['setDown'], 'house_put_down', 'kid', authored(['release', 1.68])).seconds, [1.68]);
  assert.deepEqual(mapContacts('washHands', ['wash'], 'house_wash_hands', 'kid', authored(['wet', 1.261], ['scrub', 2.255], ['rinse', 4.641])).seconds, [1.261]);
  assert.deepEqual(mapContacts('bedtime', ['tuckIn'], 'house_go_to_bed', 'kid', authored(['seated', 2.04], ['reclined', 4.774])).seconds, [4.774]);
  assert.deepEqual(mapContacts('handOff', ['transfer'], 'house_offer', 'kid', authored(['offer', 1.68])).seconds, [1.68]);
  assert.deepEqual(mapContacts('playBall', ['kick'], 'house_la_bola_grande', 'kid', authored(['release', 0.92], ['catch', 1.5])).seconds, [0.92]);
});

void test('contacts: a contact with no landmark is unmapped and never borrows another time', () => {
  const map = mapContacts('place', ['grab', 'release'], 'house_put_down', 'kid', authored(['release', 1.68]));
  assert.deepEqual(map.seconds, [1.68]);
  const [gap] = map.unmapped;
  assert.ok(gap);
  assert.equal(gap.contact, 'grab');
  assert.deepEqual(gap.authored, ['release']);
  assert.equal(mapContacts('handOff', ['transfer'], 'house_offer', 'kid', authored(['transfer', 1])).unmapped.length, 1, 'house_offer has no transfer landmark');
  assert.equal(mapContacts('pickUp', ['grab'], 'x', 'kid', authored(['meet', 1])).seconds.length, 0);
});

const hand: ExpectedAction = { action: 'handOff', actor: 'player', partner: 'abuela', mode: 'oneShot', contacts: ['transfer'] };
const handRequest: RequestFact = { action: 'handOff', actor: 'player', partner: 'abuela', mode: 'oneShot', contacts: ['transfer'] };
const ev = (...items: (string | [string, string])[]): EventFact[] => items.map((item) => (typeof item === 'string' ? { type: item } : item[0] === 'contact' ? { type: 'contact', contactId: item[1] } : { type: item[0], outcome: item[1] }));
const goodOneShot = () => ev('accepted', ['contact', 'transfer'], ['ended', 'finished']);

void test('outcome: a good one-shot and a good sustained action pass', () => {
  assert.deepEqual(judgeAction(hand, handRequest, goodOneShot()), []);
  const sit: ExpectedAction = { action: 'sit', actor: 'player', mode: 'sustained', contacts: ['seat'] };
  assert.deepEqual(judgeAction(sit, { ...handRequest, action: 'sit', partner: null, mode: 'sustained', contacts: ['seat'] }, ev('accepted', ['contact', 'seat'], 'holding')), []);
});

void test('outcome: a cancelled ending fails (negative control of give-abuela)', () => {
  assert.match(judgeAction(hand, handRequest, ev('accepted', ['contact', 'transfer'], ['ended', 'cancelled'])).join(';'), /not finished/);
});

void test('outcome: a contact missing from both the request and the events fails', () => {
  const problems = judgeAction(hand, { ...handRequest, contacts: [] }, ev('accepted', ['ended', 'finished'])).join(';');
  assert.match(problems, /request's contacts \[\] are not the required \[transfer\]/);
  assert.match(problems, /missing transfer/);
});

void test('outcome: a missing, duplicated or misordered emitted contact fails', () => {
  assert.match(judgeAction(hand, handRequest, ev('accepted', ['ended', 'finished'])).join(';'), /missing transfer/);
  assert.match(judgeAction(hand, handRequest, ev('accepted', ['contact', 'transfer'], ['contact', 'transfer'], ['ended', 'finished'])).join(';'), /repeated transfer/);
  const two: ExpectedAction = { action: 'place', actor: 'player', mode: 'oneShot', contacts: ['grab', 'release'] };
  const twoRequest: RequestFact = { action: 'place', actor: 'player', partner: null, mode: 'oneShot', contacts: ['grab', 'release'] };
  assert.deepEqual(judgeAction(two, twoRequest, ev('accepted', ['contact', 'grab'], ['contact', 'release'], ['ended', 'finished'])), []);
  assert.match(judgeAction(two, twoRequest, ev('accepted', ['contact', 'release'], ['contact', 'grab'], ['ended', 'finished'])).join(';'), /in order/);
});

void test('outcome: two ends, events after the end, a sustained action without holding, and a wrong first event fail', () => {
  assert.match(judgeAction(hand, handRequest, ev('accepted', ['contact', 'transfer'], ['ended', 'finished'], ['ended', 'finished'])).join(';'), /2 ended events/);
  assert.match(judgeAction(hand, handRequest, ev('accepted', ['ended', 'finished'], ['contact', 'transfer'])).join(';'), /continue after ended/);
  const sit: ExpectedAction = { action: 'sit', actor: 'player', mode: 'sustained', contacts: ['seat'] };
  assert.match(judgeAction(sit, { ...handRequest, action: 'sit', partner: null, mode: 'sustained', contacts: ['seat'] }, ev('accepted', ['contact', 'seat'])).join(';'), /0 holding/);
  assert.match(judgeAction(hand, handRequest, ev(['contact', 'transfer'], ['ended', 'finished'])).join(';'), /first event is contact/);
});

void test('outcome: a one-shot case whose request is sustained and holds fails; so does holding before the contact', () => {
  const sustainedRequest: RequestFact = { ...handRequest, mode: 'sustained' };
  const problems = judgeAction(hand, sustainedRequest, ev('accepted', ['contact', 'transfer'], 'holding')).join(';');
  assert.match(problems, /mode is sustained, expected oneShot/);
  assert.match(problems, /0 ended events/);
  const sit: ExpectedAction = { action: 'sit', actor: 'player', mode: 'sustained', contacts: ['seat'] };
  const sitRequest: RequestFact = { ...handRequest, action: 'sit', partner: null, mode: 'sustained', contacts: ['seat'] };
  assert.match(judgeAction(sit, sitRequest, ev('accepted', 'holding', ['contact', 'seat'])).join(';'), /holding came before the last contact/);
  assert.match(judgeAction(sit, { ...sitRequest, mode: 'oneShot' }, ev('accepted', ['contact', 'seat'], 'holding')).join(';'), /mode is oneShot, expected sustained/);
});

void test('requests: a null-motion call, a rejected request and two open requests are claimed in order', () => {
  const log = [
    { actionId: 'a1', action: 'sit', actor: 'mama', contacts: ['seat'] },
    { actionId: 'a2', action: 'sit', actor: 'mama', contacts: ['seat', 'x'] },
    { actionId: 'a3', action: 'pickUp', actor: 'player', contacts: [] },
  ];
  const claimed = new Set<string>();
  const claim = (action: string, actor: string, closed: ReadonlySet<string> = new Set()) => {
    const entry = pickRequest(log, claimed, closed, action, actor);
    if (entry) claimed.add(entry.actionId);
    return entry;
  };
  // A null-motion call still claims its request, so the next call reads the next one.
  assert.equal(claim('sit', 'mama')?.actionId, 'a1');
  assert.equal(claim('sit', 'mama')?.actionId, 'a2');
  assert.equal(claim('sit', 'mama'), null);
  // A request that was rejected or ended is skipped.
  claimed.clear();
  assert.equal(claim('sit', 'mama', new Set(['a1']))?.actionId, 'a2');
  assert.equal(claim('pickUp', 'player')?.actionId, 'a3');
  assert.equal(claim('drink', 'player'), null);
});

void test('outcome: a rejected action still reports the rejection', () => {
  const ball: ExpectedAction = { action: 'playBall', actor: 'player', mode: 'oneShot', contacts: ['kick'] };
  const problems = judgeAction(ball, { action: 'playBall', actor: 'player', partner: null, mode: 'oneShot', contacts: ['kick'] }, [{ type: 'rejected', reason: 'unsupportedAction' }]);
  assert.equal(problems[0], 'first event is rejected (unsupportedAction), not accepted');
});

const sitExpected: ExpectedAction = { action: 'sit', actor: 'player', mode: 'sustained', contacts: ['seat'] };
const sitRequest: RequestFact = { action: 'sit', actor: 'player', partner: null, mode: 'sustained', contacts: ['seat'] };

void test('outcome: a sustained action that ended at its checkpoint fails whatever the outcome', () => {
  for (const outcome of ['cancelled', 'finished', 'interrupted']) {
    const problems = judgeAction(sitExpected, sitRequest, ev('accepted', ['contact', 'seat'], 'holding', ['ended', outcome])).join(';');
    assert.match(problems, /ended \(.*\) while it should still hold/, outcome);
  }
});

const heldEvents = (): EventFact[] => [{ type: 'accepted', seq: 1 }, { type: 'contact', contactId: 'seat', seq: 2 }, { type: 'holding', seq: 3 }];
const endEvent = (outcome: string, reason: string | null, seq: number): EventFact => ({ type: 'ended', outcome, reason, seq });
const walk = (seq: number, actorId: string | null, type = 'walkTo') => ({ seq, type, actorId });
const here = (commands: ReturnType<typeof walk>[], inputSeq = 10) => ({ actor: 'player', inputSeq, commands });

void test('release: ended:finished as the one new event passes, with or without commands', () => {
  const before = heldEvents();
  const verdict = judgeRelease(before, [...before, endEvent('finished', null, 12)], here([]));
  assert.deepEqual(verdict.problems, []);
  assert.equal(verdict.via, 'finished');
});

void test('release: interrupted:superseded passes only with a walkTo or turnTo for that actor between the input and the end', () => {
  const before = heldEvents();
  const after = [...before, endEvent('interrupted', 'superseded', 14)];
  const ok = judgeRelease(before, after, here([walk(12, 'player')]));
  assert.deepEqual(ok.problems, []);
  assert.match(ok.via, /superseded by walkTo for player \(command #12/);
  assert.deepEqual(judgeRelease(before, after, here([walk(13, 'player', 'turnTo')])).problems, []);
  // No command, a command for another actor, before the input, after the end, or of another type: all fail.
  for (const commands of [[], [walk(12, 'mama')], [walk(9, 'player')], [walk(15, 'player')], [walk(12, 'player', 'playAnimation')], [walk(12, null)]]) {
    assert.match(judgeRelease(before, after, here(commands)).problems.join(';'), /no walkTo or turnTo for player/, JSON.stringify(commands));
  }
});

void test('release: cancelled, other interrupt reasons, no end, two events and an end already present all fail', () => {
  const before = heldEvents();
  const commands = [walk(12, 'player')];
  assert.match(judgeRelease(before, [...before, endEvent('cancelled', null, 14)], here(commands)).problems.join(';'), /not finished or interrupted:superseded/);
  for (const reason of ['sceneChanged', 'participantRemoved', 'contextLost']) {
    assert.match(judgeRelease(before, [...before, endEvent('interrupted', reason, 14)], here(commands)).problems.join(';'), new RegExp(reason));
  }
  assert.match(judgeRelease(before, before, here(commands)).problems.join(';'), /no new event/);
  assert.match(judgeRelease(before, [...before, endEvent('finished', null, 14), endEvent('finished', null, 15)], here(commands)).problems.join(';'), /2 new events/);
  assert.match(judgeRelease(before, [...before, { type: 'contact', seq: 14 }], here(commands)).problems.join(';'), /not ended/);
  const already = [...before, endEvent('finished', null, 11)];
  assert.match(judgeRelease(already, already, here(commands)).problems.join(';'), /already ended before the input/);
});

void test('still holding: an unreleased sustained action must have no new ended', () => {
  const before = heldEvents();
  assert.deepEqual(judgeStillHolding(before, before), []);
  assert.deepEqual(judgeStillHolding(before, [...before, { type: 'contact', seq: 14 }]), []);
  for (const outcome of ['finished', 'cancelled', 'interrupted']) {
    assert.match(judgeStillHolding(before, [...before, endEvent(outcome, null, 14)]).join(';'), /does not release it/, outcome);
  }
  assert.match(judgeStillHolding(before.slice(0, 2), before.slice(0, 2)).join(';'), /not holding as the input began/);
  assert.match(judgeStillHolding([...before, endEvent('finished', null, 5)], [...before, endEvent('finished', null, 5)]).join(';'), /not holding as the input began/);
});

void test('decline: a drink or a handOff to the player after the decline fails', () => {
  assert.deepEqual(judgeAfterDecline([]), []);
  assert.deepEqual(judgeAfterDecline([{ action: 'sit', actor: 'player', partner: null }, { action: 'handOff', actor: 'player', partner: 'abuela' }]), []);
  assert.match(judgeAfterDecline([{ action: 'drink', actor: 'player', partner: null }]).join(';'), /a drink by player/);
  assert.match(judgeAfterDecline([{ action: 'handOff', actor: 'abuela', partner: 'player' }]).join(';'), /handOff by abuela to the player/);
});

void test('owner: a named owner, nobody, and a prop the host does not watch', () => {
  assert.equal(judgeOwner({ a: 'player', b: null }, ['a', 'b'], 'player'), null);
  assert.match(judgeOwner({ a: 'abuela', b: null }, ['a', 'b'], 'player') ?? '', /expected player/);
  assert.equal(judgeOwner({ a: null, b: null }, ['a', 'b'], null), null);
  assert.match(judgeOwner({ a: 'player', b: null }, ['a', 'b'], null) ?? '', /expected nobody/);
  // Absent from the map (not watched) is never read as nobody.
  assert.match(judgeOwner({}, ['a', 'b'], null) ?? '', /is watched|not watched/);
  assert.match(judgeOwner({ a: null }, ['a', 'b'], null) ?? '', /expected nobody/);
  assert.match(judgeOwner({}, ['a'], 'player') ?? '', /watched/);
});

void test('requests: one that no expectation lists is named with its action and actor', () => {
  const allowed = [{ action: 'sit', actor: 'player' }, { action: 'sit', actor: 'papa' }];
  assert.deepEqual(unlistedRequests([{ action: 'sit', actor: 'player' }, { action: 'sit', actor: 'papa' }], allowed), []);
  assert.deepEqual(unlistedRequests([{ action: 'sit', actor: 'player' }, { action: 'handOff', actor: 'mama' }], allowed), ['unlisted request handOff by mama']);
  assert.deepEqual(unlistedRequests([{ action: 'sit', actor: 'player' }], []), ['unlisted request sit by player']);
});

void test('cat: a gap larger than one step between samples is reported', () => {
  const at = (t: number): CatSample => ({ t, clip: 'stand', x: 0, z: 0 });
  assert.deepEqual(sampleGaps([at(0.1), at(0.2), at(0.3)], 0.1), []);
  assert.equal(sampleGaps([at(0.1), at(0.2), at(0.5)], 0.1).length, 1);
  assert.deepEqual(sampleGaps([], 0.1), []);
});

void test('cat: the incremental order tracker agrees with the whole-list test', () => {
  const wanted = ['idle', 'stand_up', 'walk', 'stand'];
  const seen = ['idle', 'stand_up', 'trot', 'stand'];
  const tracker = orderTracker(wanted);
  for (const clip of seen) tracker.push(clip);
  assert.equal(tracker.done, containsInOrder(seen, wanted));
  assert.equal(orderTracker(wanted).done, false);
});

void test('owner at contact: read from the owners logged with the contact, not from the end', () => {
  const log = [
    { event: { type: 'accepted', actionId: 'x' }, heldBy: { w: 'player' } },
    { event: { type: 'contact', actionId: 'x', contactId: 'transfer' }, heldBy: { w: 'abuela' } },
    { event: { type: 'ended', actionId: 'x' }, heldBy: { w: null } },
  ];
  assert.equal(judgeOwnerAtContact(log, 'x', 'transfer', ['w'], 'abuela'), null);
  assert.match(judgeOwnerAtContact(log, 'x', 'transfer', ['w'], 'player') ?? '', /at transfer: .*abuela|expected player/);
  assert.match(judgeOwnerAtContact(log, 'y', 'transfer', ['w'], 'abuela') ?? '', /no transfer contact/);
  assert.match(judgeOwnerAtContact(log.slice(2), 'x', 'transfer', ['w'], 'abuela') ?? '', /no transfer contact/);
});

void test('cat: a timeline with no measurable stand interval is not "still"', () => {
  const walkOnly: CatSample[] = [0, 0.1, 0.2].map((t, index) => ({ t, clip: 'walk', x: index * 0.1, z: 0 }));
  const verdict = judgeCat(walkOnly);
  assert.equal(verdict.stillWhenStopped, false);
  assert.match(verdict.problems.join(' '), /no stand interval/);
});

const CYCLE = ['idle', 'stand_up', 'walk', 'stand', 'sit_down', 'idle'] as const;
/** A complete good cycle: idle, stand up, walk 0.6 m (still while standing), stand, sit down, idle. */
const goodCycle = (from: number): CatSample[] => [
  sample(from, 'idle', 0), sample(from + 1, 'stand_up', 0),
  ...[0, 1, 2, 3].map((i) => sample(from + 2 + i, 'walk', 0.15 * i)),
  sample(from + 6, 'stand', 0.45), sample(from + 7, 'stand', 0.45), sample(from + 8, 'sit_down', 0.45), sample(from + 9, 'idle', 0.45),
];
/** The cat is mid-walk when the page opens: 3.5 cm of a walk that began before the first sample. */
const partialWalk = (): CatSample[] => [sample(0, 'walk', 0), sample(1, 'walk', 0.035)];

void test('cat cycle: a 3.5 cm partial walk before a complete good cycle passes (the cycle starts at its first idle)', () => {
  const timeline = [...partialWalk(), ...goodCycle(2)];
  assert.equal(cycleStart(timeline, CYCLE), 2);
  const verdict = judgeCatCycle(timeline, CYCLE);
  assert.deepEqual(verdict.problems, []);
  assert.equal(verdict.dropped, 2);
  assert.equal(judgeCat(timeline).moved, false, 'judged whole, the partial walk would have failed (negative control)');
});

void test('cat cycle: a short walk inside the cycle still fails', () => {
  const short = goodCycle(2).map((item) => (item.clip === 'walk' ? { ...item, x: item.x * 0.1 } : item));
  const verdict = judgeCatCycle([...partialWalk(), ...short], CYCLE);
  assert.equal(verdict.moved, false);
  assert.match(verdict.problems.join(' '), /walk leg/);
});

void test('cat cycle: a slide inside the cycle still fails', () => {
  const sliding = goodCycle(2).map((item) => (item.t === 8 ? { ...item, x: 0.52 } : item));
  const verdict = judgeCatCycle([...partialWalk(), ...sliding], CYCLE);
  assert.equal(verdict.stillWhenStopped, false);
  assert.match(verdict.problems.join(' '), /stand interval/);
});

void test('cat cycle: with no matching cycle the whole timeline is judged, so the known failures still show', () => {
  const noCycle = [...partialWalk(), sample(2, 'idle', 0.035), sample(3, 'stand_up', 0.035)];
  const verdict = judgeCatCycle(noCycle, CYCLE);
  assert.equal(verdict.start, null);
  assert.equal(verdict.moved, false);
});

const stream = (types: string[], contacts: string[] = ['sip']) => ({
  requests: [{ actionId: 'a1', action: 'drink', contacts }],
  events: types.map((type) => ({ type: type.startsWith('contact:') ? 'contact' : type, actionId: 'a1', ...type.startsWith('contact:') ? { contactId: type.slice(8) } : {} })),
});
const streamProblems = (types: string[], contacts?: string[]) => { const { requests, events } = stream(types, contacts); return judgeStream(requests, events); };

void test('stream: a good stream and a plain rejection are valid', () => {
  assert.deepEqual(streamProblems(['accepted', 'contact:sip', 'ended']), []);
  assert.deepEqual(streamProblems(['rejected']), []);
  assert.deepEqual(streamProblems(['accepted', 'holding']), []);
});

void test('stream: a wrong first event, anything after rejected or ended, two ends, a repeated or unrequested contact all fail', () => {
  assert.match(streamProblems(['contact:sip', 'ended']).join(' '), /first event is contact/);
  assert.match(streamProblems(['rejected', 'accepted']).join(' '), /after rejected/);
  assert.match(streamProblems(['accepted', 'ended', 'contact:sip']).join(' '), /after ended/);
  assert.match(streamProblems(['accepted', 'ended', 'ended']).join(' '), /more than one ended/);
  assert.match(streamProblems(['accepted', 'contact:sip', 'contact:sip', 'ended']).join(' '), /more than once/);
  assert.match(streamProblems(['accepted', 'contact:bite', 'ended']).join(' '), /was not asked for/);
  assert.match(streamProblems(['accepted', 'contact:sip', 'accepted']).join(' '), /accepted arrived again/);
});

void test('stream: an event for a request nobody logged fails', () => {
  assert.match(judgeStream([], [{ type: 'accepted', actionId: 'ghost' }]).join(' '), /no logged request started/);
});

void test('outcome: the wrong action, the wrong actor and the wrong target each fail', () => {
  const expected: ExpectedAction = { action: 'playBall', actor: 'player', target: 'item:patio_ball_small', mode: 'oneShot', contacts: ['kick'] };
  const request: RequestFact = { action: 'playBall', actor: 'player', partner: null, target: 'item:patio_ball_small', mode: 'oneShot', contacts: ['kick'] };
  const events: EventFact[] = [{ type: 'accepted' }, { type: 'contact', contactId: 'kick' }, { type: 'ended', outcome: 'finished' }];
  assert.deepEqual(judgeAction(expected, request, events), []);
  assert.match(judgeAction(expected, { ...request, actor: 'mama' }, events).join(' '), /actor is mama/);
  assert.match(judgeAction(expected, { ...request, action: 'sit' }, events).join(' '), /action is sit/);
  assert.match(judgeAction(expected, { ...request, target: 'item:ta_fh_patio_ball' }, events).join(' '), /target is item:ta_fh_patio_ball/);
  assert.match(judgeAction(expected, { action: 'playBall', actor: 'player', partner: null, mode: 'oneShot', contacts: ['kick'] }, events).join(' '), /target is null/);
});

void test('ball: each ball plays its own cue, an unknown ball plays none, other actions keep the step cues', () => {
  const step = ['house_la_bola_grande', 'house_la_bola_pequena'];
  assert.deepEqual(cuesFor('playBall', 'item:ta_fh_patio_ball', step), ['house_la_bola_grande']);
  assert.deepEqual(cuesFor('playBall', 'item:patio_ball_small', step), ['house_la_bola_pequena']);
  assert.deepEqual(cuesFor('playBall', 'item:something_else', step), []);
  assert.deepEqual(cuesFor('playBall', null, step), []);
  assert.deepEqual(cuesFor('playBall', 'item:patio_ball_small', ['house_la_bola_grande']), []);
  assert.deepEqual(cuesFor('sit', null, step), step);
  assert.equal(targetLabel({ kind: 'item', id: 'x' }), 'item:x');
  assert.equal(targetLabel({ kind: 'point' }), 'point');
  assert.equal(targetLabel(null), null);
});

const dump = (palabras: object) => ({ 'coqui.palabras.v1': JSON.stringify({ palabras, v: 1 }) });

void test('words: toma added or changed passes; empty, unchanged, missing or a different word fails', () => {
  assert.deepEqual(judgeWordAdded(dump({}), dump({ toma: { stage: 1 } })), []);
  assert.deepEqual(judgeWordAdded(dump({ toma: { stage: 1 } }), dump({ toma: { stage: 2 } })), []);
  assert.match(judgeWordAdded(dump({}), dump({})).join(' '), /empty/);
  assert.match(judgeWordAdded(dump({ toma: { stage: 1 } }), dump({ toma: { stage: 1 } })).join(' '), /did not change/);
  assert.match(judgeWordAdded(dump({}), dump({ agua: { stage: 1 } })).join(' '), /no entry for "toma"/);
  assert.match(judgeWordAdded({}, dump({ toma: {} })).join(' '), /no coqui.palabras.v1 key/);
  assert.match(judgeWordAdded(dump({}), { 'coqui.palabras.v1': 'not json' }).join(' '), /not JSON/);
});

void test('words: the same map after a restart or a repeat passes; any change fails', () => {
  assert.deepEqual(judgeWordsKept(dump({ toma: { stage: 1 } }), dump({ toma: { stage: 1 } }), 'restart'), []);
  assert.match(judgeWordsKept(dump({ toma: { stage: 1 } }), dump({ toma: { stage: 2 } }), 'repeat').join(' '), /changed/);
});

const goodPbr = (): PbrReading => ({
  requested: pbrFiles().map((file) => ({ file, status: 200 })),
  decoded: pbrFiles().map((file) => ({ file, ok: true, width: 512, height: 512 })),
  visibleMeshes: 3, maxEdge: 512,
});

void test('textures: every map requested, answered and decoded with a visible user passes; a missing, 404, undecodable or unused one fails', () => {
  assert.equal(pbrFiles().length, 18);
  assert.deepEqual(judgePbr(goodPbr(), true), []);
  const good = goodPbr();
  assert.match(judgePbr({ ...good, requested: good.requested.filter((item) => item.file !== 'stucco_nor.webp') }, true).join(' '), /stucco_nor.webp was never requested/);
  assert.match(judgePbr({ ...good, requested: good.requested.map((item) => (item.file === 'wood_dark_diff.webp' ? { ...item, status: 404 } : item)) }, true).join(' '), /wood_dark_diff.webp was answered 404/);
  assert.match(judgePbr({ ...good, decoded: good.decoded.map((item) => (item.file === 'cobblestone_rough.webp' ? { ...item, ok: false } : item)) }, true).join(' '), /cobblestone_rough.webp does not decode/);
  assert.match(judgePbr({ ...good, visibleMeshes: 0 }, true).join(' '), /no visible mesh/);
  assert.deepEqual(judgePbr({ ...good, visibleMeshes: 0 }, false), []);
});

void test('scrub: absolute local paths leave failure text; relative names and routes stay', () => {
  assert.equal(scrubPaths('failed at /Users/someone/work/repo/a.ts:12:3 and /qa-pbr/x.webp'), 'failed at <local path> and /qa-pbr/x.webp');
  assert.equal(scrubPaths('open file:///private/tmp/x/y.png now'), 'open <local path> now');
  assert.equal(scrubPaths('in /opt/build here', ['/opt/build']), 'in <local> here');
  assert.doesNotMatch(scrubJson({ failures: ['at /home/a/b.ts:1\nnext'] }), /\/home/);
});

void test('cancel: a proper cancel passes; two ends, a late sip, a wrong outcome or events after the end fail; a late event shows', () => {
  const ok: EventFact[] = [{ type: 'accepted' }, { type: 'ended', outcome: 'cancelled' }];
  assert.deepEqual(judgeCancel(ok), []);
  assert.match(judgeCancel([{ type: 'accepted' }, { type: 'ended', outcome: 'finished' }]).join(' '), /not cancelled or interrupted/);
  assert.match(judgeCancel([...ok, { type: 'ended', outcome: 'cancelled' }]).join(' '), /exactly once/);
  assert.match(judgeCancel([...ok, { type: 'contact', contactId: 'sip' }]).join(' '), /continue after|sip landed/);
  assert.match(lateEvents(ok, [...ok, { type: 'contact', contactId: 'sip' }]).join(' '), /changed after the first read/);
  assert.deepEqual(lateEvents(ok, ok), []);
});

void test('drink and held: exactly one drink by the player; the engine holds exactly the hand-written item', () => {
  assert.deepEqual(judgeDrinkRequests([{ action: 'drink', actor: 'player' }], 'x'), []);
  assert.match(judgeDrinkRequests([], 'x').join(' '), /0 drink requests/);
  assert.match(judgeDrinkRequests([{ action: 'drink', actor: 'player' }, { action: 'drink', actor: 'player' }], 'x').join(' '), /2 drink requests/);
  assert.match(judgeDrinkRequests([{ action: 'drink', actor: 'abuela' }], 'x').join(' '), /requested by abuela/);
  assert.equal(judgeHeld('item_water', 'item_water', 'x'), null);
  assert.match(judgeHeld(null, 'item_water', 'x') ?? '', /holding null, expected item_water/);
});

void test('a drink that uses the juice glass where the water is expected fails, in the request and in the hand', () => {
  const water: ExpectedAction = { action: 'drink', actor: 'player', mode: 'oneShot', contacts: ['sip'], vessel: 'ta_fh_front_water' };
  const ok: RequestFact = { action: 'drink', actor: 'player', partner: null, mode: 'oneShot', contacts: ['sip'], vessel: 'ta_fh_front_water', contactProps: ['ta_fh_front_water'] };
  const sip = (prop: string, effect = 'touch', from = 'player'): EventFact => ({ type: 'contact', contactId: 'sip', effect, prop: { id: prop }, from: { id: from } });
  const events: EventFact[] = [{ type: 'accepted' }, sip('ta_fh_front_water'), { type: 'ended', outcome: 'finished' }];
  assert.deepEqual(judgeAction(water, ok, events), []);
  // The request and the hand are right, but the emitted sip itself names the juice, a grab, or Abuela.
  const emitted = (event: EventFact) => judgeAction(water, ok, [{ type: 'accepted' }, event, { type: 'ended', outcome: 'finished' }]).join(';');
  assert.match(emitted(sip('ta_fh_front_juice')), /emitted sip touches ta_fh_front_juice, expected ta_fh_front_water/);
  assert.match(emitted(sip('ta_fh_front_water', 'grab')), /effect grab, expected touch/);
  assert.match(emitted(sip('ta_fh_front_water', 'touch', 'abuela')), /made by abuela, expected player/);
  assert.match(emitted({ type: 'contact', contactId: 'sip' }), /touches null/);
  const swapped = judgeAction(water, { ...ok, vessel: 'ta_fh_front_juice', contactProps: ['ta_fh_front_juice'] }, events).join(';');
  assert.match(swapped, /vessel is ta_fh_front_juice, expected ta_fh_front_water/);
  assert.match(swapped, /contacts touch \[ta_fh_front_juice\]/);
  assert.match(judgeAction(water, { ...ok, contactProps: ['ta_fh_front_juice'] }, events).join(';'), /contacts touch/);
  assert.match(judgeAction(water, { action: 'drink', actor: 'player', partner: null, mode: 'oneShot', contacts: ['sip'], vessel: null }, events).join(';'), /vessel is null/);
  const owners = (water: string | null, juice: string | null) => ({ ta_fh_front_water: water, ta_fh_front_juice: juice });
  const log = (at: [string | null, string | null][]) => ['accepted', 'contact', 'ended'].map((type, index) => ({
    event: { type, actionId: 'd1', ...(type === 'contact' ? { contactId: 'sip' } : {}) }, heldBy: owners(...(at[index] ?? [null, null])) }));
  assert.deepEqual(judgeVesselHeld(log([['player', null], ['player', null], [null, null]]), 'd1', 'ta_fh_front_water', 'player'), []);
  // The kid holds the juice through the sip while the request names the water: the hand gives it away.
  assert.match(judgeVesselHeld(log([[null, 'player'], [null, 'player'], [null, null]]), 'd1', 'ta_fh_front_water', 'player').join(';'), /at contact:sip ta_fh_front_water is owned by null/);
  assert.match(judgeVesselHeld(log([['player', null], ['player', null], ['player', null]]), 'd1', 'ta_fh_front_water', 'player').join(';'), /still owned by player/);
  assert.match(judgeVesselHeld(log([['player', null], ['player', null], [null, null]]), 'd1', 'porch_table_glass', 'player').join(';'), /not watched/);
  assert.match(judgeVesselHeld([], 'd1', 'ta_fh_front_water', 'player').join(';'), /no event/);
});

void test('reduced motion must settle with reducedMotion and the animated drink must not', () => {
  const animated = { presentation: 'animated', degraded: ['propAssetMissing'] };
  const settled = { presentation: 'settled', degraded: ['reducedMotion', 'propAssetMissing'] };
  assert.deepEqual(judgePresentation(animated, settled), []);
  assert.deepEqual(judgePresentation({ presentation: 'animated', degraded: [] }, { presentation: 'settled', degraded: ['reducedMotion'] }), []);
  // The preference ignored: both animated.
  assert.match(judgePresentation(animated, animated).join(';'), /with the preference the drink is animated, expected settled/);
  assert.match(judgePresentation(animated, { presentation: 'settled', degraded: [] }).join(';'), /does not name reducedMotion/);
  assert.match(judgePresentation(settled, settled).join(';'), /without the preference the drink is settled/);
  assert.match(judgePresentation(null, settled).join(';'), /never accepted/);
});

void test('a decoded 1024 px map or model texture breaks the 512 px limit even when no visible material holds it', () => {
  const maps = [{ file: 'stucco_diff.webp', ok: true, width: 512, height: 512 }, { file: 'cobblestone_diff.webp', ok: true, width: 1024, height: 1024 }];
  const result = textureEdgeViolations(maps, [{ model: 'house_sofa', maxTextureEdge: 512 }, { model: 'house_bed', maxTextureEdge: 2048 }], 512);
  assert.match(result.maps.join(';'), /^texture edge 1024 > 512 in the shipped map cobblestone_diff\.webp/);
  assert.match(result.models.join(';'), /^texture edge 2048 > 512 in the model house_bed/);
  assert.equal(result.maxEdge, 2048);
  assert.deepEqual(textureEdgeViolations(maps.slice(0, 1), [], 512), { maps: [], models: [], maxEdge: 512 });
});

void test('framing groups by the measured zoom and says when there is nothing to compare', () => {
  const frame = (from: string, step: number, x: number, arrivalStep = 2) => ({ from, viewportKey: '390x844', requestedCamera: step === 1 ? 'overview' : 'follow', entered: true,
    cameraMode: step === 1 ? 'overview' : 'follow', camera: { zoomStep: step, yaw: x }, exits: [],
    arrival: { cameraMode: arrivalStep === 1 ? 'overview' : 'follow', camera: { zoomStep: arrivalStep, yaw: x + 1 }, exits: [] } });
  const groups = framingDifferences([frame('kitchen', 1, 0), frame('patio', 1, 0.5), frame('bedroom', 2, 3)]);
  const overview = groups.find((group) => group.group === '390x844/overview');
  assert(overview);
  assert.deepEqual(overview.origins, ['kitchen', 'patio']);
  assert.equal(overview.comparable, true);
  assert.equal(overview.spread['camera.yaw'], 0.5);
  const follow = groups.find((group) => group.group === '390x844/follow');
  assert(follow);
  assert.equal(follow.comparable, false);
  // The arrivals all measured the follow step, whatever camera was asked for, and are compared together.
  const arrivals = groups.find((group) => group.group === '390x844/arrival/follow');
  assert(arrivals);
  assert.deepEqual(arrivals.origins, ['kitchen', 'patio', 'bedroom']);
  assert.equal(arrivals.spread['camera.yaw'], 3);
  // One neighbour entered twice (once per requested camera) is still one origin: nothing to compare.
  const twice = framingDifferences([frame('kitchen', 1, 0), frame('kitchen', 2, 0)]).find((group) => group.group === '390x844/arrival/follow');
  assert(twice);
  assert.deepEqual(twice.origins, ['kitchen', 'kitchen']);
  assert.equal(twice.comparable, false);
});

void test('stream: an unanswered request, a rejection after acceptance and a second holding fail', () => {
  const req = (actionId: string) => ({ actionId, action: 'sit', contacts: ['seat'] });
  assert.match(judgeStream([req('a1'), req('a2')], [{ type: 'accepted', actionId: 'a1' }]).join(';'), /a2: the request was never answered/);
  assert.match(judgeStream([req('a1')], [{ type: 'accepted', actionId: 'a1' }, { type: 'rejected', actionId: 'a1' }]).join(';'), /rejected arrived after other events/);
  assert.match(judgeStream([req('a1')], [{ type: 'accepted', actionId: 'a1' }, { type: 'contact', actionId: 'a1', contactId: 'seat' }, { type: 'holding', actionId: 'a1' }, { type: 'holding', actionId: 'a1' }]).join(';'), /more than one holding/);
  assert.deepEqual(judgeStream([req('a1')], [{ type: 'accepted', actionId: 'a1' }, { type: 'contact', actionId: 'a1', contactId: 'seat' }, { type: 'holding', actionId: 'a1' }, { type: 'ended', actionId: 'a1' }]), []);
});

void test('words: an empty array or an empty object is not a word record', () => {
  const dump = (palabras: unknown) => ({ 'coqui.palabras.v1': JSON.stringify({ palabras, v: 1 }) });
  assert.match(judgeWordAdded(dump({}), dump({ toma: [] })).join(';'), /not a word record/);
  assert.match(judgeWordAdded(dump({}), dump({ toma: {} })).join(';'), /not a word record/);
  assert.deepEqual(judgeWordAdded(dump({}), dump({ toma: { seen: 1 } })), []);
});

void test('stream: two requests under one action id fail, even when one of them is answered', () => {
  const req = { actionId: 'a1', action: 'drink', contacts: ['sip'] };
  assert.match(judgeStream([req, req], [{ type: 'accepted', actionId: 'a1' }]).join(';'), /a1: 2 requests share this action id/);
});
