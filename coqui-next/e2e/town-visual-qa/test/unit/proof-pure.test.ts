// Unit tests of the pure parts of the proof harness. Run by the default `test` with `node --test`.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { containsInOrder, judgeCat, orderTracker, sampleGaps, type CatSample } from '../proof-cat.ts';
import { bodyTracks, morphTracks, type MotionTrack } from '../proof-motion-tracks.ts';
import { cameraSettled, type CameraReading } from '../proof-settle.ts';
import { parseSelection } from '../proof-select.ts';
import { judgeCoverage, type PageAssets } from '../proof-coverage.ts';
import { mapContacts, pickRequest, type AuthoredContact } from '../proof-contacts.ts';
import { judgeAction, judgeOwner, judgeAfterDecline, judgeOwnerAtContact, judgeRelease, judgeStillHolding, unlistedRequests, type EventFact, type ExpectedAction, type RequestFact } from '../proof-outcome.ts';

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
