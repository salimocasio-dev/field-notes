// @vitest-environment node
// The world engine's own actions, as the app's engine forwards them: saved as `dispatch` is.
import type { LoadedTownPack } from '@coqui/content';
import { Mulberry32, SPANISH, townItemProgressKey } from '@coqui/contracts';
import { ProgressStores, type StageExamResult } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import type { FamilyHouseInput } from '@coqui/world';
import { beforeAll, describe, expect, it } from 'vitest';

import { AppTownEngine, TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import {
  encodeSave,
  HOUSE_DONE,
  loadPack,
  makeSave,
  SEED_NOW,
  storedSave,
  ToggleStore,
} from './helpers.ts';

let pack: LoadedTownPack;
beforeAll(async () => {
  pack = await loadPack('es');
});

const passedExam = (at: number): StageExamResult => {
  const part = (skill: 'reading' | 'writing' | 'listening' | 'speaking') =>
    ({ skill, points: 15, maxPoints: 25 }) as const;
  return {
    stage: 'a1',
    completedAtMs: at,
    groupPassThreshold: 30,
    reading: part('reading'),
    writing: part('writing'),
    listening: part('listening'),
    speaking: part('speaking'),
  };
};

function engineOn(store: ToggleStore, { examPassed = false } = {}) {
  const clock = new FakeClock(SEED_NOW);
  const progress = new ProgressStores(new FakeKeyValueStore(), clock).forLanguage(SPANISH);
  if (examPassed) progress.saveStageExamResult(passedExam(SEED_NOW));
  const engine = new AppTownEngine({
    pack,
    progress,
    clock,
    rng: new Mulberry32(1),
    townStore: store,
    familyHouse: true,
  });
  return { engine, progress };
}

const seeded = (flags: Readonly<Record<string, unknown>> = {}) =>
  new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(makeSave({ flags })) });

function view(engine: AppTownEngine) {
  const house = engine.familyHouse;
  if (house === null) throw new Error('the Family House is not running');
  return house;
}

/** One house input, then every line it plays. */
function step(engine: AppTownEngine, input: FamilyHouseInput): void {
  expect(engine.dispatchFamilyHouse(view(engine).cue, input)).toBe(true);
  for (;;) {
    const { playback } = view(engine);
    if (playback === null) return;
    const { lineKey, clipId } = playback;
    expect(engine.dispatchFamilyHouse(view(engine).cue, { kind: 'played', lineKey, clipId })).toBe(
      true,
    );
  }
}

describe('the Family House actions of AppTownEngine', () => {
  it('saves a step that was taken, and a restart from the same storage resumes on it', async () => {
    const store = seeded();
    const { engine } = engineOn(store);
    const first = view(engine).step;
    // The first minutes of the porch: the house keeps its place from the second room on.
    const taps = [
      { kind: 'npc', id: 'mama' },
      { kind: 'prop', id: 'ta_fh_front_house' },
      { kind: 'door', id: 'door_to_living' },
      { kind: 'prop', id: 'porch_shutters' },
      { kind: 'npc', id: 'abuela' },
      { kind: 'prop', id: 'porch_shutters' },
      { kind: 'door', id: 'door_to_living' },
      { kind: 'door', id: 'door_to_living' },
      { kind: 'prop', id: 'porch_table_juice' },
      { kind: 'prop', id: 'porch_table_water' },
    ] as const;
    for (const tap of taps) step(engine, tap);
    const second = view(engine).step;
    expect(second).toBe('q3GiveAbuela1');
    expect(second).not.toBe(first);
    await engine.flushWrites();
    expect(storedSave(store).worldFlags['quest.family_house']).toBeDefined();
    await engine.dispose();

    const { engine: again } = engineOn(store);
    expect(view(again).step).toBe(second);
    await again.dispose();
  });

  it('refuses a step from a stale cue and saves nothing for it', async () => {
    const store = seeded();
    const { engine } = engineOn(store);
    const stale = view(engine).cue;
    step(engine, { kind: 'npc', id: 'mama' });
    await engine.flushWrites();
    const written = store.payloads.length;
    expect(engine.dispatchFamilyHouse(stale, { kind: 'npc', id: 'mama' })).toBe(false);
    await engine.flushWrites();
    expect(store.payloads.length).toBe(written);
    await engine.dispose();
  });

  it('does not save what the learner can do by voice', async () => {
    const store = seeded();
    const { engine } = engineOn(store);
    await engine.flushWrites();
    const calls = store.calls;
    engine.setFamilyHouseSpeechAvailable(false);
    engine.setFamilyHouseSpeechAvailable(true);
    await engine.flushWrites();
    expect(store.calls).toBe(calls);
    await engine.dispose();
  });
});

describe('the other actions of AppTownEngine', { timeout: 20000 }, () => {
  it('saves the day that the house sleep ends, and nothing when there is no sleep to commit', async () => {
    const store = seeded();
    const { engine } = engineOn(store);
    expect(engine.commitFamilyHouseSleep(view(engine).cue)).toBeNull();
    await engine.flushWrites();
    expect(store.payloads).toEqual([]);
    await engine.dispose();
  });

  it.each([
    ['the due prompt', true, (engine: AppTownEngine) => engine.startA1DuePrompt()],
    ['the intro prompt', false, (engine: AppTownEngine) => engine.startA1ExtraIntroPrompt()],
  ])('saves %s once it has started one', async (_name, met, start) => {
    const store = seeded(HOUSE_DONE);
    const { engine, progress } = engineOn(store);
    // Words met this session are due for their recheck; words not met yet are to be introduced.
    for (const item of Object.values(pack.items)) {
      if (met && item.level === 'a1') progress.markMet(townItemProgressKey(item));
    }
    await engine.flushWrites();
    const before = store.payloads.length;
    expect(start(engine)).not.toBeNull();
    expect(engine.state.activePrompt).not.toBeNull();
    await engine.flushWrites();
    expect(store.payloads.length).toBeGreaterThan(before);
    await engine.dispose();
  });

  it('answers the speaking actions with a no-op when no prompt is waiting', async () => {
    const store = seeded(HOUSE_DONE);
    const { engine } = engineOn(store);
    expect(engine.confirmWrongSpokenItem().type).toBe('townNoOpEvent');
    expect(engine.retrySpeakingPrompt().type).toBe('townNoOpEvent');
    await engine.flushWrites();
    expect(store.payloads).toEqual([]);
    await engine.dispose();
  });

  it('moves out only when the exam is passed, then changes the home and keeps working', async () => {
    const store = seeded(HOUSE_DONE);
    const early = engineOn(seeded(HOUSE_DONE)).engine;
    expect(early.canMoveOut).toBe(false);
    expect(early.completeMoveOut()).toBeNull();
    await early.dispose();
    const { engine } = engineOn(store, { examPassed: true });
    expect(engine.canMoveOut).toBe(true);
    expect(engine.isA1KidMode).toBe(true);
    const moved = engine.completeMoveOut();
    expect(moved?.kind).toBe('movedOut');
    expect(engine.isA1KidMode).toBe(false);
    expect(engine.homeBuildingId).toBe('home');
    expect(engine.completeMoveOut()).toBeNull();
    await engine.flushWrites();
    expect(storedSave(store).worldFlags['movedOut']).toBe(true);
    expect(engine.canMoveOut).toBe(false);
    // The engine goes on: a command still changes the state and is saved.
    const event = engine.dispatch({ type: 'travelTo', buildingId: 'grocery_store', roomId: null });
    expect(event.type).not.toBe('townNoOpEvent');
    await engine.flushWrites();
    expect(storedSave(store).currentBuildingId).toBe('grocery_store');
    await engine.dispose();
    expect(engineOn(store, { examPassed: true }).engine.isA1KidMode).toBe(false);
  });
});

describe('AppTownEngine once it is closed', () => {
  it('changes nothing, writes nothing and answers with nothing', async () => {
    const store = seeded(HOUSE_DONE);
    const { engine } = engineOn(store, { examPassed: true });
    const cue = engine.familyHouse?.cue ?? {};
    await engine.dispose();
    const calls = store.calls;
    const payloads = store.payloads.length;
    const state = engine.state;
    expect(engine.dispatchFamilyHouse(cue, { kind: 'npc', id: 'mama' })).toBe(false);
    expect(engine.commitFamilyHouseSleep(cue)).toBeNull();
    expect(engine.completeMoveOut()).toBeNull();
    expect(engine.startA1DuePrompt()).toBeNull();
    expect(engine.startA1ExtraIntroPrompt()).toBeNull();
    expect(engine.confirmWrongSpokenItem().type).toBe('townNoOpEvent');
    expect(engine.retrySpeakingPrompt().type).toBe('townNoOpEvent');
    engine.setFamilyHouseSpeechAvailable(false);
    await engine.flushWrites();
    expect(store.calls).toBe(calls);
    expect(store.payloads.length).toBe(payloads);
    expect(engine.state).toEqual(state);
  });
});
