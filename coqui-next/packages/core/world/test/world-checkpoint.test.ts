import { tapObject, townItemProgressKey, travelTo, type TownActionEvent, type TownActionRequest } from '@coqui/contracts';
import { beforeAll, expect, onTestFinished, test, vi } from 'vitest';
import {
  restoreMulberry32, TownWorldEngine, type TownWorldCheckpoint, type TownWorldCheckpointOptions,
} from '../src/index';
import { loadFamilyHouseFixture } from './family-house-fixture';
import { FakeClock, loadSpanish, requireValue, testProgress, testWorld } from './support';

let pack: Awaited<ReturnType<typeof loadSpanish>>;
beforeAll(async () => { pack = await loadSpanish(); });

const juice = 'item_juice';
const water = 'item_water';
const pick = (itemId: string) => ({ type: 'submitListeningPick', itemId }) as const;
const say = (text: string) => ({
  type: 'submitSpeech', result: { alternatives: [text], confidence: 0.98, msToSound: null, error: null },
}) as const;
const bed = tapObject('ta_fh_bedroom_bed');

function jsonRoundTrip(checkpoint: TownWorldCheckpoint): TownWorldCheckpoint {
  return JSON.parse(JSON.stringify(checkpoint)) as TownWorldCheckpoint;
}

function fork(
  checkpoint: TownWorldCheckpoint, config: Omit<TownWorldCheckpointOptions, 'clock' | 'progress'> = { pack },
) {
  const clock = new FakeClock(checkpoint.nowMs);
  const progress = testProgress(clock);
  progress.import(checkpoint.progressExport);
  const branch = TownWorldEngine.fromCheckpoint(checkpoint, { ...config, clock, progress });
  onTestFinished(() => { branch.dispose(); });
  return { branch, clock, progress };
}

test.each([true, false])('listening branch restores grading with a consumed challenge of %s', (alreadyGraded) => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const world = testWorld(pack, { clock, progress, rng: restoreMulberry32(14, 0) });
  const item = requireValue(pack.items[juice]);
  const key = townItemProgressKey(item);
  world.startListeningChallenge({ targetWordId: juice, optionItemIds: [juice, water, 'item_bed'] });
  if (alreadyGraded) expect(world.dispatch(pick(water))).toMatchObject({ correct: false });

  const checkpoint = jsonRoundTrip(world.captureCheckpoint());
  expect(checkpoint.activeChallengeConsumed).toBe(alreadyGraded);
  const { branch, progress: restoredProgress } = fork(checkpoint);

  expect(branch.dispatch(pick(juice))).toEqual(world.dispatch(pick(juice)));
  expect(restoredProgress.word(key)?.ear.n).toBe(1);
  expect(restoredProgress.export()).toBe(progress.export());
  expect(branch.captureCheckpoint()).toEqual(world.captureCheckpoint());
});

test('pending wrong speech restores its confirmation context through JSON', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const world = testWorld(pack, { clock, progress, rng: restoreMulberry32(9, 0) });
  world.startSpeakingChallenge({ targetWordId: juice, sceneItemIds: [juice, water] });
  expect(world.dispatch(say(requireValue(pack.items[water]).lemma))).toMatchObject({ kind: 'wrongValidItem' });
  const checkpoint = jsonRoundTrip(world.captureCheckpoint());
  expect(checkpoint.world.activeChallenge?.pendingWrongItemId).toBe(water);
  expect(checkpoint.activeChallengeConsumed).toBe(false);

  const { branch, progress: restoredProgress } = fork(checkpoint);
  expect(branch.confirmWrongSpokenItem()).toEqual(world.confirmWrongSpokenItem());
  expect(restoredProgress.export()).toBe(progress.export());
  expect(restoredProgress.word(townItemProgressKey(requireValue(pack.items[juice])))?.mouth.n).toBe(1);
});

test('capture and restore leave the cached snapshot timestamp and RNG alone with the clock ahead', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const rng = restoreMulberry32(314159, 0);
  const world = testWorld(pack, { clock, progress, rng });
  world.startListeningChallenge({ targetWordId: juice });
  const originalSnapshot = world.state;
  const cursor = rng.cursor;
  const snapshotTime = clock.now;
  clock.now += 12 * 60 * 60 * 1000;

  const checkpoint = world.captureCheckpoint();
  const persisted = jsonRoundTrip(checkpoint);
  expect(persisted).toEqual(checkpoint);
  expect(checkpoint.nowMs).toBe(clock.now);
  expect(checkpoint.world.lastSnapshotAtMs).toBe(snapshotTime);
  expect(checkpoint.rng).toEqual(cursor);
  expect(rng.cursor).toEqual(cursor);
  expect(world.state).toBe(originalSnapshot);
  expect(checkpoint.world.snapshot.activePrompt).not.toBe(originalSnapshot.activePrompt);

  const { branch } = fork(persisted);
  expect(branch.state).toEqual(originalSnapshot);
  expect(branch.state.activePrompt).not.toBe(originalSnapshot.activePrompt);
  expect(Object.isFrozen(branch.state)).toBe(true);
  expect(Object.isFrozen(branch.state.activePrompt?.options[0])).toBe(true);
  expect(branch.captureCheckpoint()).toEqual(checkpoint);
  Object.assign(requireValue(persisted.world.snapshot.activePrompt), { text: 'changed checkpoint' });
  Object.assign(persisted.world.dailyState, { weather: 'changed checkpoint' });
  expect(branch.captureCheckpoint()).toEqual(checkpoint);
  expect(world.captureCheckpoint()).toEqual(checkpoint);
});

test('restores active prompt identity for a session recheck and matches the seeded tail', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const world = testWorld(pack, { clock, progress, rng: restoreMulberry32(314159, 0) });
  world.recordWordMet(juice);
  const prompt = requireValue(world.startA1SessionRecheckPrompt());
  const checkpoint = jsonRoundTrip(world.captureCheckpoint());

  const { branch } = fork(checkpoint);
  const restoredPrompt = requireValue(branch.state.activePrompt);
  expect(branch.submitA1SessionRecheck(prompt, juice)).toMatchObject({ reason: 'stale_session_recheck' });
  expect(branch.submitA1SessionRecheck(restoredPrompt, juice)).toEqual(world.submitA1SessionRecheck(prompt, juice));
  expect(branch.dispatch({ type: 'sleepAtHome' })).toEqual(world.dispatch({ type: 'sleepAtHome' }));
  expect(branch.startListeningChallenge({ targetWordId: water })).toEqual(world.startListeningChallenge({ targetWordId: water }));
  expect(branch.captureCheckpoint()).toEqual(world.captureCheckpoint());
});

test('restores ledger contacts and completed stop IDs independently of the original engine', () => {
  const world = testWorld(pack, { rng: restoreMulberry32(4, 0) });
  const actor = { kind: 'actor', id: 'actor-1' } as const;
  const request: TownActionRequest = {
    version: 1, actionId: 'sit-1', action: 'sit', mode: 'sustained', roomId: 'room',
    actor, target: { kind: 'spot', id: 'chair' }, partner: null, vessel: null, gear: [],
    contacts: [{ id: 'seat', effect: 'touch', prop: null }],
  };
  const touch: TownActionEvent = {
    type: 'contact', actionId: request.actionId, contactId: 'seat', effect: 'touch', prop: null, from: actor, to: null,
  };
  world.completeStop({ stopId: 'first', rewardMoney: 3, countsAsNeed: false });
  expect(world.openAction(request)).toBe('opened');
  expect(world.admitAction({ type: 'accepted', actionId: request.actionId, presentation: 'animated', degraded: [] }))
    .toEqual({ admitted: true });
  expect(world.admitAction(touch)).toEqual({ admitted: true });

  const { branch } = fork(jsonRoundTrip(world.captureCheckpoint()));
  expect(branch.actionStatus(request.actionId)).toBe('running');
  expect(branch.openAction(request)).toBe('duplicate');
  expect(branch.admitAction(touch)).toEqual({ admitted: false, reason: 'duplicateContact' });
  expect(branch.admitAction({ type: 'holding', actionId: request.actionId })).toEqual({ admitted: true });
  expect(branch.actionStatus(request.actionId)).toBe('holding');
  expect(world.actionStatus(request.actionId)).toBe('running');
  expect(branch.dispatch({ type: 'completeStop', stopId: 'first', rewardMoney: 3 })).toMatchObject({
    reason: 'duplicate_stop_id',
  });
  expect(branch.completeStop({ stopId: 'first', rewardMoney: 3 })).toMatchObject({
    timeBlock: 'midday', passedOut: false,
  });
  expect(branch.state.money).toBe(3);
  expect(branch.stopsCompletedInTownDay).toBe(1);
});

test('restores the armed bed and an armed quiet-bubble choice', () => {
  const world = testWorld(pack, { rng: restoreMulberry32(6, 0) });
  world.dispatch(travelTo('family_house', 'family_house_bedroom'));
  expect(world.dispatch(bed)).toMatchObject({ type: 'townObjectReactedEvent' });
  const { branch } = fork(jsonRoundTrip(world.captureCheckpoint()));
  expect(branch.dispatch(bed)).toEqual(world.dispatch(bed));
  expect(branch.state.townDay).toBe(2);

  const config = { pack, initialLearnerLevel: 'a2', quietMode: true } as const;
  const quiet = testWorld(pack, { ...config, rng: restoreMulberry32(6, 0) });
  quiet.startQuietBubblePrompt({
    speakerId: 'mama', promptText: 'Choose',
    options: ['one', 'two'].map((id) => ({ id, label: id, clipId: null, itemId: null })),
  });
  const reply = { type: 'submitQuietBubble', optionId: 'one' } as const;
  quiet.dispatch(reply);
  const restored = fork(jsonRoundTrip(quiet.captureCheckpoint()), config).branch;
  expect(restored.armedQuietBubbleOptionId).toBe('one');
  expect(restored.dispatch(reply)).toEqual(quiet.dispatch(reply));
  expect(restored.state.activePrompt).toBeNull();
});

test('keeps Family House lazy until viewed and restores queued beats and speech availability with a fresh cue', async () => {
  const fixture = await loadFamilyHouseFixture();
  const config = { pack: fixture.pack, familyHouse: { ...fixture.options, speechAvailable: true } };
  const world = testWorld(config.pack, { familyHouse: config.familyHouse, rng: restoreMulberry32(6, 0) });
  const idle = world.captureCheckpoint();
  expect(idle.familyHouse?.state).toBeNull();
  expect(fork(jsonRoundTrip(idle), config).branch.captureCheckpoint().familyHouse?.state).toBeNull();

  world.setFamilyHouseSpeechAvailable(false);
  const first = requireValue(world.familyHouse);
  expect(world.dispatchFamilyHouse(first.cue, { kind: 'npc', id: 'mama' })).toBe(true);
  const current = requireValue(world.familyHouse);
  const playback = requireValue(current.playback);
  const checkpoint = jsonRoundTrip(world.captureCheckpoint());
  const { branch } = fork(checkpoint, config);
  expect(checkpoint.familyHouse?.speechAvailable).toBe(false);
  expect(requireValue(checkpoint.familyHouse?.state).beats.length).toBeGreaterThan(0);
  expect(branch.captureCheckpoint()).toEqual(checkpoint);

  const restored = requireValue(branch.familyHouse);
  expect(restored.playback).toEqual(playback);
  expect(restored.cue).not.toBe(current.cue);
  const finished = { kind: 'played', lineKey: playback.lineKey, clipId: playback.clipId } as const;
  expect(branch.dispatchFamilyHouse(current.cue, finished)).toBe(false);
  expect(branch.dispatchFamilyHouse(restored.cue, finished)).toBe(true);
  expect(world.dispatchFamilyHouse(current.cue, finished)).toBe(true);
  expect(branch.captureCheckpoint()).toEqual(world.captureCheckpoint());
});

test('rejects opaque RNG capture and mismatched restore without progress writes', () => {
  const opaque = testWorld(pack);
  expect(() => opaque.captureCheckpoint()).toThrow(/restoreMulberry32/);
  expect(opaque.completeStop({ rewardMoney: 2 })).toMatchObject({ passedOut: false });
  const checkpoint = testWorld(pack, { rng: restoreMulberry32(6, 0) }).captureCheckpoint();
  const clock = new FakeClock(checkpoint.nowMs);
  const progress = testProgress(clock);
  progress.import(checkpoint.progressExport);
  const setSetting = vi.spyOn(progress, 'setSetting');
  const importSave = vi.spyOn(progress, 'import');
  const options = { pack, clock, progress };
  expect(() => TownWorldEngine.fromCheckpoint({ ...checkpoint, version: 0 } as unknown as TownWorldCheckpoint, options))
    .toThrow(/version/);
  clock.now += 1;
  expect(() => TownWorldEngine.fromCheckpoint(checkpoint, options)).toThrow(/clock mismatch/);
  clock.now -= 1;
  const mismatched = testProgress(clock);
  mismatched.setSetting('checkpoint-test', true);
  expect(() => TownWorldEngine.fromCheckpoint(checkpoint, { ...options, progress: mismatched })).toThrow(/progress mismatch/);
  const branch = TownWorldEngine.fromCheckpoint(checkpoint, options);
  branch.dispose();
  expect(setSetting).not.toHaveBeenCalled();
  expect(importSave).not.toHaveBeenCalled();
});
