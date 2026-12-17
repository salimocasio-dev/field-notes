import { makeCharacterAppearance, townItemProgressKey, type TownItem, type TownSave } from '@coqui/contracts';
import type { StageExamResult } from '@coqui/progress';
import { beforeAll, expect, it } from 'vitest';
import { extractA1Stages, isA1GraduationReadyForPack, type TownA1Stage } from '../src/index';
import { loadFamilyHouseFixture } from './family-house-fixture';
import { FakeClock, requireValue, testProgress, testWorld } from './support';

let fixture: Awaited<ReturnType<typeof loadFamilyHouseFixture>>;
beforeAll(async () => { fixture = await loadFamilyHouseFixture(); });

function required(stage: TownA1Stage): readonly TownItem[] {
  return stage.coreItems.length > 0 ? stage.coreItems : stage.items;
}

function exam(points: number, at: number): StageExamResult {
  return {
    stage: 'a1', completedAtMs: at, groupPassThreshold: 30,
    reading: { skill: 'reading', points, maxPoints: 25 },
    writing: { skill: 'writing', points, maxPoints: 25 },
    listening: { skill: 'listening', points, maxPoints: 25 },
    speaking: { skill: 'speaking', points, maxPoints: 25 },
  };
}

it('uses the real ten numeric stages and a sequential 75 percent met gate', { timeout: 15_000 }, () => {
  const { pack } = fixture;
  const ids = Array.from({ length: 10 }, (_, index) => `a1_${String(index + 1)}`);
  const stages = extractA1Stages(pack);
  expect(stages.map((stage) => stage.id)).toEqual(ids);
  const progress = testProgress();
  const world = testWorld(pack, { progress });
  const finalStage = requireValue(stages.at(-1));
  for (const item of required(finalStage)) progress.markMet(townItemProgressKey(item));
  expect([...world.unlockedA1Stages]).toEqual(ids.slice(0, 1));
  for (const [index, stage] of stages.slice(0, -1).entries()) {
    expect([...world.unlockedA1Stages]).toEqual(ids.slice(0, index + 1));
    const items = required(stage);
    const minimum = Math.ceil(items.length * 0.75);
    for (const item of items.slice(0, minimum - 1)) progress.markMet(townItemProgressKey(item));
    expect(world.a1Stage).toBe(stage.id);
    const key = townItemProgressKey(requireValue(items[minimum - 1]));
    progress.markMet(key);
    expect(progress.needsSessionRecheck(key)).toBe(true);
    expect([...world.unlockedA1Stages]).toEqual(ids.slice(0, index + 2));
  }
  expect(world.a1Stage).toBe('a1_10');
});

it('excludes quest lookup items at the exact 80 percent boundary and waits for a passed DELE exam', () => {
  const { pack } = fixture;
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const known = Object.values(pack.items).filter((item) => item.level === 'a1' && item.isCore &&
    !item.tags.has('quest_lookup')).slice(0, 5);
  const lookup = { ...requireValue(known[0]), id: 'test_quest_lookup', lemma: 'lookup', tags: new Set(['quest_lookup']) };
  const subset = { ...pack, items: Object.fromEntries([...known, lookup].map((item) => [item.id, item])) };
  const world = testWorld(subset, { progress, clock });
  for (const item of known.slice(0, 3)) progress.markMet(townItemProgressKey(item));
  expect(world.a1ExamHandoff).toBeNull();
  progress.markMet(townItemProgressKey(requireValue(known[3])));
  expect(isA1GraduationReadyForPack(subset, progress)).toBe(false);
  expect(world.a1ExamHandoff).toEqual({ kind: 'stageExam', stage: 'a1', format: 'dele' });
  expect(world.canMoveOut).toBe(false);
  expect(world.completeMoveOut()).toBeNull();
  progress.saveStageExamResult(exam(14, clock.now));
  expect(progress.stageExamPassed('a1')).toBe(false);
  expect(world.isA1KidMode).toBe(true);
  expect(world.a1ExamHandoff).not.toBeNull();
  expect(world.completeMoveOut()).toBeNull();

  const kid = world.exportSave();
  clock.now += 1;
  progress.saveStageExamResult(exam(15, clock.now));
  const resumedKid = testWorld(subset, { clock, progress, initialSave: kid });
  expect(resumedKid.lifeStage).toBe('a1_kid');
  expect(resumedKid.a1ExamHandoff).toBeNull();
  expect(resumedKid.canMoveOut).toBe(true);
  expect(resumedKid.dispatch({ type: 'travelTo', buildingId: 'home', roomId: null })).toMatchObject({ type: 'townNoOpEvent' });
  const moved = resumedKid.completeMoveOut();
  expect(moved).toMatchObject({ kind: 'movedOut', buildingId: 'home', save: {
    worldFlags: { movedOut: true, lifeStage: 'a2_adult' },
  } });
  expect(resumedKid.completeMoveOut()).toBeNull();
  resumedKid.loadSave(kid);
  expect(resumedKid.activeHomeBuildingId).toBe('home');
  expect(resumedKid.state.currentBuildingId).toBe('home');
  expect(resumedKid.canMoveOut).toBe(false);
  const adult = testWorld(subset, { initialSave: requireValue(moved).save });
  expect(adult.lifeStage).toBe('a2_adult');
  expect(adult.familyHouse).toBeNull();
  expect(adult.canMoveOut).toBe(false);
  adult.loadSave(kid);
  expect(adult.exportSave().worldFlags).toMatchObject({ lifeStage: 'a2_adult', movedOut: true });
  expect(adult.activeHomeBuildingId).toBe('home');
});

it('preserves legacy kid saves until grow-up and starts a fresh A2 learner at the adult home', () => {
  const { pack, options } = fixture;
  const source = testWorld(pack);
  const original = source.exportSave();
  const flags = { ...original.worldFlags };
  delete flags['lifeStage'];
  delete flags['movedOut'];
  const legacyKid: TownSave = {
    ...original,
    appearance: makeCharacterAppearance({ ...original.appearance, bodyId: 'body_child' }),
    worldFlags: { ...flags, characterCreated: true, keep: ['other-flag'] },
  };
  const newKid = testWorld(pack, { initialSave: legacyKid, familyHouse: options });
  expect(newKid.canMoveOut).toBe(false);
  expect(newKid.exportSave().worldFlags['keep']).toEqual(['other-flag']);
  const promotedLegacy = testWorld(pack, { initialSave: legacyKid, initialLearnerLevel: 'a2', familyHouse: options });
  expect(promotedLegacy.lifeStage).toBe('a1_kid');
  expect(promotedLegacy.completeMoveOut()?.save.worldFlags['movedOut']).toBe(true);
  const freshAdult = testWorld(pack, { initialLearnerLevel: 'a2', familyHouse: options });
  expect(freshAdult).toMatchObject({ lifeStage: 'a2_adult', movedOut: true, canMoveOut: false, familyHouse: null });
  expect(freshAdult.state.currentBuildingId).toBe('home');
  expect(freshAdult.exportSave().worldFlags['quest.family_house']).toBeUndefined();
});

it('preserves pending listening rechecks across wrong, stale and resumed answers', () => {
  const { pack, options } = fixture;
  const progress = testProgress();
  const item = requireValue(pack.items['item_door']);
  const key = townItemProgressKey(item);
  progress.markMet(key);
  const world = testWorld(pack, { progress, quietMode: true, familyHouse: options });
  const prompt = world.startA1SessionRecheckPrompt();
  expect(prompt?.dueWordId).toBe(item.id);
  const wrong = prompt?.options.find((option) => option.itemId !== item.id);
  expect(wrong).toBeDefined();
  expect(world.submitA1SessionRecheck(requireValue(prompt), requireValue(wrong).id)).toMatchObject({ correct: false });
  expect(world.state.activePrompt).toBeNull();
  expect(world.submitA1SessionRecheck(requireValue(prompt), item.id)).toMatchObject({ type: 'townNoOpEvent' });
  expect(progress.needsSessionRecheck(key)).toBe(true);
  expect(progress.word(key)?.ear).toMatchObject({ n: 1, bien: 0, fallos: 1 });

  const resumed = testWorld(pack, { progress, initialSave: world.exportSave(), familyHouse: options });
  expect(progress.needsSessionRecheck(key)).toBe(true);
  const fresh = resumed.startA1SessionRecheckPrompt();
  expect(resumed.submitA1SessionRecheck(requireValue(prompt), item.id)).toMatchObject({ type: 'townNoOpEvent' });
  expect(progress.needsSessionRecheck(key)).toBe(true);
  expect(resumed.submitA1SessionRecheck(requireValue(fresh), item.id)).toMatchObject({ correct: true });
  expect(progress.needsSessionRecheck(key)).toBe(false);
  expect(resumed.submitA1SessionRecheck(requireValue(fresh), item.id)).toMatchObject({ type: 'townNoOpEvent' });
  expect(progress.word(key)?.ear).toMatchObject({ n: 2, bien: 1 });
  expect(progress.word(key)?.mouth.n).toBe(0);
});
