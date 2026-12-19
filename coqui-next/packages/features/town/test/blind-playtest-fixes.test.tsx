// @vitest-environment jsdom
import type { LoadedTownPack } from '@coqui/content';
import type { TownEngine, TownPack, TownSnapshot } from '@coqui/contracts';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, within } from '@testing-library/react';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  DEFAULT_ADULT_APPEARANCE,
  DEFAULT_KID_APPEARANCE,
  firstCreatorAppearance,
} from '../src/creator-catalog.ts';
import { TOWN_WORDING, TownEntryScreen, TownMapScreen } from '../src/index.ts';
import {
  readableLineMs,
  SILENT_LINE_MAX_MS,
  SILENT_LINE_MIN_MS,
  silentLineHoldMs,
} from '../src/line-pacing.ts';
import { resolveRoomTargetRows } from '../src/room-target-rows.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { describeHouseModes, innerHouse } from './house-modes.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1854: what a blind playtest of the first quests found, each held by a test here.
 * (The person guides and Abuela's place on the porch are in `family-house-glow.test.ts`,
 * `family-house-playthrough.test.tsx` and `porch-abuela-door-picks.test.tsx`.)
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const CSS = readFileSync(resolve(import.meta.dirname, '../src/town.css'), 'utf8');

/** The declarations of the first rule whose selector is exactly `selector`. */
function cssRule(selector: string): string {
  const start = CSS.indexOf(`\n${selector} {`);
  if (start < 0) throw new Error(`no rule for ${selector}`);
  const end = CSS.indexOf('}', start);
  return CSS.slice(start, end);
}

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

function scriptOf(engine: TownEngine): Readonly<Record<string, unknown>> {
  const raw = engine.exportSave().worldFlags['quest.family_house'];
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return {};
  const script = (raw as Readonly<Record<string, unknown>>)['scriptState'];
  if (typeof script !== 'object' || script === null || Array.isArray(script)) return {};
  return script as Readonly<Record<string, unknown>>;
}

async function mountHouse(
  step: FamilyHouseStep,
  _questNumber: number,
  fields: Readonly<Record<string, unknown>> = {},
  setup?: (env: ReturnType<typeof createTownTestEnv>) => void,
) {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: innerHouse() });
  setup?.(env);
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  const view = renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await flush();
  const stage = env.host.townStageFactory.creations[0]?.stage;
  if (stage === undefined) throw new Error('the room mounted no stage');
  return {
    pack,
    env,
    engine,
    stage,
    view,
    step: () => String(scriptOf(engine)['step']),
    beats: () => {
      const beats = scriptOf(engine)['headlessBeats'];
      return Array.isArray(beats) ? beats.map(String) : [];
    },
    plays: () => env.host.clipPlayer.calls.filter((call) => call.kind === 'play').length,
  };
}

function openRoomTargets(): HTMLElement {
  fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
  fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.roomTargetsOpenButton }));
  return screen.getByRole('dialog');
}

function lockedNotices(): string[] {
  return Array.from(document.querySelectorAll('.town-locked-notice')).map(
    (node) => node.textContent,
  );
}

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describeHouseModes('A line whose sound did not play stays long enough to read', () => {
  it('gives every line a floor, more for a longer line, and a ceiling', () => {
    expect(readableLineMs(null)).toBe(SILENT_LINE_MIN_MS);
    expect(readableLineMs('')).toBe(SILENT_LINE_MIN_MS);
    expect(readableLineMs('¡Gracias!')).toBe(SILENT_LINE_MIN_MS);
    expect(readableLineMs('Ay, qué calor. Tengo sed. Quiero agua.')).toBe(600 + 7 * 350);
    expect(readableLineMs(Array.from({ length: 40 }, () => 'palabra').join(' '))).toBe(
      SILENT_LINE_MAX_MS,
    );
    expect(SILENT_LINE_MIN_MS).toBeGreaterThanOrEqual(1600);
  });

  it('counts the time the line was already up, and holds nothing back with reduced motion', () => {
    expect(silentLineHoldMs('¡Gracias!', 0, false)).toBe(1600);
    expect(silentLineHoldMs('¡Gracias!', 600, false)).toBe(1000);
    expect(silentLineHoldMs('¡Gracias!', 5000, false)).toBe(0);
    expect(silentLineHoldMs('¡Gracias!', Number.NaN, false)).toBe(1600);
    expect(silentLineHoldMs('¡Gracias!', -50, false)).toBe(1600);
    expect(silentLineHoldMs('Ay, qué calor. Tengo sed. Quiero agua.', 0, true)).toBe(0);
  });

  const SILENT_PLAYERS = [
    {
      name: 'the player answers false (the recording is missing, would not load, or sound is off)',
      setup: (env: ReturnType<typeof createTownTestEnv>): void => {
        env.host.clipPlayer.muted = true;
      },
    },
    {
      name: 'the player rejects',
      setup: (env: ReturnType<typeof createTownTestEnv>): void => {
        vi.spyOn(env.host.clipPlayer, 'play').mockImplementation((clipId: string) => {
          env.host.clipPlayer.calls.push({ kind: 'play', clipId, rate: 1, limitMs: null } as never);
          return Promise.reject(new Error('the device would not play it'));
        });
      },
    },
  ] as const;

  for (const silent of SILENT_PLAYERS) {
    it(`holds each line before the next one when ${silent.name}`, async () => {
      vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
      const m = await mountHouse('q2CloseDoor', 2, { abuelaAt: 'porch', porchDoor: 'open' }, silent.setup);
      act(() => {
        m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
      });
      await flush();
      // Closing the door queues three lines. The first is on screen, and nothing was heard.
      expect(m.step()).toBe('q3PickWater1');
      expect(m.plays()).toBe(1);
      const caption = (): string => document.querySelector('.town-caption-card')?.textContent ?? '';
      const first = caption();
      expect(first).toMatch(/Gracias/);

      // It is still there just short of the floor: the conversation does not flash past.
      await act(async () => {
        vi.advanceTimersByTime(SILENT_LINE_MIN_MS - 10);
        await Promise.resolve();
      });
      await flush();
      expect(m.plays()).toBe(1);
      expect(caption()).toBe(first);

      // Then the next line comes, and it too is held: a longer line for longer.
      await act(async () => {
        vi.advanceTimersByTime(20);
        await Promise.resolve();
      });
      await flush();
      expect(m.plays()).toBe(2);
      const second = caption();
      expect(second).not.toBe(first);
      await act(async () => {
        vi.advanceTimersByTime(SILENT_LINE_MIN_MS + 200);
        await Promise.resolve();
      });
      await flush();
      expect(m.plays(), 'a longer line outlasts the floor').toBe(2);
      await act(async () => {
        vi.advanceTimersByTime(readableLineMs('Ay, qué calor. Tengo sed. Quiero agua.'));
        await Promise.resolve();
      });
      await flush();
      expect(m.plays()).toBe(3);
      expect(caption()).toMatch(/Un vaso de agua/);
    }, 60_000);
  }

  it('drops the wait when the learner leaves the room, and never advances the script after', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const m = await mountHouse('q2CloseDoor', 2, { abuelaAt: 'porch', porchDoor: 'open' }, (env) => {
      env.host.clipPlayer.muted = true;
    });
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(m.plays()).toBe(1);
    m.view.unmount();
    await act(async () => {
      vi.advanceTimersByTime(20_000);
      await Promise.resolve();
    });
    expect(m.plays()).toBe(1);
  }, 60_000);

  it('does not wait at all with reduced motion', async () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string) =>
        ({
          matches: query.includes('prefers-reduced-motion'),
          media: query,
          onchange: null,
          addEventListener: () => {},
          removeEventListener: () => {},
          dispatchEvent: () => false,
        }) as unknown as MediaQueryList,
    );
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const m = await mountHouse('q2CloseDoor', 2, { abuelaAt: 'porch', porchDoor: 'open' }, (env) => {
      env.host.clipPlayer.muted = true;
    });
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    await flush();
    // No timer was advanced: every line went by on its own.
    expect(m.plays()).toBe(3);
  }, 60_000);

  it('a line that played to its end moves on at once, with no wait', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const m = await mountHouse('q2CloseDoor', 2, { abuelaAt: 'porch', porchDoor: 'open' });
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    await flush();
    expect(m.plays()).toBe(3);
  }, 60_000);
});

describeHouseModes('A tap on something closed gets an answer', () => {
  // Issue #1890: the whole house is open while a quest is on. In the live app the runner plays the
  // house, and a room picked on the map or a door tapped in the scene is walked to; the story
  // waits where it is. An engine that plays the house itself still refuses the way, and that
  // refusal is answered, never met with silence.
  it('a room of the house picked on the map is walked to, and a refusal from the engine is said', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    expect(lockedNotices()).toEqual([]);
    fireEvent.click(screen.getByRole('button', { name: /^House map, currently in / }));
    // The map marks no room of the house closed.
    expect(screen.queryByRole('button', { name: /, opens later$/ })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: /^Walk to La sala\b/ }));
    await flush();
    if (!innerHouse()) {
      expect(m.engine.state.currentRoomId).toBe(FAMILY_HOUSE_ROOMS.living);
      // The quest is kept as it was, to be picked up again on the porch.
      expect(m.step()).toBe('q3PickWater1');
      expect(lockedNotices()).toEqual([]);
      return;
    }
    expect(m.engine.state.currentRoomId).toBe(FRONT);
    const notices = lockedNotices();
    expect(notices).toHaveLength(1);
    expect(notices[0]).toMatch(/^La sala\b.* opens later\. Finish this task first\.$/);
    expect(document.querySelector('.town-locked-notice')).toHaveAttribute('role', 'status');

    // Said once, then gone: it does not sit over the scene.
    await act(async () => {
      vi.advanceTimersByTime(5100);
      await Promise.resolve();
    });
    expect(lockedNotices()).toEqual([]);
  }, 60_000);

  it('a door the task does not ask for is walked through from the list and from the scene, and a refusal from the engine is said', async () => {
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    const sheet = openRoomTargets();
    fireEvent.click(within(sheet).getByRole('button', { name: /^Go to La sala/ }));
    await flush();
    if (!innerHouse()) {
      expect(m.engine.state.currentRoomId).toBe(FAMILY_HOUSE_ROOMS.living);
      expect(m.step()).toBe('q3PickWater1');
      expect(lockedNotices().join(' ')).not.toMatch(/opens later/);
      // And back out through the door in the scene, to the porch the quest waits on.
      const stage = m.env.host.townStageFactory.creations.at(-1)?.stage;
      if (stage === undefined) throw new Error('the living room mounted no stage');
      act(() => {
        stage.emitTap({ kind: 'doorway', id: 'door_to_front' }, { x: 0.5, y: 0.5 });
      });
      await flush();
      expect(m.engine.state.currentRoomId).toBe(FRONT);
      expect(m.step()).toBe('q3PickWater1');
      expect(lockedNotices().join(' ')).not.toMatch(/opens later/);
      return;
    }
    expect(m.engine.state.currentRoomId).toBe(FRONT);
    expect(lockedNotices().join(' ')).toMatch(/La sala.* opens later/);

    // Any tap in the room takes the notice away again.
    act(() => {
      m.stage.emitTap({ kind: 'item', id: 'ta_fh_front_house' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(lockedNotices().join(' ')).not.toMatch(/opens later/);

    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(lockedNotices().join(' ')).toMatch(/La sala.* opens later/);
  }, 60_000);

  it('stays quiet when the door is the one the task asks for', async () => {
    const m = await mountHouse('q1TapDoor', 1);
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'door_to_living' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(m.step()).toBe('q1TapWindow');
    expect(lockedNotices().join(' ')).not.toMatch(/opens later/);
  }, 60_000);

  function mapSnapshot(pack: LoadedTownPack, unlocked: readonly string[]): TownSnapshot {
    const env = createTownTestEnv({ pack, initialSave: makeKidTownSave(), withFamilyHouse: true });
    return { ...env.townEngine.state, unlockedBuildingIds: new Set(unlocked) };
  }

  it('the town map names the closed place, in a line that stays in view under the list', async () => {
    const pack = await loadActiveSpanishTownPack();
    const travel = vi.fn<(buildingId: string) => boolean>(() => false);
    const env = createTownTestEnv({ pack });
    const view = renderWithCoqui(
      env.services,
      <TownMapScreen
        pack={pack}
        snapshot={mapSnapshot(pack, ['family_house', 'grocery_store'])}
        isA1KidMode
        activeHomeBuildingId="family_house"
        onTravel={travel}
        onSleep={() => {}}
        onBackToRoom={() => {}}
      />,
    );
    expect(view.container.querySelector('.town-map-status')).toBeNull();

    // A place the map shows as locked.
    const locked = view.container.querySelector<HTMLElement>('.town-map-card[data-locked="true"]');
    if (locked === null) throw new Error('the map shows no locked place');
    const lockedName = locked.querySelector('.town-map-card__top')?.textContent ?? '';
    fireEvent.click(locked);
    expect(travel).not.toHaveBeenCalled();
    const status = (): HTMLElement => {
      const node = view.container.querySelector<HTMLElement>('.town-map-status');
      if (node === null) throw new Error('the map said nothing');
      return node;
    };
    expect(status()).toHaveAttribute('role', 'status');
    expect(status().textContent).toBe(TOWN_WORDING.placeOpensLaterHint(lockedName));
    expect(lockedName.length).toBeGreaterThan(2);

    // A place the map shows as open, that the town still will not let the learner go to (the
    // corner shop while the house story is on): the same answer, never silence.
    const open = Array.from(
      view.container.querySelectorAll<HTMLElement>('.town-map-card[data-locked="false"]'),
    ).find((card) => card.getAttribute('data-current') !== 'true');
    if (open === undefined) throw new Error('the map shows no open place');
    const openName = open.querySelector('.town-map-card__top')?.textContent ?? '';
    fireEvent.click(open);
    expect(travel).toHaveBeenCalledTimes(1);
    expect(status().textContent).toBe(TOWN_WORDING.placeOpensLaterHint(openName));

    // The line comes after the list, in the slot that sticks above the tab bar.
    const slot = status().parentElement;
    expect(slot).toHaveClass('town-map-status-slot');
    const grid = view.container.querySelector('.town-map-grid');
    if (grid === null || slot === null) throw new Error('no list');
    expect(grid.compareDocumentPosition(slot) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(cssRule('.town-map-status-slot')).toMatch(/position: sticky/);
    expect(cssRule('.town-map-status-slot')).toMatch(/inset-block-end: calc\(var\(--noche-size-above-tab-bar\)/);

    // A place that lets the learner in says nothing.
    travel.mockReturnValue(true);
    fireEvent.click(open);
    expect(view.container.querySelector('.town-map-status')).toBeNull();
  });

  it('the map list ends above the tab bar with room to spare', () => {
    const rules = CSS.split('\n.town-map-screen {').slice(1).map((rest) => rest.slice(0, rest.indexOf('}')));
    const own = rules.find((rule) => rule.includes('padding-block-end'));
    expect(own).toBeDefined();
    expect(own).toMatch(
      /padding-block-end: calc\(var\(--noche-size-above-tab-bar\) \+ env\(safe-area-inset-bottom, 0px\) \+ 72px\)/,
    );
  });
});

describeHouseModes('The list of what is in the room', () => {
  it('names every row differently, and names a thing known by a describing word', async () => {
    const m = await mountHouse('q5WaterBig', 5, { abuelaAt: 'porch' });
    const sheet = openRoomTargets();
    const names = within(sheet)
      .getAllByRole('button', { name: /^(Talk to|Tap|Go to)/ })
      .map((row) => row.getAttribute('aria-label') ?? '');
    expect(new Set(names).size).toBe(names.length);
    const plant = m.pack.items['item_plant']?.lemma ?? '';
    const big = m.pack.items['adj_big']?.lemma ?? '';
    const small = m.pack.items['adj_small']?.lemma ?? '';
    const chair = m.pack.items['item_chair']?.lemma ?? '';
    expect([plant, big, small, chair].every((word) => word !== '')).toBe(true);
    // Never the describing word alone.
    expect(names).not.toContain(`Tap ${big}`);
    expect(names).not.toContain(`Tap ${small}`);
    expect(names).toEqual(
      expect.arrayContaining([
        `Tap ${plant} ${big}`,
        `Tap ${plant} ${small}`,
        `Tap ${plant} ${small} 2`,
        `Tap ${chair}`,
        `Tap ${chair} 2`,
      ]),
    );
    // The row still does what the thing does: the big plant is watered from the list.
    expect(m.step()).toBe('q5WaterBig');
  }, 60_000);

  it('keeps the pack word when the language is not one whose word order is written here', async () => {
    const pack = await loadActiveSpanishTownPack();
    const other: TownPack = { ...pack, language: { ...pack.language, code: 'de' } };
    const extras = [{ id: 'plant_big_planter', itemId: 'adj_big' }];
    const big = pack.items['adj_big']?.lemma ?? '';
    const plant = pack.items['item_plant']?.lemma ?? '';
    expect(resolveRoomTargetRows(other, undefined, extras).map((row) => row.label)).toEqual([big]);
    expect(resolveRoomTargetRows(pack, undefined, extras).map((row) => row.label)).toEqual([
      `${plant} ${big}`,
    ]);
    // Two things with one name: the first keeps it, the next are numbered.
    const twice = [
      { id: 'a', itemId: 'item_chair' },
      { id: 'b', itemId: 'item_chair' },
      { id: 'c', itemId: 'item_chair' },
    ];
    const chair = pack.items['item_chair']?.lemma ?? '';
    expect(resolveRoomTargetRows(pack, undefined, twice).map((row) => row.label)).toEqual([
      chair,
      `${chair} 2`,
      `${chair} 3`,
    ]);
  });

  it('makes a door row stand out only when the task sends the learner to that door', async () => {
    // Picking up the water: the door is not asked for, so no door row stands out.
    const picking = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    expect(picking.stage.snapshot.doorways.some((door) => door.highlighted)).toBe(false);
    let sheet = openRoomTargets();
    const doorRows = (): HTMLElement[] =>
      within(sheet).getAllByRole('button', { name: /^Go to / });
    expect(doorRows().length).toBeGreaterThan(0);
    for (const row of doorRows()) expect(row).toHaveAttribute('data-guided', 'false');
    picking.view.unmount();

    // "Knock on the door": the door is the answer, and its row alone stands out.
    const knocking = await mountHouse('q1TapDoor', 1);
    const asked = knocking.stage.snapshot.doorways.filter((door) => door.highlighted).map((door) => door.id);
    expect(asked).toEqual(['door_to_living']);
    sheet = openRoomTargets();
    expect(doorRows().filter((row) => row.getAttribute('data-guided') === 'true')).toHaveLength(1);
    expect(
      within(sheet).getByRole('button', { name: /^Go to La sala/ }),
    ).toHaveAttribute('data-guided', 'true');

    // The colour belongs to the guided door only.
    expect(CSS).not.toMatch(/\n\.town-target-row--door \{/);
    expect(cssRule('.town-target-row--door[data-guided="true"]')).toMatch(/border-color: var\(--noche-listening\)/);
  }, 60_000);

  it('keeps the hidden keyboard button inside the screen', () => {
    const rule = cssRule('.town-hud-chip--quiet:not(:focus-within)');
    expect(rule).toMatch(/position: absolute/);
    expect(rule).toMatch(/inset-inline-start: 0/);
    expect(rule).toMatch(/inset-block-start: 0/);
  });

  it('hands the water to Abuela from the list as it does in the scene: walk over, turn, then give', async () => {
    const m = await mountHouse('q3GiveAbuela1', 3, {
      abuelaAt: 'porch',
      heldItemId: 'item_water',
    });
    // The learner holds the water (set up through the script the way the pick-up leaves it).
    if (m.step() !== 'q3GiveAbuela1') throw new Error('not at the hand-over');
    const sheet = openRoomTargets();
    const before = m.stage.commands.length;
    fireEvent.click(within(sheet).getByRole('button', { name: /Talk to Abuela/ }));
    await flush();
    const sent = m.stage.commands.slice(before);
    const walkAt = sent.findIndex((command) => command.type === 'walkTo');
    const turnAt = sent.findIndex(
      (command) =>
        command.type === 'turnTo' && command.target.kind === 'actor' && command.target.id === 'abuela',
    );
    expect(walkAt, 'the learner walks to Abuela').toBeGreaterThanOrEqual(0);
    expect(turnAt, 'then turns to her').toBeGreaterThan(walkAt);
  }, 60_000);
});

describeHouseModes('Words, tips and the goal ring', () => {
  it('shows the bare word in the meaning popover and puts the tip away while it is open', async () => {
    const m = await mountHouse('q0SayMami', 0);
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    const card = screen.getByTestId('town-caption-card');
    const words = Array.from(card.querySelectorAll<HTMLButtonElement>('button[data-word]'));
    const marked = words.find((word) => /^[¿¡]/.test(word.textContent) || /[.?!,…]$/.test(word.textContent));
    if (marked === undefined) throw new Error('the line has no word with a mark on it');
    const raw = marked.textContent;
    expect(screen.queryByTestId('town-first-quest-tip')).not.toBeNull();

    fireEvent.click(marked);
    await flush();
    const title = document.querySelector('[data-noche-popover] .noche-popover__word');
    if (title === null) throw new Error('no popover');
    expect(title.textContent).not.toBe(raw);
    expect(title.textContent).toBe(raw.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, ''));
    expect(title.textContent).toMatch(/^[\p{L}\p{N}]/u);
    expect(title.textContent).toMatch(/[\p{L}\p{N}]$/u);
    // The line itself keeps its marks.
    expect(marked.textContent).toBe(raw);
    // The tip steps aside for the popover, and comes back when it closes.
    expect(screen.queryByTestId('town-first-quest-tip')).toBeNull();

    fireEvent.click(marked);
    await flush();
    expect(document.querySelector('[data-noche-popover]')).toBeNull();
    expect(screen.queryByTestId('town-first-quest-tip')).not.toBeNull();

    // Closed another way (a press elsewhere): the tip still comes back.
    fireEvent.click(marked);
    await flush();
    expect(screen.queryByTestId('town-first-quest-tip')).toBeNull();
    fireEvent.pointerDown(document.body);
    await flush();
    expect(document.querySelector('[data-noche-popover]')).toBeNull();
    expect(screen.queryByTestId('town-first-quest-tip')).not.toBeNull();
  }, 60_000);

  it('the goal ring says the goal and the step, and the step changes as the quest moves', async () => {
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    const ring = (): string =>
      screen.getByRole('button', { name: /^Goal:/ }).getAttribute('aria-label') ?? '';
    const first = ring();
    expect(first).toMatch(/^Goal: .+ \(step 1 of \d+\)$/);
    // What is drawn in the ring is what is said.
    expect(screen.getByRole('button', { name: /^Goal:/ }).textContent).toMatch(/^1\/\d+$/);

    act(() => {
      m.stage.emitTap({ kind: 'item', id: 'ta_fh_front_water' }, { x: 0.5, y: 0.5 });
    });
    await flush();
    expect(m.step()).toBe('q3GiveAbuela1');
    expect(ring()).toMatch(/^Goal: .+ \(step 2 of \d+\)$/);
    expect(ring()).not.toBe(first);
    expect(TOWN_WORDING.goalRingSemantic('Hola')).toBe('Goal: Hola');
  }, 60_000);

  it('keeps the way to "How it works" at the bottom of the task list however long it is', () => {
    const rule = cssRule('.town-quest-sheet__controls');
    expect(rule).toMatch(/position: sticky/);
    expect(rule).toMatch(/inset-block-end: 0/);
    expect(rule).toMatch(/background: var\(--noche-panel\)/);
  });

  it('on a wide screen the line, the mic and the tip sit to the side, clear of the middle', () => {
    const wide = CSS.slice(CSS.indexOf('/* --- Wide screens: the middle of the scene stays clear --- */'));
    expect(wide).toMatch(/@media \(min-width: 900px\)/);
    const block = wide.slice(0, wide.indexOf('\n}\n') + 3);
    expect(block).toMatch(/\.town-dock,\s*\.town-tip-banner \{\s*align-self: flex-start;/);
    expect(block).toMatch(/inline-size: min\(400px, 32vw\)/);
  });
});

describe('The first character creator', () => {
  it('starts from the kid default when the game only holds the placeholder look', () => {
    const placeholder = {
      sex: 'male' as const,
      bodyId: 'default',
      skinToneId: 'default',
      hairId: 'default',
      hairColorId: 'default',
      primaryColorId: 'shirt_teal',
      accentColorId: 'default',
      gearIds: [],
    };
    expect(firstCreatorAppearance(placeholder, 'a1')).toBe(DEFAULT_KID_APPEARANCE);
    expect(firstCreatorAppearance(undefined, 'a1')).toBe(DEFAULT_KID_APPEARANCE);
    expect(firstCreatorAppearance(null, 'a2')).toBe(DEFAULT_ADULT_APPEARANCE);
    // A look someone chose is kept as it is, teal top and all.
    const chosen = { ...DEFAULT_KID_APPEARANCE, primaryColorId: 'shirt_teal', hairId: 'hair_curls' };
    expect(firstCreatorAppearance(chosen, 'a1')).toBe(chosen);
    // The kid's model wears a yellow shirt: the swatch that starts ticked is the warm sand one.
    expect(DEFAULT_KID_APPEARANCE.primaryColorId).toBe('shirt_gold');
  });

  it('opens with the top colour ticked that matches the kid on screen', async () => {
    const pack = await loadActiveSpanishTownPack();
    const env = createTownTestEnv({ pack, withFamilyHouse: true });
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    await flush();
    expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
    const ticked = screen
      .getAllByRole('radio', { checked: true })
      .map((radio) => radio.getAttribute('aria-label') ?? radio.textContent);
    expect(ticked).toContain('Warm sand top');
    expect(ticked).not.toContain('Teal top');
  });

  it('scrolls only the choices, between the preview and Start', () => {
    const screenRule = cssRule('.town-creator-screen');
    expect(screenRule).toMatch(/block-size: 100%/);
    expect(screenRule).toMatch(/overflow: hidden/);
    const options = cssRule('.town-creator-options');
    expect(options).toMatch(/overflow-y: auto/);
    expect(options).toMatch(/min-block-size: 0/);
    // The preview and Start are fixed parts of the column: nothing scrolls under either.
    expect(cssRule('.town-creator-preview')).not.toMatch(/position: sticky/);
    expect(cssRule('.town-creator-preview')).toMatch(/flex: none/);
    expect(cssRule('.town-creator-footer')).toMatch(/flex: none/);
    expect(cssRule('.town-creator-footer')).toMatch(/var\(--noche-size-above-tab-bar\)/);
  });
});
