import {
  isMet,
  parseTownSave,
  slotForStep,
  townItemProgressKey,
  townSaveToJson,
  type TownSave,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  FamilyHouseQuestRunner,
  type FamilyHouseRunnerDeps,
} from '../src/family-house-runner.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  loadTestFamilyHouseQuests,
  makeKidTownSave,
} from './fixtures.ts';
import { nextHouseInput, seedHouseSave, YES_TO_ALL } from './house-bot.ts';

const FLAG = 'quest.family_house';

function questIds(count: number): string[] {
  return Array.from({ length: count }, (_, index) => `quest_house_${String(index).padStart(2, '0')}`);
}

function v1Save(
  room: string,
  flag: Readonly<Record<string, unknown>>,
  extra: Readonly<Record<string, unknown>> = {},
): TownSave {
  return makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      [FLAG]: flag,
      ...extra,
    },
  });
}

async function rig(
  save: TownSave,
  options: {
    readonly speech?: boolean;
    readonly seedProgress?: Parameters<typeof createTownTestEnv>[0]['seedProgress'];
  } = {},
) {
  const pack = await loadActiveSpanishTownPack();
  const quests = await loadTestFamilyHouseQuests(pack);
  const env = createTownTestEnv({
    pack,
    initialSave: save,
    ...(options.seedProgress === undefined ? {} : { seedProgress: options.seedProgress }),
  });
  const runner = new FamilyHouseQuestRunner();
  const deps: FamilyHouseRunnerDeps = {
    engine: env.townEngine,
    pack,
    progress: env.progressStore,
    store: env.townSpaceStore,
    clock: env.host.clock,
    rng: { next: () => 1 / 2 ** 31 },
    quests,
  };
  runner.setSpeechAvailable(deps, options.speech ?? false);
  const flush = async (): Promise<void> => {
    for (let i = 0; i < 12; i += 1) await Promise.resolve();
  };
  const flag = (): Readonly<Record<string, unknown>> =>
    env.townEngine.exportSave().worldFlags[FLAG] as Readonly<Record<string, unknown>>;
  /** Plays what the learner would do next until `done` holds (or the story has nothing to do). */
  const playUntil = (done: (step: string) => boolean): void => {
    for (let i = 0; i < 1500; i += 1) {
      const view = runner.view(deps);
      if (view === null) throw new Error('the house is not on');
      if (done(view.step) && view.playback === null) return;
      const input = nextHouseInput(runner, deps, view, YES_TO_ALL);
      if (input.kind === 'sleep') runner.sleep(deps, view.cue);
      else if (input.kind === 'wait') runner.apply(deps, view.cue, { kind: 'timeout' });
      else runner.apply(deps, view.cue, input);
    }
    throw new Error('the story never got there');
  };
  return { pack, quests, env, runner, deps, flush, flag, playUntil };
}

describe('A save from before the unified house is carried over', () => {
  it('a learner at Quest 7 keeps Quests 0 to 6 and starts Quest 7 again from its first step', async () => {
    const save = v1Save('family_house_front', {
      questNumber: 7,
      scriptState: {
        scriptVersion: 4,
        step: 'q7PickGlass',
        headlessPhase: 'task',
        headlessBeats: [],
        abuelaAt: 'porch',
        porchDoor: 'closed',
        porchShutters: 'closed',
      },
    });
    const r = await rig(save);
    const view = r.runner.view(r.deps);
    expect(view?.step).toBe('q7PickGlass');
    expect(view?.quest).toBe(7);
    expect([...(view?.completedQuests ?? [])].sort()).toEqual(questIds(7));
    r.runner.reconcile(r.deps);
    await r.flush();
    // The migrated save is written down at once, as the new shape.
    const flag = r.flag();
    expect(flag['v']).toBe(2);
    expect(typeof flag['questFactory']).toBe('string');
    const script = flag['scriptState'] as Record<string, unknown>;
    expect(script['abuelaAt']).toBe('porch');
    expect(script['porchDoor']).toBe('closed');
    expect(script['step']).toBe('q7PickGlass');
  });

  it('a learner partway through a quest restarts that quest at its first step, with 0 to 8 kept', async () => {
    const save = v1Save('family_house_kitchen', {
      questNumber: 9,
      scriptState: { scriptVersion: 4, step: 'q9HungryChoice' },
    });
    const r = await rig(save);
    const view = r.runner.view(r.deps);
    expect(view?.step).toBe('q9EnterKitchen');
    expect([...(view?.completedQuests ?? [])].sort()).toEqual(questIds(9));
    // The quest is still playable to its choice and on.
    r.playUntil((step) => step === 'q9TakeGuineo');
    expect(r.runner.view(r.deps)?.step).toBe('q9TakeGuineo');
  });

  it('a learner at the end of the story is finished: all sixteen quests done, nothing to play', async () => {
    for (const flag of [
      { questNumber: 16, scriptState: { scriptVersion: 4, step: 'q15Done' } },
      { scriptState: { scriptVersion: 4, step: 'q15Done', completedQuests: questIds(16) } },
    ]) {
      const r = await rig(v1Save('family_house_bedroom', flag));
      const view = r.runner.view(r.deps);
      expect(view?.step).toBe('q15Done');
      expect(view?.completedQuests).toHaveLength(16);
      r.runner.reconcile(r.deps);
      await r.flush();
      expect(r.flag()['v']).toBe(2);
      expect(r.flag()['questFactory']).toBeNull();
      // Still on after a second look: nothing starts over.
      expect(r.runner.view(r.deps)?.step).toBe('q15Done');
    }
  });

  it('a new save whose factory state cannot be read is rebuilt from its saved step list', async () => {
    const pack = await loadActiveSpanishTownPack();
    const good = await seedHouseSave({ pack, step: 'q5WaterBig' });
    const flag = good.worldFlags[FLAG] as Record<string, unknown>;
    const script = flag['scriptState'] as Record<string, unknown>;
    expect(script['completedQuests']).toEqual(questIds(5));
    const broken = {
      ...good,
      worldFlags: { ...good.worldFlags, [FLAG]: { ...flag, questFactory: '{not json' } },
    };
    const r = await rig(broken);
    const view = r.runner.view(r.deps);
    expect(view?.step).toBe('q5PickWater1');
    expect([...(view?.completedQuests ?? [])].sort()).toEqual(questIds(5));
    r.runner.reconcile(r.deps);
    await r.flush();
    expect(r.flag()['v']).toBe(2);
  });

  it('a saved quest resumes at the same step after the app is closed and opened again', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q9HungryChoice' });
    const first = await rig(saved);
    expect(first.runner.view(first.deps)?.step).toBe('q9HungryChoice');
    const again = await rig(first.env.townEngine.exportSave());
    expect(again.runner.view(again.deps)?.step).toBe('q9HungryChoice');
  });
});

describe('What the learner did is written to their progress', () => {
  it('a word the story teaches is met', async () => {
    const start = v1Save('family_house_front', { questNumber: 0, scriptState: { scriptVersion: 4, step: 'q0SayMami' } });
    const r = await rig(start);
    const open = r.pack.items['verb_open'];
    if (open === undefined) throw new Error('the pack has no verb_open');
    const key = townItemProgressKey(open);
    expect(isMet(r.env.progressStore, key)).toBe(false);
    r.playUntil((step) => step === 'q2CloseDoor');
    expect(isMet(r.env.progressStore, key)).toBe(true);
  });

  it('a word asked again and missed is checked, and the check is kept', async () => {
    const pack = await loadActiveSpanishTownPack();
    const windowItem = pack.items['item_window'];
    if (windowItem === undefined) throw new Error('the pack has no item_window');
    const windowKey = townItemProgressKey(windowItem);
    const saved = await seedHouseSave({ pack, step: 'q7CheckVentana' });
    const flag = saved.worldFlags[FLAG] as Record<string, unknown>;
    const withLedger = {
      ...saved,
      worldFlags: {
        ...saved.worldFlags,
        [FLAG]: { ...flag, taughtLedger: { [windowKey]: { quest: 1, atMs: 0 } } },
      },
    };
    const r = await rig(withLedger, { seedProgress: (progress) => {
        progress.markMet(windowKey);
      },
    });
    expect(r.runner.view(r.deps)?.step).toBe('q7CheckVentana');
    // The wrong thing is tapped (the door, not the window): the word is missed once.
    const view = r.runner.view(r.deps);
    if (view === null) throw new Error('no house');
    r.runner.apply(r.deps, view.cue, { kind: 'door', id: 'door_to_living' });
    // The right thing is tapped: the story moves on.
    r.runner.apply(r.deps, r.runner.view(r.deps)?.cue ?? view.cue, { kind: 'prop', id: 'porch_shutters' });
    r.playUntil((step) => step === 'q7CloseWindow');
    expect(r.env.progressStore.word(windowKey)?.ear).toMatchObject({ n: 1, bien: 0, fallos: 1 });
    r.runner.reconcile(r.deps);
    await r.flush();
    expect(r.flag()).toMatchObject({ taughtLedger: { [windowKey]: { quest: 7 } } });
  });

  it('a word the learner says is written as spoken, and nothing is written when quiet mode is on', async () => {
    const pack = await loadActiveSpanishTownPack();
    const quests = await loadTestFamilyHouseQuests(pack);
    const slot = slotForStep(quests.houseTurns, 'q1MeetAbuela');
    if (slot === null) throw new Error('q1MeetAbuela has no speaking turn');
    const option = slot.options[0];
    const item = pack.items[option?.coreItemId ?? ''];
    if (option === undefined || item === undefined) throw new Error('the turn has no word');
    const key = townItemProgressKey(item);
    const open = (progress: {
      markMet(key: string): void;
      answer(key: string, skill: 'ear' | 'mouth', result: { readonly ok: boolean }): void;
    }): void => {
      progress.markMet(key);
      progress.answer(key, 'ear', { ok: true });
      progress.answer(key, 'ear', { ok: true });
      progress.answer(key, 'mouth', { ok: true });
    };
    const spoken = async (quiet: boolean) => {
      // A later visit (the first is done): the story offers its speaking turns again.
      const base = await seedHouseSave({
        pack,
        step: 'q1TapWindow',
        speech: true,
        fields: { firstHouseVisitDone: true },
      });
      const r = await rig(base, { speech: true, seedProgress: open });
      if (quiet) r.env.townEngine.dispatch({ type: 'setQuietMode', enabled: true });
      const window = r.runner.view(r.deps);
      if (window === null) throw new Error('no house');
      const windowInput = nextHouseInput(r.runner, r.deps, window, YES_TO_ALL);
      if (windowInput.kind === 'sleep' || windowInput.kind === 'wait') throw new Error('no window input');
      r.runner.apply(r.deps, window.cue, windowInput);
      const view = r.runner.view(r.deps);
      if (view === null) throw new Error('no house');
      expect(view.step).toBe('q1MeetAbuela');
      // Abuela is tapped, her lines play, and the turn is open for the learner.
      r.runner.apply(r.deps, view.cue, { kind: 'npc', id: 'abuela' });
      for (let i = 0; i < 6; i += 1) {
        const now = r.runner.view(r.deps);
        if (now?.playback == null) break;
        r.runner.apply(r.deps, now.cue, { kind: 'played', lineKey: now.playback.lineKey, clipId: now.playback.clipId });
      }
      const turn = r.runner.view(r.deps);
      if (turn === null) throw new Error('no house');
      // Days later, when the word is due again: an answer before then is not counted.
      r.env.host.clock.set(r.env.host.clock.nowMs() + 10 * 24 * 60 * 60 * 1000);
      const before = r.env.progressStore.word(key)?.mouth.n ?? 0;
      r.runner.apply(r.deps, turn.cue, {
        kind: 'speech',
        result: { alternatives: [item.lemma], error: null, msToSound: 100, confidence: 0.98 },
      });
      return { r, delta: (r.env.progressStore.word(key)?.mouth.n ?? 0) - before };
    };
    const loud = await spoken(false);
    expect(loud.delta).toBe(1);
    const quiet = await spoken(true);
    expect(quiet.delta).toBe(0);
  });
});

describe('Going to bed', () => {
  it('moves the town on one day, once', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q15SleepBed' });
    const r = await rig(saved);
    const view = r.runner.view(r.deps);
    expect(view?.step).toBe('q15SleepBed');
    r.playUntil((step) => step === 'q15SleepBed');
    const day = r.env.townEngine.state.townDay;
    let asleep = r.runner.view(r.deps);
    for (let i = 0; i < 40 && asleep !== null && !asleep.needsSleep; i += 1) {
      const input = nextHouseInput(r.runner, r.deps, asleep, YES_TO_ALL);
      if (input.kind === 'wait') r.runner.apply(r.deps, asleep.cue, { kind: 'timeout' });
      else if (input.kind !== 'sleep') r.runner.apply(r.deps, asleep.cue, input);
      asleep = r.runner.view(r.deps);
    }
    if (asleep === null || !asleep.needsSleep) throw new Error('the learner never got to bed');
    const event = r.runner.sleep(r.deps, asleep.cue);
    expect(event?.type).toBe('townDayAdvancedEvent');
    expect(r.env.townEngine.state.townDay).toBe(day + 1);
    // Asking again does not sleep a second night.
    const again = r.runner.view(r.deps);
    if (again !== null) r.runner.sleep(r.deps, again.cue);
    expect(r.env.townEngine.state.townDay).toBe(day + 1);
    expect(r.runner.view(r.deps)?.step).toBe('q15Done');
  });
});

describe('A learner who finished Quest 15', () => {
  it('sees the same done house after a reload, in the same session and from the saved JSON', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q15SleepBed' });
    const r = await rig(saved);
    let view = r.runner.view(r.deps);
    for (let i = 0; i < 60 && view !== null && view.step !== 'q15Done'; i += 1) {
      const input = nextHouseInput(r.runner, r.deps, view, YES_TO_ALL);
      if (input.kind === 'sleep') r.runner.sleep(r.deps, view.cue);
      else if (input.kind === 'wait') r.runner.apply(r.deps, view.cue, { kind: 'timeout' });
      else r.runner.apply(r.deps, view.cue, input);
      view = r.runner.view(r.deps);
    }
    expect(view?.step).toBe('q15Done');
    expect(view?.completedQuests).toHaveLength(16);
    await r.flush();
    const shape = (v: ReturnType<typeof r.runner.view>) => ({
      step: v?.step,
      room: v?.room,
      done: [...(v?.completedQuests ?? [])].sort(),
      playback: v?.playback,
      choices: v?.choices,
      canSpeak: v?.canSpeak,
      needsSleep: v?.needsSleep,
    });
    const done = shape(view);

    // Same session: a new runner over the same engine reads the same saved house.
    const again = new FamilyHouseQuestRunner();
    const sameView = again.view(r.deps);
    expect(shape(sameView)).toEqual(done);

    // A fresh engine built from the saved JSON.
    const json = townSaveToJson(r.env.townEngine.exportSave());
    const reloaded = await rig(parseTownSave(json));
    expect(shape(reloaded.runner.view(reloaded.deps))).toEqual(done);
  });
});

describe('The fields the rest of the room reads', () => {
  it('are written under the keys the stage, the actions and the targets expect', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q6DrinkWater' });
    const flag = saved.worldFlags[FLAG] as Record<string, unknown>;
    expect(flag['v']).toBe(2);
    const script = flag['scriptState'] as Record<string, unknown>;
    expect(script['scriptVersion']).toBe(5);
    expect(script['step']).toBe('q6DrinkWater');
    expect(script['quest']).toBe(6);
    expect(script['headlessPhase']).toBe('task');
    expect(script['headlessBeats']).toEqual([]);
    expect(script['turnActive']).toBe(false);
    expect(script['turnModelPlaying']).toBe(false);
    expect(script['lastEnteredRoomId']).toBe('family_house_front');
    expect(script['heldItemId']).toBe('item_water');
    expect(script['heldPropId']).toBe('porch_water_glass_full');
    expect(script['completedQuests']).toEqual(questIds(6));
    for (const key of ['abuelaAt', 'porchDoor', 'porchShutters']) {
      expect(script, key).toHaveProperty(key);
    }
  });
});
