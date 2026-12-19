// @vitest-environment jsdom
import { townItemProgressKey, type TownEngine, type TownSave } from '@coqui/contracts';
import type { QuestSnapshot } from '@coqui/world';
import { act, fireEvent, screen, waitFor } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { unifiedFamilyHouseInProgress } from '../src/family-house-guard.ts';
import { recordHouseOutcomes } from '../src/family-house-outcomes.ts';
import { resolveBeatCaption } from '../src/labels.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  loadTestFamilyHouseQuests,
  makeAdultTownSave,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1885: while the unified runner plays a kid's Family House (the engine has no house of its
 * own), the Town feature keeps the learner in it: no Sleep, no travel and no free-roam tap until
 * the story is finished. Every engine here is built with `withFamilyHouse: false`.
 */

const FLAG = 'quest.family_house';
const HOUSE = 'family_house';
const OTHER = 'grocery_store';
const WAY_OUT = { kind: 'doorway', id: 'exit_to_town_map' } as const;
const WAY_OUT_AT = { x: 0.5, y: 0.95 } as const;

function questIds(count: number): string[] {
  return Array.from({ length: count }, (_, i) => `quest_house_${String(i).padStart(2, '0')}`);
}

function kidSave(flag: Readonly<Record<string, unknown>> | null, room = 'family_house_front'): TownSave {
  return makeKidTownSave({
    currentBuildingId: HOUSE,
    currentRoomId: room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      ...(flag === null ? {} : { [FLAG]: flag }),
    },
  });
}

const legacyThree = (): TownSave => kidSave({ scriptState: { completedQuests: questIds(3) } });
const finished = (): TownSave =>
  kidSave({ scriptState: { step: 'q15Done', completedQuests: questIds(16) } });

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

function stepOf(engine: TownEngine): unknown {
  const flag = engine.exportSave().worldFlags[FLAG] as Record<string, unknown> | undefined;
  return (flag?.['scriptState'] as Record<string, unknown> | undefined)?.['step'];
}

/** The learner's house with the unified runner playing it (the engine has no house). */
async function mount(
  save: TownSave,
  route: React.ComponentProps<typeof TownEntryScreen>['route'] = { type: 'tabRoute', tab: 'town' },
) {
  const pack = await loadActiveSpanishTownPack();
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: false });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  const view = renderWithCoqui({ ...env.services, townEngine: engine }, <TownEntryScreen route={route} />);
  await flush();
  const stage = () => {
    const made = env.host.townStageFactory.creations.at(-1)?.stage;
    if (made === undefined) throw new Error('the room mounted no stage');
    return made;
  };
  const said = (): string[] =>
    env.host.clipPlayer.calls.flatMap((call) =>
      call.kind === 'play' || call.kind === 'playAtRate' ? [call.clipId] : [],
    );
  return { pack, env, engine, view, stage, said };
}

type Mounted = Awaited<ReturnType<typeof mount>>;

async function openMap(m: Mounted): Promise<void> {
  act(() => {
    m.stage().emitTap(WAY_OUT, WAY_OUT_AT);
  });
  await flush();
  expect(screen.getByRole('heading', { name: TOWN_WORDING.townMapButton })).toBeInTheDocument();
}

const roomShown = (): boolean =>
  screen.queryByRole('button', { name: TOWN_WORDING.roomTargetsLabel }) !== null;

function unlockedOtherBuilding(): HTMLElement {
  const found = [...document.querySelectorAll<HTMLElement>('button[data-locked="false"]')].find(
    (button) => !/family|house|casa/i.test(button.getAttribute('aria-label') ?? ''),
  );
  if (found === undefined) throw new Error('no other building is open on the map');
  return found;
}

describe('The unified Family House keeps the learner in it (#1885)', () => {
  it('1. a migrated legacy save (quests 00 to 02 done) resumes at q3PickWater1', async () => {
    const m = await mount(legacyThree());
    await waitFor(() => {
      expect(stepOf(m.engine)).toBe('q3PickWater1');
    });
    expect(m.engine.state.currentBuildingId).toBe(HOUSE);
  }, 60_000);

  it('2. map Sleep and travel do nothing and return to the room; the save never leaves the house', async () => {
    const m = await mount(legacyThree());
    await waitFor(() => {
      expect(stepOf(m.engine)).toBe('q3PickWater1');
    });
    const day = m.engine.state.townDay;
    const seen = new Set<string>();
    const sub = m.engine.changes.subscribe(() => {
      seen.add(m.engine.exportSave().currentBuildingId);
    });

    await openMap(m);
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sleepButton }));
    await flush();
    expect(m.engine.state.townDay).toBe(day);
    expect(roomShown()).toBe(true);

    await openMap(m);
    fireEvent.click(unlockedOtherBuilding());
    await flush();
    expect(m.engine.state.currentBuildingId).toBe(HOUSE);
    expect(m.engine.exportSave().currentBuildingId).toBe(HOUSE);
    expect(roomShown()).toBe(true);
    expect(seen.has(OTHER)).toBe(false);
    expect(stepOf(m.engine)).toBe('q3PickWater1');
    sub();
  }, 60_000);

  it('3. an incoming place route to another building does not travel, and shows the room', async () => {
    const m = await mount(legacyThree(), { type: 'placeRoute', placeId: OTHER });
    await waitFor(() => {
      expect(stepOf(m.engine)).toBe('q3PickWater1');
    });
    expect(m.engine.state.currentBuildingId).toBe(HOUSE);
    expect(m.engine.exportSave().currentBuildingId).toBe(HOUSE);
    expect(roomShown()).toBe(true);
  }, 60_000);

  it('4. a tap the runner does not take (the house itself at Q3) keeps the quest caption and Replay', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = await seedHouseSave({ pack, step: 'q3PickWater1', fields: toFields({ abuelaAt: 'porch' }) });
    const m = await mount(save);
    const line = resolveBeatCaption(m.pack, 'q03_1_u2', 'male');
    if (line === null) throw new Error('the pack has no line for q03_1_u2');
    const squeezed = (text: string): string => text.replace(/\s+/g, '');
    const caption = (): string => squeezed(screen.queryByTestId('town-caption-card')?.textContent ?? '');
    expect(stepOf(m.engine)).toBe('q3PickWater1');
    expect(caption()).toContain(squeezed(line.text));

    act(() => {
      m.stage().emitTap({ kind: 'item', id: 'ta_fh_front_house' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(stepOf(m.engine)).toBe('q3PickWater1');
    expect(caption()).toContain(squeezed(line.text));
    expect(caption()).not.toContain('casa');
    expect(m.said()).not.toContain('tap_house');

    // The right input moves on; the caption is still not the house's and Replay does not say it.
    await waitFor(async () => {
      act(() => {
        m.stage().emitTap({ kind: 'item', id: 'ta_fh_front_water' }, { x: 0.5, y: 0.5 });
      });
      await flush();
      expect(stepOf(m.engine)).not.toBe('q3PickWater1');
    });
    expect(caption()).not.toContain('casa');
    const before = m.said().length;
    const replay = screen.queryByRole('button', { name: TOWN_WORDING.replayLineSemantic });
    if (replay !== null) {
      fireEvent.click(replay);
      await flush();
    }
    expect(m.said().slice(before)).not.toContain('tap_house');
    expect(m.said()).not.toContain('tap_house');
  }, 60_000);

  it('5. a finished house: Sleep and travel work, and a free tap gets its free-roam reaction', async () => {
    const m = await mount(finished());
    const day = m.engine.state.townDay;
    await openMap(m);
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sleepButton }));
    await flush();
    expect(m.engine.state.townDay).toBeGreaterThan(day);

    fireEvent.click(unlockedOtherBuilding());
    await flush();
    expect(m.engine.state.currentBuildingId).not.toBe(HOUSE);
    m.view.unmount();

    const free = await mount(finished());
    act(() => {
      free.stage().emitTap({ kind: 'item', id: 'ta_fh_front_house' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(free.said()).toContain('tap_house');
  }, 60_000);

  it('5b. a place route travels once the house is finished', async () => {
    const m = await mount(finished(), { type: 'placeRoute', placeId: OTHER });
    expect(m.engine.state.currentBuildingId).toBe(OTHER);
  }, 60_000);
});

describe('unifiedFamilyHouseInProgress', () => {
  it('is true only while a kid is in an unfinished house played by the runner', async () => {
    const pack = await loadActiveSpanishTownPack();
    const quests = await loadTestFamilyHouseQuests(pack);
    const engineFor = (save: TownSave, withFamilyHouse = false): TownEngine =>
      createTownTestEnv({ pack, initialSave: save, withFamilyHouse }).townEngine;

    expect(unifiedFamilyHouseInProgress(engineFor(kidSave(null)), undefined)).toBe(false);
    const native = engineFor(kidSave(null), true);
    expect('familyHouse' in native && (native as { familyHouse: unknown }).familyHouse).not.toBeNull();
    expect(unifiedFamilyHouseInProgress(native, quests)).toBe(false);
    expect(unifiedFamilyHouseInProgress(engineFor(kidSave(null)), quests)).toBe(true);
    expect(unifiedFamilyHouseInProgress(engineFor(legacyThree()), quests)).toBe(true);
    expect(unifiedFamilyHouseInProgress(engineFor(finished()), quests)).toBe(false);
    expect(unifiedFamilyHouseInProgress(engineFor(makeAdultTownSave()), quests)).toBe(false);
  }, 60_000);
});

describe('recordHouseOutcomes gives each check its own outcome id', () => {
  it('two distinct checks in the same millisecond are both recorded (real TownWorldEngine)', async () => {
    const pack = await loadActiveSpanishTownPack();
    const keyOf = (id: string): string => {
      const item = pack.items[id];
      if (item === undefined) throw new Error(`no ${id}`);
      return townItemProgressKey(item);
    };
    const water = keyOf('item_water');
    const juice = keyOf('item_juice');
    const env = createTownTestEnv({
      pack,
      initialSave: legacyThree(),
      withFamilyHouse: false,
      seedProgress: (progress) => {
        for (const key of [water, juice]) {
          progress.markMet(key);
          progress.answer(key, 'ear', { ok: false, intro: false });
        }
      },
    });
    // The save's own real day (2026-11-20), so the engine accepts an outcome stamped now.
    env.host.clock.set(Date.UTC(2026, 10, 20, 12));
    const nowMs = env.host.clock.nowMs();
    const snap = (checks: readonly { itemId: string; passed: boolean }[]): QuestSnapshot =>
      ({ context: { checks, taughtVocabIds: [], quests: [] } }) as unknown as QuestSnapshot;
    const one = { itemId: 'item_water', passed: true };
    const two = { itemId: 'item_juice', passed: true };
    const base = { pack, progress: env.progressStore, nowMs, quest: 3, step: 'q3PickWater1', engine: env.townEngine };
    const earN = (key: string): number => env.progressStore.word(key)?.ear.n ?? 0;
    const [waterBefore, juiceBefore] = [earN(water), earN(juice)];

    const ledger = recordHouseOutcomes({ ...base, before: snap([]), after: snap([one]), ledger: {} });
    recordHouseOutcomes({ ...base, before: snap([one]), after: snap([one, two]), ledger });

    expect(earN(water)).toBeGreaterThan(waterBefore);
    expect(earN(juice)).toBeGreaterThan(juiceBefore);
  }, 60_000);
});
