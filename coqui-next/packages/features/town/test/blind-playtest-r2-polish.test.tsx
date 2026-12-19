// @vitest-environment jsdom
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { getTownScene } from '@coqui/town-scenes';
import { FAMILY_HOUSE_GRAPH, FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { fireEvent, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { toStageAppearance } from '../src/creator-catalog.ts';
import {
  familyHouseOpenRoomIds,
  shortestFamilyHouseDoorPath,
} from '../src/family-house-targets.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import { resolveRoomLabel } from '../src/labels.ts';
import { buildTownStageSnapshot } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
} from './fixtures.ts';
import { seedHouseSave, toFields } from './house-bot.ts';
import { describeHouseModes, innerHouse } from './house-modes.ts';
import { flush, HOLDING, mountHouse } from './watched-stage.tsx';

/**
 * Issue #1870, the second blind playtest, the smaller things it found:
 *
 * - on a wide, low window the house front was drawn taller than the screen: the roof and the top
 *   of the door and window were cut off;
 * - the name of what is held ("agua") lay under a word's meaning when one was opened;
 * - people in a room the scene has no place for (the pet on the patio, Mamá in the kitchen) were
 *   drawn with a body of nobody's, not their own;
 * - the house map did not say which rooms the story has not opened yet;
 * - nothing on the character creator said its choices go on below the first screenful.
 *   (The creator's own check is with its other checks, in `blind-playtest-r2-fixes.test.tsx`.)
 */

const ROOMS = FAMILY_HOUSE_ROOMS;
const HOUSE_ORDER = [
  ROOMS.front,
  ROOMS.living,
  ROOMS.kitchen,
  ROOMS.patio,
  ROOMS.bathroom,
  ROOMS.bedroom,
];
const CSS = readFileSync(resolve(import.meta.dirname, '../src/town.css'), 'utf8');

/** The declarations of the first rule whose selector is exactly `selector`. */
function cssRule(selector: string): string {
  const start = CSS.indexOf(`\n${selector} {`);
  if (start < 0) throw new Error(`no rule for ${selector}`);
  return CSS.slice(start, CSS.indexOf('}', start));
}

/** Everything inside each `@media <query> { ... }` block of the stylesheet, joined. */
function mediaBlocks(query: string): string {
  const head = `\n@media ${query} {`;
  const blocks: string[] = [];
  for (let at = CSS.indexOf(head); at >= 0; at = CSS.indexOf(head, at + 1)) {
    // A block ends at the first closing brace that starts a line.
    blocks.push(CSS.slice(at + head.length, CSS.indexOf('\n}', at)));
  }
  return blocks.join('\n');
}

describe('(F) A wide window shows the whole house front', () => {
  it('lifts the scene behind the centred dock, and not once the dock is in the corner', () => {
    // On a phone the line and the mic lie over the foot of the picture, so the scene is drawn
    // taller than the screen and its floor comes up from behind them.
    expect(cssRule('.town-stage-canvas')).toMatch(
      /block-size: calc\(100% \+ var\(--town-stage-lift, 140px\)\)/,
    );
    // Wide: the dock is in the corner, and the scene fits the screen, roof and all.
    const wide = mediaBlocks('(min-width: 900px)');
    expect(wide).toMatch(/\.town-stage-canvas \{\s*--town-stage-lift: 0px;\s*\}/);
    expect(wide).toMatch(/\.town-dock,\s*\.town-tip-banner \{\s*align-self: flex-start;/);
    // Nothing else sets the lift: narrower than that, it is the full 140px.
    expect(CSS.match(/--town-stage-lift:/g)).toHaveLength(1);
  });
});

describeHouseModes('(G) What is held steps aside for a word’s meaning', () => {
  it('the held name goes while a meaning is open, and is back when it closes', async () => {
    await mountHouse('q4GiveMamaWater', 4, HOLDING.water);
    const pill = (): HTMLElement | null => screen.queryByTestId('town-held-pill');
    expect(pill()).toHaveTextContent('agua');
    const word = screen
      .getByTestId('town-caption-card')
      .querySelector<HTMLButtonElement>('button[data-word]');
    if (word === null) throw new Error('the line has no word to tap');

    fireEvent.click(word);
    await flush();
    expect(document.querySelector('[data-noche-popover]')).not.toBeNull();
    expect(pill()).toBeNull();

    // Closed by the same word.
    fireEvent.click(word);
    await flush();
    expect(document.querySelector('[data-noche-popover]')).toBeNull();
    expect(pill()).toHaveTextContent('agua');

    // Closed by a press elsewhere.
    fireEvent.click(word);
    await flush();
    expect(pill()).toBeNull();
    fireEvent.pointerDown(document.body);
    await flush();
    expect(document.querySelector('[data-noche-popover]')).toBeNull();
    expect(pill()).toHaveTextContent('agua');
  }, 60_000);
});

describeHouseModes('(H) Someone a room has no place for wears their own look', () => {
  it('sends the pack’s look for them, and none for those the scene dresses', async () => {
    const pack = await loadActiveSpanishTownPack();
    const seen = new Map<string, 'own' | 'scene'>();
    for (const roomId of HOUSE_ORDER) {
      const save = makeKidTownSave({
        currentBuildingId: 'family_house',
        currentRoomId: roomId,
        worldFlags: {
          characterCreated: true,
          lifeStage: 'a1_kid',
          movedOut: false,
          a1Stage: 'a1_1',
          'quest.family_house': {
            questNumber: 15,
            scriptState: { scriptVersion: 4, step: 'q15Done', headlessPhase: 'task', headlessBeats: [] },
          },
        },
      });
      const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: innerHouse() });
      const snapshot = buildTownStageSnapshot({
        pack,
        state: env.townEngine.state,
        worldFlags: env.townEngine.exportSave().worldFlags,
        playerAt: null,
        reducedMotion: true,
        familyHouse: env.townEngine.familyHouse,
      });
      const scene = getTownScene(roomId);
      if (scene === null) throw new Error(`no scene for ${roomId}`);
      for (const actor of snapshot.actors) {
        if (actor.kind !== 'npc') continue;
        // The stage's own rule for whose look the scene gives: an entry by either id.
        const dressedByScene = scene.npcs.some(
          (entry) => entry.npcId === actor.id || entry.id === actor.id,
        );
        seen.set(`${roomId}/${actor.id}`, dressedByScene ? 'scene' : 'own');
        if (dressedByScene) {
          expect(actor.appearance, `${actor.id} in ${roomId}`).toBeNull();
        } else {
          const npc = pack.npcs[actor.id];
          if (npc === undefined) throw new Error(`the pack has no ${actor.id}`);
          expect(actor.appearance, `${actor.id} in ${roomId}`).toEqual(
            toStageAppearance(npc.appearance),
          );
          expect(actor.appearance?.bodyId, `${actor.id} in ${roomId}`).toBeTruthy();
        }
      }
    }
    // The cases the playtest saw, by name: the pet on the patio and Mamá in the kitchen wear
    // their own; Abuela in the kitchen and Mamá on the porch keep what the scene gave them.
    expect(seen.get(`${ROOMS.patio}/coqui_mascota`)).toBe('own');
    expect(seen.get(`${ROOMS.kitchen}/mama`)).toBe('own');
    expect(seen.get(`${ROOMS.kitchen}/abuela`)).toBe('scene');
    expect(seen.get(`${ROOMS.front}/mama`)).toBe('scene');
  });
});

describeHouseModes('(I) The house map marks the rooms that open later', () => {
  it('opens the way the story leads, and no other room', async () => {
    const pack = await loadActiveSpanishTownPack();
    const doorTo = (from: string, to: string): string => {
      const door = pack.rooms[from]?.doorways.find((d) => d.targetRoomId === to);
      if (door === undefined) throw new Error(`no door from ${from} to ${to}`);
      return door.id;
    };
    const porchDoor = doorTo(ROOMS.front, ROOMS.living);

    // In the step's own room no other room is open: its door is knocked on, not walked through.
    expect([...familyHouseOpenRoomIds(pack, ROOMS.front, ROOMS.front, porchDoor)]).toEqual([
      ROOMS.front,
    ]);
    expect([...familyHouseOpenRoomIds(pack, ROOMS.living, ROOMS.living, null)]).toEqual([
      ROOMS.living,
    ]);
    // On the way to the step's room: every room on that way, and none off it.
    for (const stepRoom of HOUSE_ORDER.slice(1)) {
      const way = shortestFamilyHouseDoorPath(pack, ROOMS.front, stepRoom);
      expect(way[0]?.doorId).toBe(porchDoor);
      expect([...familyHouseOpenRoomIds(pack, ROOMS.front, stepRoom, porchDoor)].sort()).toEqual(
        [ROOMS.front, ...way.map((hop) => hop.nextRoomId)].sort(),
      );
    }
    // No door is open, or one this room does not have: only the room the learner is in.
    expect([...familyHouseOpenRoomIds(pack, ROOMS.living, ROOMS.kitchen, null)]).toEqual([
      ROOMS.living,
    ]);
    expect([...familyHouseOpenRoomIds(pack, ROOMS.living, ROOMS.kitchen, 'no_such_door')]).toEqual([
      ROOMS.living,
    ]);
  });

  /** What the room says when a pick is turned down. */
  const notices = (): string[] =>
    Array.from(document.querySelectorAll('.town-locked-notice')).map(
      (notice) => notice.textContent,
    );

  /** The porch at a step, on the house's own engine, with the house map open. */
  async function openMap(
    step: FamilyHouseStep,
    questNumber: number,
    fields: Readonly<Record<string, unknown>> = {},
  ) {
    const pack = await loadActiveSpanishTownPack();
    // The engine's own house reads an old-style save; the runner is given the save it writes itself.
    const save = innerHouse()
      ? makeKidTownSave({
          currentBuildingId: 'family_house',
          currentRoomId: ROOMS.front,
          worldFlags: {
            characterCreated: true,
            lifeStage: 'a1_kid',
            movedOut: false,
            a1Stage: 'a1_1',
            'quest.family_house': {
              questNumber,
              scriptState: { scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [], ...fields },
            },
          },
        })
      : await seedHouseSave({ pack, step, fields: toFields(fields) });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: innerHouse() });
    renderWithCoqui(env.services, <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />);
    await flush();
    // The learner stands where the story left them (the porch for a porch step).
    const hereLabel = resolveRoomLabel(pack, env.townEngine.state.currentRoomId ?? ROOMS.front, 'family_house');
    fireEvent.click(
      screen.getByRole('button', { name: TOWN_WORDING.housePlanToggleSemantic(hereLabel) }),
    );
    const map = screen.getByRole('dialog', { name: TOWN_WORDING.housePlanTitle });
    const tiles = within(map)
      .getAllByRole('listitem')
      .map((row) => within(row).getByRole('button'));
    expect(tiles.map((tile) => tile.getAttribute('data-room'))).toEqual(HOUSE_ORDER);
    return {
      pack,
      tiles,
      room: () => env.townEngine.state.currentRoomId,
      step: () => {
        if (innerHouse()) return env.townEngine.familyHouse?.step ?? null;
        const flag = env.townEngine.exportSave().worldFlags['quest.family_house'] as
          | { readonly scriptState?: { readonly step?: string } }
          | undefined;
        return flag?.scriptState?.step ?? null;
      },
    };
  }

  it('on the way to the kitchen: the way there is open, the three rooms off it have a lock', async () => {
    expect(FAMILY_HOUSE_GRAPH.q9EnterKitchen.room).toBe(ROOMS.kitchen);
    const m = await openMap('q9EnterKitchen', 9);
    if (!innerHouse()) {
      // The runner plays the house (the live app, issue #1890): the whole house is open while a
      // quest is on. No room has a lock, and a pick of a room off the story's way is walked to
      // while the story waits where it is.
      const here = m.room();
      const label = (roomId: string): string => resolveRoomLabel(m.pack, roomId, 'family_house');
      expect(m.tiles.map((tile) => tile.getAttribute('data-locked'))).toEqual(
        HOUSE_ORDER.map(() => 'false'),
      );
      expect(m.tiles.map((tile) => tile.getAttribute('aria-label'))).toEqual(
        HOUSE_ORDER.map((roomId) =>
          roomId === here ? `${label(roomId)}, current room` : `Walk to ${label(roomId)}`,
        ),
      );
      const patio = m.tiles[3];
      if (patio === undefined) throw new Error('no patio row');
      fireEvent.click(patio);
      await flush();
      expect(notices()).toEqual([]);
      expect(m.room()).toBe(ROOMS.patio);
      expect(m.step()).toBe('q9EnterKitchen');
      return;
    }
    expect(m.tiles.map((tile) => tile.getAttribute('data-locked'))).toEqual([
      'false',
      'false',
      'false',
      'true',
      'true',
      'true',
    ]);
    // The room the task is in keeps its own mark, and is never marked closed.
    expect(m.tiles.map((tile) => tile.getAttribute('data-target'))).toEqual([
      'false',
      'false',
      'true',
      'false',
      'false',
      'false',
    ]);
    const label = (roomId: string): string => resolveRoomLabel(m.pack, roomId, 'family_house');
    expect(m.tiles.map((tile) => tile.getAttribute('aria-label'))).toEqual([
      `${label(ROOMS.front)}, current room`,
      `Walk to ${label(ROOMS.living)}`,
      `Walk to ${label(ROOMS.kitchen)}`,
      ...HOUSE_ORDER.slice(3).map((roomId) => `${label(roomId)}, opens later`),
    ]);
    // The lock is the map's own icon, drawn for the eye only: the name says it to a reader.
    const iconPath = (tile: HTMLElement | undefined): string | null =>
      tile?.querySelector('.town-room-switcher__meta svg path')?.getAttribute('d') ?? null;
    const lock = iconPath(m.tiles[3]);
    expect(lock).not.toBeNull();
    expect(m.tiles.slice(3).map(iconPath)).toEqual([lock, lock, lock]);
    expect(iconPath(m.tiles[0])).not.toBe(lock);
    expect(iconPath(m.tiles[1])).toBeNull();
    expect(iconPath(m.tiles[2])).toBeNull();
    for (const tile of m.tiles.slice(3)) {
      expect(tile.querySelector('svg')?.getAttribute('aria-hidden')).toBe('true');
      // A closed room still answers a pick.
      expect(tile).toBeEnabled();
    }
    // Quieter, in the map's own colours.
    const locked = cssRule('.town-room-switcher__tile[data-locked="true"]');
    expect(locked).toMatch(/border-style: dashed/);
    expect(locked).toMatch(/color: var\(--noche-label\)/);

    const patio = m.tiles[3];
    if (patio === undefined) throw new Error('no patio row');
    fireEvent.click(patio);
    await waitFor(() => {
      expect(notices()).toEqual([TOWN_WORDING.roomOpensLaterHint(label(ROOMS.patio))]);
    });
    expect(m.room()).toBe(ROOMS.front);
  }, 60_000);

  it('a room marked open is one a pick walks to', async () => {
    const m = await openMap('q9EnterKitchen', 9);
    const kitchen = m.tiles[2];
    if (kitchen === undefined) throw new Error('no kitchen row');
    fireEvent.click(kitchen);
    await flush();
    expect(notices()).toEqual([]);
    expect(m.room()).toBe(ROOMS.kitchen);
    expect(m.step()).not.toBe('q9EnterKitchen');
  }, 60_000);

  it('while the step is in the room the learner is in, every other room has a lock', async () => {
    expect(FAMILY_HOUSE_GRAPH.q1TapDoor.room).toBe(ROOMS.front);
    const m = await openMap('q1TapDoor', 1);
    if (!innerHouse()) {
      // The runner plays the house: no lock, and the pick is walked to. It still does not stand in
      // for the knock on the door the step asks for: the step has not moved.
      expect(m.tiles.map((tile) => tile.getAttribute('data-locked'))).toEqual(
        HOUSE_ORDER.map(() => 'false'),
      );
      const living = m.tiles[1];
      if (living === undefined) throw new Error('no living room row');
      fireEvent.click(living);
      await flush();
      expect(notices()).toEqual([]);
      expect(m.room()).toBe(ROOMS.living);
      expect(m.step()).toBe('q1TapDoor');
      return;
    }
    expect(m.tiles.map((tile) => tile.getAttribute('data-locked'))).toEqual([
      'false',
      'true',
      'true',
      'true',
      'true',
      'true',
    ]);
    // And the mark is true: the nearest of them answers "opens later", and the learner stays.
    const living = m.tiles[1];
    if (living === undefined) throw new Error('no living room row');
    fireEvent.click(living);
    await waitFor(() => {
      expect(notices()).toHaveLength(1);
    });
    expect(m.room()).toBe(ROOMS.front);
    // The pick was not taken for a knock on the door the step asks for: the step has not moved.
    expect(m.step()).toBe('q1TapDoor');
  }, 60_000);

  it('with the quests done no room has a lock', async () => {
    const m = await openMap('q15Done', 15);
    expect(m.tiles.map((tile) => tile.getAttribute('data-locked'))).toEqual(
      HOUSE_ORDER.map(() => 'false'),
    );
    expect(m.tiles.filter((tile) => /opens later/.test(tile.getAttribute('aria-label') ?? ''))).toEqual(
      [],
    );
  }, 60_000);
});
