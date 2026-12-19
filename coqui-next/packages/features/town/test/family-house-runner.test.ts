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
import type { FamilyHouseInput } from '@coqui/world';
import { shortestFamilyHouseDoorPath } from '../src/family-house-targets.ts';
import { buildTownStageSnapshot } from '../src/stage-snapshot.ts';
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
  }, 60_000);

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
  }, 60_000);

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
  }, 60_000);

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
  }, 60_000);

  it('a saved quest resumes at the same step after the app is closed and opened again', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q9HungryChoice' });
    const first = await rig(saved);
    expect(first.runner.view(first.deps)?.step).toBe('q9HungryChoice');
    const again = await rig(first.env.townEngine.exportSave());
    expect(again.runner.view(again.deps)?.step).toBe('q9HungryChoice');
  }, 60_000);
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
  }, 60_000);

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
  }, 60_000);

  /** Every mouth answer across the learner's words. */
  const mouthAnswers = (progress: { readonly words: Iterable<{ readonly mouth: { readonly n: number } }> }): number =>
    [...progress.words].reduce((sum, word) => sum + word.mouth.n, 0);

  it('a word the learner says is not written as spoken: the house credits no speech, loud or quiet', async () => {
    const pack = await loadActiveSpanishTownPack();
    const quests = await loadTestFamilyHouseQuests(pack);
    const slot = slotForStep(quests.houseTurns, 'q1MeetAbuela');
    if (slot === null) throw new Error('q1MeetAbuela has no speaking turn');
    const item = pack.items[slot.options[0]?.coreItemId ?? ''];
    if (item === undefined) throw new Error('the turn has no word');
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
      r.runner.apply(r.deps, view.cue, { kind: 'npc', id: 'abuela' });
      for (let i = 0; i < 6; i += 1) {
        const now = r.runner.view(r.deps);
        if (now?.playback == null) break;
        r.runner.apply(r.deps, now.cue, { kind: 'played', lineKey: now.playback.lineKey, clipId: now.playback.clipId });
      }
      const turn = r.runner.view(r.deps);
      if (turn === null) throw new Error('no house');
      // Days later, when the word is due again.
      r.env.host.clock.set(r.env.host.clock.nowMs() + 10 * 24 * 60 * 60 * 1000);
      const before = mouthAnswers(r.env.progressStore);
      r.runner.apply(r.deps, turn.cue, {
        kind: 'speech',
        result: { alternatives: [item.lemma], error: null, msToSound: 100, confidence: 0.98 },
      });
      return mouthAnswers(r.env.progressStore) - before;
    };
    expect(await spoken(false)).toBe(0);
    expect(await spoken(true)).toBe(0);
  }, 60_000);

  it('saying "quiero jugo" at q6JuiceOffer gives no mouth credit', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({
      pack,
      step: 'q6JuiceOffer',
      speech: true,
      fields: { firstHouseVisitDone: true },
    });
    const r = await rig(saved, {
      speech: true,
      seedProgress: (progress) => {
        for (const item of Object.values(pack.items)) {
          const key = townItemProgressKey(item);
          progress.markMet(key);
          progress.answer(key, 'ear', { ok: true });
          progress.answer(key, 'ear', { ok: true });
          progress.answer(key, 'mouth', { ok: true });
        }
      },
    });
    const view = r.runner.view(r.deps);
    expect(view?.step).toBe('q6JuiceOffer');
    if (view === null) throw new Error('no house');
    expect(view.canSpeak).toBe(true);
    r.env.host.clock.set(r.env.host.clock.nowMs() + 10 * 24 * 60 * 60 * 1000);
    const before = mouthAnswers(r.env.progressStore);
    r.runner.apply(r.deps, view.cue, {
      kind: 'speech',
      result: { alternatives: ['quiero jugo'], error: null, msToSound: 100, confidence: 0.98 },
    });
    r.runner.reconcile(r.deps);
    expect(mouthAnswers(r.env.progressStore)).toBe(before);
  }, 30_000);
});

describe('A save that is not what this runner wrote', () => {
  const flagOf = (save: TownSave): Record<string, unknown> => save.worldFlags[FLAG] as Record<string, unknown>;

  it('a newer save loaded over a running house is the learner\'s: it resumes at Q9 and never writes Q0', async () => {
    const pack = await loadActiveSpanishTownPack();
    const fresh = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: { characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1' },
    });
    const r = await rig(fresh);
    expect(r.runner.view(r.deps)?.step).toBe('q0SayMami');
    const q9 = await seedHouseSave({ pack, step: 'q9HungryChoice' });
    r.env.townEngine.loadSave(q9);
    r.runner.reconcile(r.deps);
    await r.flush();
    expect(r.runner.view(r.deps)?.step).toBe('q9HungryChoice');
    expect(r.env.townEngine.state.currentRoomId).toBe(q9.currentRoomId);
    expect(flagOf(r.env.townEngine.exportSave())['questNumber']).toBe(9);
    expect(JSON.stringify(flagOf(r.env.townEngine.exportSave()))).toBe(JSON.stringify(flagOf(q9)));
  }, 60_000);

  for (const pending of [true, false]) {
  it(`a save loaded while the runner's own write is in flight (${pending ? 'still pending' : 'about to settle'}) is the learner's: Q9 stays, in the kitchen`, async () => {
    const pack = await loadActiveSpanishTownPack();
    const fresh = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: { characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1' },
    });
    const r = await rig(fresh);
    // A store whose writes stay pending until released.
    let release: () => void = () => undefined;
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    if (!pending) release();
    const writes: string[] = [];
    const store = {
      read: (key: string) => r.env.townSpaceStore.read(key),
      write: async (key: string, value: string) => {
        writes.push(value);
        await gate;
        await r.env.townSpaceStore.write(key, value);
      },
    };
    const deps: FamilyHouseRunnerDeps = { ...r.deps, store };
    const first = r.runner.view(deps);
    if (first === null) throw new Error('no house');
    const input = nextHouseInput(r.runner, deps, first, YES_TO_ALL);
    if (input.kind === 'sleep' || input.kind === 'wait') throw new Error('no first input');
    r.runner.apply(deps, first.cue, input);
    expect(writes).toHaveLength(1);
    // The write is pending; a newer save is loaded over the engine's.
    const q9 = await seedHouseSave({ pack, step: 'q9HungryChoice' });
    r.env.townEngine.loadSave(q9);
    await r.flush();
    r.runner.reconcile(deps);
    release();
    await r.flush();
    r.runner.reconcile(deps);
    expect(r.runner.view(deps)?.step).toBe('q9HungryChoice');
    expect(r.env.townEngine.state.currentRoomId).toBe(q9.currentRoomId);
    expect(r.env.townEngine.state.currentRoomId).toBe('family_house_kitchen');
    expect(flagOf(r.env.townEngine.exportSave())['questNumber']).toBe(9);
    // Nothing written after the newer save carries Quest 0.
    expect(writes.slice(1).filter((text) => text.includes('"questNumber":0'))).toEqual([]);
  }, 60_000);
  }

  it('the runner\'s own writes never make it rebuild: the same adapter keeps playing', async () => {
    const fresh = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: { characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1' },
    });
    const r = await rig(fresh);
    const adapter = r.runner.playingAdapter(r.deps);
    const adapters = new Set<object | null>();
    for (let i = 0; i < 14; i += 1) {
      const view = r.runner.view(r.deps);
      if (view === null) throw new Error('no house');
      adapters.add(r.runner.playingAdapter(r.deps));
      const input = nextHouseInput(r.runner, r.deps, view, YES_TO_ALL);
      if (input.kind === 'sleep') break;
      r.runner.apply(r.deps, view.cue, input.kind === 'wait' ? { kind: 'timeout' } : input);
      await r.flush();
      r.runner.reconcile(r.deps);
    }
    // The one adapter played throughout (a rebuild would make a new one), and the story moved on.
    expect(adapters.size).toBe(1);
    expect(adapters.has(adapter)).toBe(true);
    expect(r.runner.view(r.deps)?.step).not.toBe('q0SayMami');
    expect(r.runner.view(r.deps)?.completedQuests.length).toBeGreaterThan(0);
  }, 60_000);

  it('a questFactoryFrom that does not match the saved quests is read from what the save says', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q1TapWindow' });
    for (const from of [7, 15, -1, 1.5, 16]) {
      const bad: TownSave = {
        ...saved,
        worldFlags: { ...saved.worldFlags, [FLAG]: { ...flagOf(saved), questFactoryFrom: from } },
      };
      const r = await rig(bad);
      const view = r.runner.view(r.deps);
      // The quest in progress starts again at its first step; the one done stays done.
      expect(view?.step, `from ${String(from)}`).toBe('q1TapDoor');
      expect(view?.completedQuests, `from ${String(from)}`).toEqual(['quest_house_00']);
      r.runner.reconcile(r.deps);
      await r.flush();
      expect(r.flag()['questFactoryFrom'], `from ${String(from)}`).toBe(1);
    }
  }, 60_000);

  /** A Q15 save waiting for bed, with the wrapper's night set by `night`. */
  async function bedSave(night: (townDay: number) => number | null) {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q15SleepBed' });
    const first = await rig(saved);
    let view = first.runner.view(first.deps);
    for (let i = 0; i < 40 && view !== null && !view.needsSleep; i += 1) {
      const input = nextHouseInput(first.runner, first.deps, view, YES_TO_ALL);
      if (input.kind === 'wait') first.runner.apply(first.deps, view.cue, { kind: 'timeout' });
      else if (input.kind !== 'sleep') first.runner.apply(first.deps, view.cue, input);
      view = first.runner.view(first.deps);
    }
    if (view === null || !view.needsSleep) throw new Error('the learner never got to bed');
    await first.flush();
    const flag = first.flag();
    const wrapper = JSON.parse(String(flag['questFactory'])) as Record<string, unknown>;
    const day = first.env.townEngine.state.townDay;
    const exported = first.env.townEngine.exportSave();
    const broken: TownSave = {
      ...exported,
      worldFlags: {
        ...exported.worldFlags,
        [FLAG]: { ...flag, questFactory: JSON.stringify({ ...wrapper, sleepFromTownDay: night(day) }) },
      },
    };
    return { broken, day };
  }

  const nights: readonly (readonly [string, (day: number) => number | null, number])[] = [
    ['no night written down', () => null, 1],
    ['a night far in the future (100)', () => 100, 1],
    ['a negative night (-1)', () => -1, 1],
    ['a night that is not a whole day', (day) => day + 0.5, 1],
    ['tonight (the town day)', (day) => day, 1],
    ['the host already slept (the town day before)', (day) => day - 1, 0],
  ];
  for (const [name, night, advance] of nights) {
    it(`a pending Q15 sleep with ${name}: ${advance === 1 ? 'one night is taken' : 'it completes without a night'}`, async () => {
      const { broken, day } = await bedSave(night);
      const r = await rig(broken);
      const asleep = r.runner.view(r.deps);
      expect(asleep?.needsSleep).toBe(true);
      r.runner.reconcile(r.deps);
      await r.flush();
      r.runner.sleep(r.deps, r.runner.view(r.deps)?.cue ?? {});
      // More presses do nothing more.
      for (let i = 0; i < 3; i += 1) r.runner.sleep(r.deps, r.runner.view(r.deps)?.cue ?? {});
      expect(r.env.townEngine.state.townDay).toBe(day + advance);
      expect(r.runner.view(r.deps)?.step).toBe('q15Done');
    }, 60_000);
  }

  for (const pending of [true, false]) {
    it(`the same checkpoint loaded again after the learner moved on is shown as loaded (${pending ? 'write pending' : 'write settled'})`, async () => {
      const pack = await loadActiveSpanishTownPack();
      const checkpoint = await seedHouseSave({ pack, step: 'q9EnterKitchen' });
      const r = await rig(checkpoint);
      let release: () => void = () => undefined;
      const gate = new Promise<void>((resolve) => {
        release = resolve;
      });
      if (!pending) release();
      const writes: string[] = [];
      const deps: FamilyHouseRunnerDeps = {
        ...r.deps,
        store: {
          read: (key: string) => r.env.townSpaceStore.read(key),
          write: async (key: string, value: string) => {
            writes.push(value);
            await gate;
            await r.env.townSpaceStore.write(key, value);
          },
        },
      };
      r.runner.reconcile(deps);
      const living = r.env.townEngine.state.currentRoomId;
      const view = r.runner.view(deps);
      expect(view?.step).toBe('q9EnterKitchen');
      if (view === null) throw new Error('no house');
      // The learner takes the kitchen door and the story moves on.
      const door = nextHouseInput(r.runner, deps, view, YES_TO_ALL);
      expect(door.kind).toBe('door');
      if (door.kind !== 'door') throw new Error('no door');
      r.runner.apply(deps, view.cue, door);
      expect(r.runner.view(deps)?.step).not.toBe('q9EnterKitchen');
      expect(r.env.townEngine.state.currentRoomId).toBe('family_house_kitchen');
      await r.flush();
      const written = writes.length;
      // The very same checkpoint is loaded again.
      r.env.townEngine.loadSave(checkpoint);
      await r.flush();
      r.runner.reconcile(deps);
      release();
      await r.flush();
      r.runner.reconcile(deps);
      expect(r.runner.view(deps)?.step).toBe('q9EnterKitchen');
      expect(r.env.townEngine.state.currentRoomId).toBe(living);
      expect(r.env.townEngine.state.currentRoomId).toBe('family_house_living');
      expect(writes.slice(written).filter((text) => text.includes('q9CheckAbuela'))).toEqual([]);
    }, 60_000);
  }

  it('a pending sleep loaded on another town day is repaired to that day: one night is taken, once', async () => {
    const { broken, day } = await bedSave(() => 1);
    expect(day).toBe(1);
    const r = await rig(broken);
    expect(r.runner.view(r.deps)?.needsSleep).toBe(true);
    // The same save, differing only in the town day (8), is loaded and reconciled.
    r.env.townEngine.loadSave({ ...broken, townDay: 8 });
    r.runner.reconcile(r.deps);
    await r.flush();
    expect((JSON.parse(String(r.flag()['questFactory'])) as Record<string, unknown>)['sleepFromTownDay']).toBe(8);
    const asleep = r.runner.view(r.deps);
    expect(asleep?.needsSleep).toBe(true);
    r.runner.sleep(r.deps, asleep?.cue ?? {});
    for (let i = 0; i < 3; i += 1) r.runner.sleep(r.deps, r.runner.view(r.deps)?.cue ?? {});
    expect(r.env.townEngine.state.townDay).toBe(9);
    expect(r.runner.view(r.deps)?.step).toBe('q15Done');
    // The original day-1 save loaded again is read against day 1 once more.
    r.env.townEngine.loadSave(broken);
    r.runner.reconcile(r.deps);
    await r.flush();
    expect(r.env.townEngine.state.townDay).toBe(1);
    expect(r.runner.view(r.deps)?.needsSleep).toBe(true);
    r.runner.sleep(r.deps, r.runner.view(r.deps)?.cue ?? {});
    expect(r.env.townEngine.state.townDay).toBe(2);
    expect(r.runner.view(r.deps)?.step).toBe('q15Done');
  }, 60_000);

  it('a replacement, then the first save again, then the replacement again: each time exactly what was loaded', async () => {
    const pack = await loadActiveSpanishTownPack();
    const first = await seedHouseSave({ pack, step: 'q3PickWater1' });
    const second = await seedHouseSave({ pack, step: 'q9HungryChoice' });
    const r = await rig(first);
    for (const [save, step] of [
      [first, 'q3PickWater1'],
      [second, 'q9HungryChoice'],
      [first, 'q3PickWater1'],
      [second, 'q9HungryChoice'],
      [first, 'q3PickWater1'],
    ] as const) {
      r.env.townEngine.loadSave(save);
      r.runner.reconcile(r.deps);
      await r.flush();
      expect(r.runner.view(r.deps)?.step).toBe(step);
      expect(r.env.townEngine.state.currentRoomId).toBe(save.currentRoomId);
      expect(r.flag()['questNumber']).toBe((save.worldFlags[FLAG] as Record<string, unknown>)['questNumber']);
    }
  }, 60_000);
});

describe('A finished house from an older save', () => {
  it('keeps the porch door, papa and abuela as the save had them, after reconcile and after a reload', async () => {
    const pack = await loadActiveSpanishTownPack();
    const old = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        a1Stage: 'a1_1',
        [FLAG]: {
          questNumber: 16,
          scriptState: {
            scriptVersion: 4,
            step: 'q15Done',
            porchDoor: 'open',
            papaAt: 'inside',
            abuelaAt: 'kitchen',
          },
        },
      },
    });
    const kept = (r: Awaited<ReturnType<typeof rig>>): void => {
      const script = r.flag()['scriptState'] as Record<string, unknown>;
      expect(script).toMatchObject({ step: 'q15Done', porchDoor: 'open', papaAt: 'inside', abuelaAt: 'kitchen' });
      const stage = buildTownStageSnapshot({
        pack,
        state: r.env.townEngine.state,
        worldFlags: r.env.townEngine.exportSave().worldFlags,
        playerAt: null,
        reducedMotion: true,
        familyHouse: r.runner.view(r.deps),
        houseTargets: null,
      });
      expect(stage.doorways.find((door) => door.id === 'door_to_living')?.open).toBe(true);
    };
    const r = await rig(old);
    expect(r.runner.view(r.deps)?.step).toBe('q15Done');
    r.runner.reconcile(r.deps);
    await r.flush();
    kept(r);
    const again = await rig(parseTownSave(townSaveToJson(r.env.townEngine.exportSave())));
    again.runner.reconcile(again.deps);
    await again.flush();
    kept(again);
  }, 60_000);
});

describe('A door the story does not ask for', () => {
  it('is walked through, and the story waits where it is', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q3PickWater1' });
    const r = await rig(saved);
    const view = r.runner.view(r.deps);
    if (view === null) throw new Error('no house');
    const porch = r.env.townEngine.state.currentRoomId;
    const before = JSON.stringify(r.flag());
    expect(r.runner.isAway(r.deps)).toBe(false);
    expect(r.runner.apply(r.deps, view.cue, { kind: 'door', id: 'door_to_living' })).toBe(true);
    expect(r.runner.doorHeldByStory).toBe(false);
    r.runner.reconcile(r.deps);
    await r.flush();
    // The learner is in the living room and is not pulled back to the story's room.
    expect(r.env.townEngine.state.currentRoomId).toBe('family_house_living');
    expect(r.runner.isAway(r.deps)).toBe(true);
    // The story is kept as it was: the same step, nothing said, nothing asked, and the door back
    // toward its room is the one to take.
    const away = r.runner.view(r.deps);
    expect(away).toMatchObject({
      step: 'q3PickWater1',
      quest: view.quest,
      room: porch,
      playback: null,
      choices: [],
      canSpeak: false,
      doorTarget: 'door_to_front',
    });
    expect(JSON.stringify(r.flag())).toBe(before);
    expect(r.runner.playingLine(r.deps)).toBeNull();
    // Nothing of the story is answered from another room.
    expect(r.runner.apply(r.deps, away?.cue ?? {}, { kind: 'prop', id: 'porch_table_water' })).toBe(false);
    expect(JSON.stringify(r.flag())).toBe(before);

    // Back through the door: the story goes on from where it was.
    expect(r.runner.apply(r.deps, away?.cue ?? {}, { kind: 'door', id: 'door_to_front' })).toBe(true);
    await r.flush();
    expect(r.env.townEngine.state.currentRoomId).toBe(porch);
    expect(r.runner.isAway(r.deps)).toBe(false);
    expect(r.runner.view(r.deps)).toMatchObject({ step: 'q3PickWater1', doorTarget: view.doorTarget });
    expect(JSON.stringify(r.flag())).toBe(before);
  }, 60_000);

  it('is still answered when the step has an authored wrong-door hint for it', async () => {
    const pack = await loadActiveSpanishTownPack();
    const saved = await seedHouseSave({ pack, step: 'q7CheckVentana' });
    const r = await rig(saved);
    const view = r.runner.view(r.deps);
    if (view === null) throw new Error('no house');
    expect(r.runner.apply(r.deps, view.cue, { kind: 'door', id: 'door_to_living' })).toBe(true);
    expect(r.runner.view(r.deps)?.playback?.clipId).toBe('a1_house_v3_q07_no_puerta_mira_ventana');
  }, 60_000);
});

describe('Words taught by the house count in the day, as when the engine plays the house', () => {
  it('Quest 1 to q2CloseDoor leaves the same progress and streak on an engine with no house of its own', async () => {
    const pack = await loadActiveSpanishTownPack();
    const start = makeKidTownSave({
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_front',
      worldFlags: { characterCreated: true, lifeStage: 'a1_kid', movedOut: false, a1Stage: 'a1_1' },
    });
    // The runner, on an engine with no house: the learner's inputs are recorded as they go in.
    const quests = await loadTestFamilyHouseQuests(pack);
    const env = createTownTestEnv({ pack, initialSave: start, withFamilyHouse: false });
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
    const recorded: FamilyHouseInput[] = [];
    for (let i = 0; i < 400; i += 1) {
      const view = runner.view(deps);
      if (view === null) throw new Error('the house is not on');
      if (view.step === 'q3PickWater1' && view.playback === null) break;
      const input = nextHouseInput(runner, deps, view, YES_TO_ALL);
      if (input.kind === 'sleep') throw new Error('no sleep before Quest 3');
      const sent: FamilyHouseInput = input.kind === 'wait' ? { kind: 'timeout' } : input;
      if (sent.kind !== 'played') recorded.push(sent);
      runner.apply(deps, view.cue, sent);
    }
    const metWords = (progress: typeof env.progressStore): string[] =>
      Object.values(pack.items)
        .map((item) => townItemProgressKey(item))
        .filter((key) => isMet(progress, key))
        .sort();
    const runnerMet = metWords(env.progressStore);
    expect(runnerMet.length).toBeGreaterThanOrEqual(5);

    // The engine's own house, given the same inputs.
    const native = createTownTestEnv({ pack, initialSave: start, withFamilyHouse: true });
    let next = 0;
    for (let i = 0; i < 800; i += 1) {
      const view = native.townEngine.familyHouse;
      if (view === null) throw new Error('the engine has no house');
      if (view.playback !== null) {
        native.townEngine.dispatchFamilyHouse(view.cue, {
          kind: 'played',
          lineKey: view.playback.lineKey,
          clipId: view.playback.clipId,
        });
        continue;
      }
      const input = recorded[next];
      if (input === undefined) break;
      next += 1;
      native.townEngine.dispatchFamilyHouse(view.cue, input);
    }
    expect(metWords(native.progressStore)).toEqual(runnerMet);
    expect(env.progressStore.streak).toBe(native.progressStore.streak);
    expect(env.townEngine.state.areaNeeds).toEqual(native.townEngine.state.areaNeeds);
  }, 60_000);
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
  }, 60_000);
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
  }, 60_000);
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
  }, 60_000);
});

// Issue #1890: the learner goes into the house and between its six rooms while a quest is on.
describe('The whole house is open while a quest is on', () => {
  const ROOMS = {
    front: 'family_house_front',
    living: 'family_house_living',
    kitchen: 'family_house_kitchen',
    patio: 'family_house_patio',
    bathroom: 'family_house_bathroom',
    bedroom: 'family_house_bedroom',
  } as const;

  /** One step of each of the first quests on the porch that does not ask anything of the door. */
  const PORCH_STEPS = [
    ['Quest 0', 'q0SayMami'],
    ['Quest 1', 'q1TapWindow'],
    ['Quest 1', 'q1MeetAbuela'],
    ['Quest 3', 'q3PickWater1'],
    ['Quest 4', 'q4PickJuice'],
  ] as const;

  for (const [quest, step] of PORCH_STEPS) {
    it(`${quest} (${step}): into the living room, on to the kitchen and the patio, and back to go on`, async () => {
      const pack = await loadActiveSpanishTownPack();
      const r = await rig(await seedHouseSave({ pack, step }));
      const first = r.runner.view(r.deps);
      if (first === null) throw new Error('no house');
      expect(first.step).toBe(step);
      expect(r.env.townEngine.state.currentRoomId).toBe(ROOMS.front);
      const quests = JSON.stringify(r.flag());
      const room = (): string | null => r.env.townEngine.state.currentRoomId;
      /** The first door of the shortest way from where the learner is to `to`. */
      const doorToward = (to: string): string | undefined =>
        shortestFamilyHouseDoorPath(pack, room() ?? '', to)[0]?.doorId;

      // In through the front door, by the door itself.
      expect(r.runner.apply(r.deps, first.cue, { kind: 'door', id: 'door_to_living' })).toBe(true);
      expect(room()).toBe(ROOMS.living);
      // On through the house, door by door and by the house map.
      const toKitchen = doorToward(ROOMS.kitchen);
      if (toKitchen === undefined) throw new Error('no door toward the kitchen');
      expect(r.runner.apply(r.deps, {}, { kind: 'door', id: toKitchen })).toBe(true);
      expect(room()).toBe(ROOMS.kitchen);
      expect(r.runner.walkTo(r.deps, ROOMS.patio)).toBe(true);
      expect(room()).toBe(ROOMS.patio);
      for (const other of [ROOMS.bathroom, ROOMS.bedroom]) {
        expect(r.runner.walkTo(r.deps, other)).toBe(true);
        expect(room()).toBe(other);
      }
      expect(r.runner.walkTo(r.deps, ROOMS.patio)).toBe(true);

      // The quest is alive and waits on the porch: the same step, nothing played or asked here,
      // and the door that leads back toward it is the one shown.
      r.runner.reconcile(r.deps);
      await r.flush();
      expect(room()).toBe(ROOMS.patio);
      expect(r.runner.isAway(r.deps)).toBe(true);
      expect(r.runner.view(r.deps)).toMatchObject({
        step,
        quest: first.quest,
        room: ROOMS.front,
        playback: null,
        canSpeak: false,
        needsSleep: false,
        doorTarget: doorToward(ROOMS.front),
      });
      const asked = r.runner.targets(r.deps);
      expect([asked.propIds.size, asked.npcIds.size, asked.doorIds.size]).toEqual([0, 0, 0]);
      expect(JSON.stringify(r.flag())).toBe(quests);

      // Back on the porch the quest goes on from where it was, to its end.
      expect(r.runner.walkTo(r.deps, ROOMS.front)).toBe(true);
      expect(room()).toBe(ROOMS.front);
      expect(r.runner.isAway(r.deps)).toBe(false);
      expect(r.runner.view(r.deps)).toMatchObject({ step, quest: first.quest });
      expect(JSON.stringify(r.flag())).toBe(quests);
      r.playUntil(() => (r.runner.view(r.deps)?.quest ?? first.quest) !== first.quest);
      expect(r.runner.view(r.deps)?.quest).toBe(first.quest + 1);
    }, 60_000);
  }

  for (const step of ['q1TapDoor', 'q2OpenDoor', 'q2CloseDoor'] as const) {
    it(`${step}: a tap on the door is still the step, and a room picked on the map is not`, async () => {
      const pack = await loadActiveSpanishTownPack();
      const r = await rig(await seedHouseSave({ pack, step }));
      const view = r.runner.view(r.deps);
      if (view === null) throw new Error('no house');
      // The door is the story's: it takes the tap, and the learner stays on the porch.
      expect(r.runner.apply(r.deps, view.cue, { kind: 'door', id: 'door_to_living' })).toBe(true);
      expect(r.env.townEngine.state.currentRoomId).toBe(ROOMS.front);
      r.playUntil((now) => now !== step);
      expect(r.runner.view(r.deps)?.step).not.toBe(step);
      expect(r.env.townEngine.state.currentRoomId).toBe(ROOMS.front);

      // A room picked on the house map walks there, and never stands in for the knock.
      const again = await rig(await seedHouseSave({ pack, step }));
      const before = JSON.stringify(again.flag());
      expect(again.runner.walkTo(again.deps, ROOMS.kitchen)).toBe(true);
      expect(again.env.townEngine.state.currentRoomId).toBe(ROOMS.kitchen);
      expect(again.runner.view(again.deps)?.step).toBe(step);
      expect(JSON.stringify(again.flag())).toBe(before);
      expect(again.runner.walkTo(again.deps, ROOMS.front)).toBe(true);
      expect(again.runner.view(again.deps)?.step).toBe(step);
      const back = again.runner.view(again.deps);
      expect(again.runner.apply(again.deps, back?.cue ?? {}, { kind: 'door', id: 'door_to_living' })).toBe(true);
      again.playUntil((now) => now !== step);
      expect(again.env.townEngine.state.currentRoomId).toBe(ROOMS.front);
    }, 60_000);
  }

  it('a door the story holds while a line is said is not walked through behind its back', async () => {
    const pack = await loadActiveSpanishTownPack();
    // Quest 7, "look at the window": the door has a line of its own here ("not the door").
    const r = await rig(await seedHouseSave({ pack, step: 'q7CheckVentana' }));
    const view = r.runner.view(r.deps);
    if (view === null) throw new Error('no house');
    expect(r.runner.apply(r.deps, view.cue, { kind: 'door', id: 'door_to_living' })).toBe(true);
    expect(r.runner.doorHeldByStory).toBe(false);
    const saying = r.runner.view(r.deps);
    if (saying === null || saying.playback === null) throw new Error('nothing is being said');
    // While that line is said the story takes nothing: the door is its own, and stays shut.
    const before = JSON.stringify(r.flag());
    expect(r.runner.apply(r.deps, saying.cue, { kind: 'door', id: 'door_to_living' })).toBe(false);
    expect(r.runner.doorHeldByStory).toBe(true);
    expect(r.env.townEngine.state.currentRoomId).toBe(ROOMS.front);
    expect(JSON.stringify(r.flag())).toBe(before);
    // A room picked on the map is another matter, and so is a door that is only a way through.
    expect(r.runner.walkTo(r.deps, ROOMS.living)).toBe(true);
    expect(r.runner.doorHeldByStory).toBe(false);
    expect(r.env.townEngine.state.currentRoomId).toBe(ROOMS.living);
  }, 60_000);

  it('going to bed and sleeping wait for the learner to be in the story’s room', async () => {
    const pack = await loadActiveSpanishTownPack();
    const r = await rig(await seedHouseSave({ pack, step: 'q3PickWater1' }));
    expect(r.runner.walkTo(r.deps, ROOMS.bedroom)).toBe(true);
    const away = r.runner.view(r.deps);
    const before = JSON.stringify(r.flag());
    expect(r.runner.sleep(r.deps, away?.cue ?? {})).toBeNull();
    expect(r.runner.apply(r.deps, away?.cue ?? {}, { kind: 'timeout' })).toBe(false);
    expect(JSON.stringify(r.flag())).toBe(before);
    expect(r.runner.view(r.deps)?.step).toBe('q3PickWater1');
  }, 60_000);
});
