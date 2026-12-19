// @vitest-environment jsdom
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import {
  MOBILE_TOWN_STAGE_QUALITY,
  type TownEngine,
  type TownStageSnapshot,
  type TownStageTarget,
} from '@coqui/contracts';
import {
  AVATAR_RADIUS,
  getTownScene,
  layoutPointToWorld,
  pointBlocked,
  worldPointToLayout,
} from '@coqui/town-scenes';
import {
  createTownStageFactory,
  resolveGarmentColor,
  resolveHairColor,
  resolveSkinToneColor,
  type ThreeTownStageController,
  type ThreeTownStageRendererFactory,
} from '@coqui/town-stage';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import { CharacterCreatorScreen } from '../src/character-creator.tsx';
import { DEFAULT_KID_APPEARANCE, toStageAppearance } from '../src/creator-catalog.ts';
import { CREATOR_SWATCH_ROWS, creatorSwatchPaint } from '../src/creator-swatch-colors.ts';
import {
  familyHouseHeldHiddenStageIds,
  familyHouseStandPoint,
  FRONT_PORCH_STAND_SPOT_KEYS,
  FRONT_WINDOW_SPOT_KEY,
  windowTapTarget,
} from '../src/family-house-targets.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import { resolveBeatCaption, resolveBuildingLabel, resolveRoomLabel } from '../src/labels.ts';
import { ringTipKey, tipTextForStep } from '../src/quest-sheet.tsx';
import { orderHouseMapRooms } from '../src/room-switcher.tsx';
import { buildTownStageSnapshot, PLAYER_ACTOR_ID } from '../src/stage-snapshot.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { describeHouseModes, innerHouse } from './house-modes.ts';
import { seedHouseSave, toFields } from './house-bot.ts';

/**
 * Issue #1870, the second blind playtest. A player who had never seen the game played the porch
 * quests and on into the living room and the kitchen, and reported:
 *
 * - Mamá drawn inside a white porch column in almost every porch picture;
 * - the wrong glass leaving the table when the water was picked up;
 * - colour swatches whose names were not their colours ("Auburn" pink, "Indigo" sky blue), and a
 *   creator whose choices had a strip three rows tall to scroll in on a phone;
 * - an empty caption after a trip to the town map and back;
 * - a tip that kept saying "tap the ring" after the ring had been tapped, and a house map that
 *   listed the rooms by the alphabet of their ids.
 */

const FRONT = FAMILY_HOUSE_ROOMS.front;
const CSS = readFileSync(resolve(import.meta.dirname, '../src/town.css'), 'utf8');

/** The declarations of the first rule whose selector is exactly `selector`. */
function cssRule(selector: string): string {
  const start = CSS.indexOf(`\n${selector} {`);
  if (start < 0) throw new Error(`no rule for ${selector}`);
  return CSS.slice(start, CSS.indexOf('}', start));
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
) {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: innerHouse() });
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  const view = renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await flush();
  const stage = env.host.townStageFactory.creations[0]?.stage;
  if (stage === undefined) throw new Error('the room mounted no stage');
  return { pack, env, engine, stage, view, step: () => String(scriptOf(engine)['step']) };
}

// --- (A) Nobody stands behind a porch column ---------------------------------------------------

const VIEWPORTS = [
  { width: 393, height: 852 },
  { width: 1280, height: 800 },
] as const;

/**
 * Where the learner can be standing on the porch: where the room is entered, and every place a
 * quest sends them to before or while someone stands at one of the staged spots. The camera
 * follows the learner, so each is another angle on the columns.
 */
const LEARNER_PLACES: Readonly<Record<string, { readonly x: number; readonly z: number }>> = {
  'the street, where the room is entered': { x: 0, z: 2.68 },
  'the left street planter': { x: -2.65, z: 0.72 },
  'the right street planter': { x: 2.65, z: 0.72 },
  'the big plant': { x: -2.4, z: -0.58 },
  'the door': { x: 0, z: -1.16 },
  'the window': { x: -2.11, z: -1.12 },
  'the porch table (the juice)': { x: 1.56, z: -0.5 },
  'the porch table (the water)': { x: 1.78, z: -0.5 },
};

/**
 * The four porch columns as the stage builds them (`family-house/front.ts`): a 0.18 m square
 * shaft from the porch floor to the beam, on a 0.28 m plinth, at z 0.04.
 */
const COLUMN_XS = [-3.44, -0.92, 0.92, 3.44] as const;
const PORCH_FLOOR_Y = 0.16;
const COLUMN_BOXES: readonly THREE.Box3[] = COLUMN_XS.flatMap((x) => [
  new THREE.Box3(
    new THREE.Vector3(x - 0.09, PORCH_FLOOR_Y, 0.04 - 0.09),
    new THREE.Vector3(x + 0.09, 3.3, 0.04 + 0.09),
  ),
  new THREE.Box3(
    new THREE.Vector3(x - 0.14, PORCH_FLOOR_Y, 0.04 - 0.14),
    new THREE.Vector3(x + 0.14, PORCH_FLOOR_Y + 0.24, 0.04 + 0.14),
  ),
]);

const renderNothing: ThreeTownStageRendererFactory = (canvas) => ({
  domElement: canvas,
  shadowMap: { enabled: false },
  toneMapping: THREE.NoToneMapping,
  toneMappingExposure: 1,
  info: { render: { calls: 0, triangles: 0 }, memory: { geometries: 0, textures: 0 } },
  setPixelRatio() {},
  getPixelRatio: () => 1,
  setSize() {},
  getContext: () => ({ isContextLost: () => false }),
  render() {},
  dispose() {},
});

/** The real stage (camera, hit boxes, pick path) showing `snapshot`, drawing nothing. */
async function realStage(
  snapshot: TownStageSnapshot,
  width: number,
  height: number,
): Promise<ThreeTownStageController> {
  const stage = (await createTownStageFactory({
    createRenderer: renderNothing,
    sceneResolver: (id) => getTownScene(id),
  }).create(document.createElement('div'), {
    // Reduced motion: everyone is put where the snapshot says at once, with no walk to wait for.
    initial: { ...snapshot, reducedMotion: true },
    viewport: { width, height, devicePixelRatio: 1 },
    quality: MOBILE_TOWN_STAGE_QUALITY,
    assets: (id) => id,
  })) as ThreeTownStageController;
  await new Promise((done) => setTimeout(done, 30));
  return stage;
}

/**
 * How many of nine points on a standing person (three heights, at the middle and at each
 * shoulder) have a porch column between them and the camera.
 */
function pointsBehindAColumn(
  stage: ThreeTownStageController,
  person: { readonly x: number; readonly z: number },
): number {
  const camera = stage.getCameraState().position;
  const from = new THREE.Vector3(camera.x, camera.y, camera.z);
  let hidden = 0;
  for (const height of [0.45, 0.9, 1.35]) {
    for (const side of [-0.17, 0, 0.17]) {
      const to = new THREE.Vector3(person.x + side, PORCH_FLOOR_Y + height, person.z);
      const reach = from.distanceTo(to);
      const ray = new THREE.Ray(from, to.clone().sub(from).normalize());
      const blocked = COLUMN_BOXES.some((box) => {
        const hit = ray.intersectBox(box, new THREE.Vector3());
        return hit !== null && hit.distanceTo(from) < reach;
      });
      if (blocked) hidden += 1;
    }
  }
  return hidden;
}

/** The snapshot the room gives the stage at a step, built the way the room screen builds it. */
async function porchSnapshot(
  step: FamilyHouseStep,
  _questNumber: number,
  fields: Readonly<Record<string, unknown>>,
): Promise<TownStageSnapshot> {
  const pack = await loadActiveSpanishTownPack();
  const save = await seedHouseSave({ pack, step, fields: toFields(fields) });
  const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: innerHouse() });
  return buildTownStageSnapshot({
    pack,
    state: env.townEngine.state,
    worldFlags: env.townEngine.exportSave().worldFlags,
    playerAt: null,
    reducedMotion: true,
    familyHouse: env.townEngine.familyHouse,
  });
}

function withLearnerAt(
  base: TownStageSnapshot,
  learner: { readonly x: number; readonly z: number },
): TownStageSnapshot {
  const scene = getTownScene(FRONT);
  if (scene === null) throw new Error('no scene');
  return {
    ...base,
    actors: base.actors.map((actor) =>
      actor.id === PLAYER_ACTOR_ID
        ? { ...actor, position: worldPointToLayout(scene.floorSpace, learner) }
        : actor,
    ),
  };
}

function standWorld(key: string): { readonly x: number; readonly z: number } {
  const scene = getTownScene(FRONT);
  const layout = familyHouseStandPoint(FRONT, key);
  if (scene === null || layout === null) throw new Error(`${key} has no standing place`);
  return layoutPointToWorld(scene.floorSpace, layout);
}

/** Each staged porch moment: who stands where, and what the learner must be able to tap. */
const PORCH_MOMENTS = [
  {
    name: 'Quest 1, "knock on the door": Mamá by the door',
    step: 'q1TapDoor',
    quest: 1,
    fields: {},
    people: { mama: 'mama_door_m1' },
    things: [{ kind: 'doorway', id: 'door_to_living' }],
  },
  {
    name: 'Quest 1, "say hello to Abuela": Mamá by the window, Abuela at it',
    step: 'q1MeetAbuela',
    quest: 1,
    fields: { abuelaAt: 'at_window', porchShutters: 'open' },
    people: { mama: 'mama_window_mw', abuela: 'abuela_window_a1' },
    // Abuela stands in the window: the two are drawn in the same place, and a tap there is read
    // as her while the step asks for her (`test/porch-greeting-picks.test.tsx`).
    things: [],
  },
  {
    name: 'Quest 3, "get the water": Mamá by the table, Abuela out on the porch',
    step: 'q3PickWater1',
    quest: 3,
    fields: { abuelaAt: 'porch' },
    people: { mama: 'mama_table_m2', abuela: 'abuela_door_a2' },
    things: [
      { kind: 'item', id: 'ta_fh_front_table' },
      { kind: 'item', id: 'ta_fh_front_water' },
      { kind: 'item', id: 'ta_fh_front_juice' },
    ],
  },
  {
    name: 'Quest 8, "say hello to Papi": Mamá by the door, Papi at the window',
    step: 'q8GreetPapi',
    quest: 8,
    fields: { papaAt: 'at_window' },
    people: { mama: 'mama_door_m1', papa: 'abuela_window_a1' },
    things: [{ kind: 'doorway', id: 'door_to_living' }],
  },
] as const satisfies readonly {
  readonly name: string;
  readonly step: FamilyHouseStep;
  readonly quest: number;
  readonly fields: Readonly<Record<string, unknown>>;
  readonly people: Readonly<Record<string, string>>;
  readonly things: readonly TownStageTarget[];
}[];

describe('(A) Nobody on the porch stands behind a column', () => {
  it('every staged place is on the walkable floor, apart from the others and off the learner’s way', () => {
    const scene = getTownScene(FRONT);
    if (scene === null) throw new Error('no scene');
    const sentTo = [
      ...scene.doorways.map((door) => door.walkTo),
      ...scene.props.flatMap((prop) => (prop.walkTo !== null ? [prop.walkTo] : [])),
    ];
    for (const key of FRONT_PORCH_STAND_SPOT_KEYS) {
      const at = standWorld(key);
      if (key === FRONT_WINDOW_SPOT_KEY) {
        // The window place is the alcove inside the house (issue #1890): behind the wall, where
        // nobody walks, and where the scene itself puts whoever looks out of the window.
        const alcove = scene.npcs.find((npc) => npc.npcId === 'abuela')?.position;
        if (alcove === undefined) throw new Error('the scene has no window alcove');
        expect(Math.hypot(at.x - alcove.x, at.z - alcove.z)).toBeLessThan(0.02);
        expect(at.z).toBeLessThan(scene.walkBounds.minZ);
        continue;
      }
      expect(
        pointBlocked(at.x, at.z, scene.walkBounds, scene.obstacles, AVATAR_RADIUS),
        `${key} is blocked`,
      ).toBe(false);
      for (const point of sentTo) {
        expect(
          Math.hypot(point.x - at.x, point.z - at.z),
          `${key} and a place the learner walks to`,
        ).toBeGreaterThanOrEqual(0.6);
      }
    }
    // Mamá's three places keep clear of Abuela's and Papi's two.
    for (const mamaKey of ['mama_door_m1', 'mama_window_mw', 'mama_table_m2']) {
      const mama = standWorld(mamaKey);
      for (const otherKey of ['abuela_window_a1', 'abuela_door_a2']) {
        const other = standWorld(otherKey);
        expect(
          Math.hypot(mama.x - other.x, mama.z - other.z),
          `${mamaKey} and ${otherKey}`,
        ).toBeGreaterThanOrEqual(0.6);
      }
    }
    // By the door and by the window she is in the middle bay, well inside the two inner columns:
    // right of the door, and left of it (the window's side).
    for (const mamaKey of ['mama_door_m1', 'mama_window_mw']) {
      expect(Math.abs(standWorld(mamaKey).x), `${mamaKey} is inside the middle bay`).toBeLessThanOrEqual(0.5);
    }
    expect(standWorld('mama_door_m1').x).toBeGreaterThan(0);
    expect(standWorld('mama_window_mw').x).toBeLessThan(0);
    // By the table she is in the table's own bay, between the right inner column and the end
    // one, so a drink is handed to her with no column in front of it (issue #1890).
    const table = standWorld('mama_table_m2');
    expect(table.x).toBeGreaterThan(0.92 + 0.5);
    expect(table.x).toBeLessThan(3.44 - 0.4);
    // Abuela's place on the porch is in the window's bay, the same way.
    const abuela = standWorld('abuela_door_a2');
    expect(abuela.x).toBeLessThan(-0.92 - 0.5);
    expect(abuela.x).toBeGreaterThan(-3.44 + 0.4);
  });

  for (const moment of PORCH_MOMENTS) {
    it(
      `${moment.name}: all seen and tapped, from wherever the learner stands, on a phone and a desktop`,
      async () => {
        const scene = getTownScene(FRONT);
        if (scene === null) throw new Error('no scene');
        const base = await porchSnapshot(moment.step, moment.quest, moment.fields);
        // The room put each person on the place this test names for them.
        for (const [npcId, key] of Object.entries(moment.people)) {
          const view = base.actors.find((actor) => actor.id === npcId);
          if (view === undefined) throw new Error(`${npcId} is not on the porch`);
          const at = layoutPointToWorld(scene.floorSpace, view.position);
          const authored = standWorld(key);
          expect(Math.hypot(at.x - authored.x, at.z - authored.z), `${npcId} at ${key}`).toBeLessThan(0.02);
        }

        for (const [place, learner] of Object.entries(LEARNER_PLACES)) {
          for (const viewport of VIEWPORTS) {
            const label = `${String(viewport.width)}x${String(viewport.height)}, learner at ${place}`;
            const stage = await realStage(withLearnerAt(base, learner), viewport.width, viewport.height);
            for (const [npcId, key] of Object.entries(moment.people)) {
              expect(
                pointsBehindAColumn(stage, standWorld(key)),
                `${label}: ${npcId} behind a porch column`,
              ).toBe(0);
              const at = stage.projectTargetToScreen({ kind: 'actor', id: npcId });
              if (at === null) throw new Error(`${label}: the stage does not draw ${npcId}`);
              expect(at.visible, `${label}: ${npcId} is on screen`).toBe(true);
              expect(at.x).toBeGreaterThan(8);
              expect(at.x).toBeLessThan(viewport.width - 8);
              for (const dx of [-5, 0, 5]) {
                // Someone in the window is drawn where the window is: the room reads a tap there
                // as the one the step asks for.
                const raw = stage.pickTargetAtScreenPos(at.x + dx, at.y);
                expect(
                  raw === null ? null : (windowTapTarget(base, raw) ?? raw),
                  `${label}: a tap on ${npcId}`,
                ).toEqual({ kind: 'actor', id: npcId });
              }
            }
            for (const thing of moment.things) {
              // Standing at the table the learner's own body is in front of what is on it: that
              // is the learner's doing, not a standing place's, so it is not looked at from there.
              if (thing.kind === 'item' && place.startsWith('the porch table')) {
                continue;
              }
              const at = stage.projectTargetToScreen(thing);
              if (at === null) throw new Error(`${label}: the stage does not draw ${thing.id}`);
              // Standing at the door, the learner's own head is just under the door's middle.
              const y = thing.kind === 'doorway' && place === 'the door' ? at.y - 10 : at.y;
              expect(stage.pickTargetAtScreenPos(at.x, y), `${label}: a tap on ${thing.id}`).toEqual(thing);
            }
            stage.dispose();
          }
        }
      },
      90_000,
    );
  }

  it('the places Mamá stood before were behind the inner columns', async () => {
    const base = await porchSnapshot('q1TapDoor', 1, {});
    const before = { door: { x: 0.8, z: -1.2 }, window: { x: -0.8, z: -0.95 }, table: { x: 0.85, z: -0.8 } };
    for (const [name, at] of Object.entries(before)) {
      let hidden = 0;
      for (const learner of Object.values(LEARNER_PLACES)) {
        for (const viewport of VIEWPORTS) {
          const stage = await realStage(withLearnerAt(base, learner), viewport.width, viewport.height);
          hidden += pointsBehindAColumn(stage, at);
          stage.dispose();
        }
      }
      expect(hidden, `the old ${name} place was behind a column`).toBeGreaterThan(0);
    }
  }, 60_000);
});

// --- (B) The glass in the hand is the glass that leaves the table ------------------------------

describeHouseModes('(B) A held drink hides its own glass on the table, never the other one', () => {
  const WATER_IDS = ['ta_fh_front_water', 'porch_table_water', 'front_water'];
  const JUICE_IDS = ['ta_fh_front_juice', 'porch_table_juice', 'front_juice'];

  it('maps what the house calls the held drink to every stage id of its table glass', () => {
    const water = familyHouseHeldHiddenStageIds(FRONT, 'porch_water_glass_full', 'porch');
    expect([...water]).toEqual(expect.arrayContaining(['porch_water_glass_full', ...WATER_IDS]));
    for (const id of JUICE_IDS) expect(water.has(id), `water hides ${id}`).toBe(false);

    const juice = familyHouseHeldHiddenStageIds(FRONT, 'porch_juice_glass_full', 'porch');
    expect([...juice]).toEqual(expect.arrayContaining(['porch_juice_glass_full', ...JUICE_IDS]));
    for (const id of WATER_IDS) expect(juice.has(id), `juice hides ${id}`).toBe(false);
    // Which empty glass the save says is held matters for nothing but the empty glass.
    expect(familyHouseHeldHiddenStageIds(FRONT, 'porch_water_glass_full', 'living')).toEqual(water);
    expect(familyHouseHeldHiddenStageIds(FRONT, 'porch_juice_glass_full', 'living')).toEqual(juice);

    // Nothing held hides nothing; anything else held hides only itself.
    expect(familyHouseHeldHiddenStageIds(FRONT, null, 'porch').size).toBe(0);
    expect(familyHouseHeldHiddenStageIds(FRONT, undefined, 'porch').size).toBe(0);
    expect([...familyHouseHeldHiddenStageIds(FRONT, 'some_other_thing', 'porch')]).toEqual([
      'some_other_thing',
    ]);
    // The empty glass of Quest 7 is the porch's own glass: in the hand, it is not also still
    // drawn where it was picked up. The living room's empty glass is another one.
    const empty = familyHouseHeldHiddenStageIds(FRONT, 'item_drinking_glass', 'porch');
    expect([...empty]).toEqual(
      expect.arrayContaining(['item_drinking_glass', 'ta_fh_front_drinking_glass', 'porch_chair_empty_glass']),
    );
    for (const id of [...WATER_IDS, ...JUICE_IDS]) expect(empty.has(id), `empty glass hides ${id}`).toBe(false);
    expect([
      ...familyHouseHeldHiddenStageIds(FAMILY_HOUSE_ROOMS.living, 'item_drinking_glass', 'living'),
    ]).toEqual(['item_drinking_glass']);
    // Papi's glass from the living room (Quest 11), carried out to the porch, hides nothing
    // there: not the porch's glass, and not the name the two share in the hand, which the
    // porch's glass answers to.
    expect(familyHouseHeldHiddenStageIds(FRONT, 'item_drinking_glass', 'living').size).toBe(0);
  });

  for (const held of [
    { itemId: 'item_water', propId: 'porch_water_glass_full', liquid: 'water', gone: 'ta_fh_front_water', stays: 'ta_fh_front_juice' },
    { itemId: 'item_juice', propId: 'porch_juice_glass_full', liquid: 'juice', gone: 'ta_fh_front_juice', stays: 'ta_fh_front_water' },
  ] as const) {
    it(`holding the ${held.liquid}: the room tells the stage ${held.gone} is hidden and ${held.stays} is not`, async () => {
      const m = await mountHouse(held.liquid === 'water' ? 'q3GiveAbuela1' : 'q4GiveAbuela', held.liquid === 'water' ? 3 : 4, {
        abuelaAt: 'porch',
        heldItemId: held.itemId,
        heldPropId: held.propId,
        heldLiquidId: held.liquid,
        heldCanDrink: false,
      });
      expect(scriptOf(m.engine)['heldPropId']).toBe(held.propId);
      const state = (id: string) => m.stage.snapshot.items.find((item) => item.id === id)?.state;
      expect(state(held.gone)).toBe('hidden');
      expect(state(held.stays)).toBeDefined();
      expect(state(held.stays)).not.toBe('hidden');
    }, 60_000);
  }

  it('with nothing in the hand both glasses are on the table', async () => {
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    const state = (id: string) => m.stage.snapshot.items.find((item) => item.id === id)?.state;
    expect(state('ta_fh_front_water')).toBe('highlighted');
    expect(state('ta_fh_front_juice')).toBe('normal');
  }, 60_000);
});

// --- (C) A swatch is the colour it is called, and the colour the character gets ----------------

/** What a colour word in a swatch label promises, as hue (degrees), saturation and lightness. */
const COLOUR_WORDS: readonly {
  readonly word: RegExp;
  readonly holds: (hsl: { readonly h: number; readonly s: number; readonly l: number }) => boolean;
}[] = [
  { word: /\blight skin\b/i, holds: ({ h, l }) => h > 20 && h < 50 && l > 0.8 },
  { word: /\bwarm skin\b/i, holds: ({ h, l }) => h > 20 && h < 50 && l > 0.68 && l <= 0.8 },
  { word: /\btan skin\b/i, holds: ({ h, l }) => h > 20 && h < 50 && l > 0.5 && l <= 0.68 },
  { word: /\bbrown skin\b/i, holds: ({ h, l }) => h > 20 && h < 50 && l > 0.25 && l <= 0.5 },
  { word: /\bdeep skin\b/i, holds: ({ h, l }) => h > 20 && h < 50 && l <= 0.25 },
  { word: /\bblack\b/i, holds: ({ s, l }) => l < 0.1 && s < 0.15 },
  { word: /\bdark brown\b/i, holds: ({ h, l }) => h > 15 && h < 50 && l >= 0.08 && l < 0.2 },
  { word: /\bgolden brown\b/i, holds: ({ h, s, l }) => h > 30 && h < 50 && s > 0.5 && l > 0.25 && l < 0.5 },
  { word: /^brown\b/i, holds: ({ h, s, l }) => h > 15 && h < 50 && s < 0.5 && l >= 0.2 && l < 0.45 },
  { word: /\bblonde\b/i, holds: ({ h, l }) => h > 25 && h < 55 && l > 0.65 },
  { word: /\bteal\b/i, holds: ({ h, s }) => h > 165 && h < 195 && s > 0.3 },
  { word: /\bpink\b/i, holds: ({ h, l }) => h > 300 && h < 345 && l > 0.55 },
  { word: /\bwarm sand\b/i, holds: ({ h, l }) => h > 25 && h < 50 && l > 0.65 },
  { word: /\blight blue\b/i, holds: ({ h, l }) => h > 195 && h < 235 && l > 0.6 },
  { word: /\bsage green\b/i, holds: ({ h, s, l }) => h > 80 && h < 150 && s < 0.35 && l > 0.5 },
  { word: /\bnavy\b/i, holds: ({ h, l }) => h > 195 && h < 250 && l < 0.3 },
  { word: /\bcharcoal\b/i, holds: ({ s, l }) => s < 0.15 && l > 0.2 && l < 0.45 },
  { word: /\bkhaki\b/i, holds: ({ h, s, l }) => h > 25 && h < 60 && s < 0.45 && l > 0.5 && l < 0.75 },
  { word: /\bplum\b/i, holds: ({ h, l }) => h > 290 && h < 345 && l > 0.25 && l < 0.55 },
  { word: /\bmoss green\b/i, holds: ({ h, s, l }) => h > 80 && h < 160 && s < 0.4 && l > 0.25 && l <= 0.5 },
];

function hslOf(css: string): { readonly h: number; readonly s: number; readonly l: number } {
  const hsl = { h: 0, s: 0, l: 0 };
  new THREE.Color(css).getHSL(hsl, THREE.SRGBColorSpace);
  return { h: hsl.h * 360, s: hsl.s, l: hsl.l };
}

/** The colour the stage gives the character for a pick, as the creator must show it. */
function stageColour(kind: string, id: string): string {
  const look = toStageAppearance({ ...DEFAULT_KID_APPEARANCE, skinToneId: id, hairColorId: id });
  const colour =
    kind === 'skin'
      ? resolveSkinToneColor(look.skinToneId)
      : kind === 'hair'
        ? resolveHairColor(look.hairColorId)
        : resolveGarmentColor(id);
  return `#${colour.getHexString()}`;
}

describe('(C) Creator swatches', () => {
  it('every swatch is filled with the colour the stage gives the character, and is named for it', () => {
    let checked = 0;
    for (const row of CREATOR_SWATCH_ROWS) {
      for (const swatch of row.options) {
        const paint = creatorSwatchPaint(row.kind, swatch.id);
        expect(paint.color, `${swatch.id} is the stage's colour`).toBe(stageColour(row.kind, swatch.id));
        const promise = COLOUR_WORDS.find((entry) => entry.word.test(swatch.label));
        if (promise === undefined) throw new Error(`"${swatch.label}" names no colour this test knows`);
        expect(
          promise.holds(hslOf(paint.color)),
          `"${swatch.label}" is ${paint.color} (${JSON.stringify(hslOf(paint.color))})`,
        ).toBe(true);
        checked += 1;
      }
    }
    expect(checked).toBe(20);
    // No two swatches of a row share a name or a colour.
    for (const row of CREATOR_SWATCH_ROWS) {
      expect(new Set(row.options.map((option) => option.label)).size).toBe(row.options.length);
      expect(
        new Set(row.options.map((option) => creatorSwatchPaint(row.kind, option.id).color)).size,
      ).toBe(row.options.length);
    }
  });

  it('the names the playtest caught are gone, and the stylesheet holds no swatch colour of its own', () => {
    const labels = CREATOR_SWATCH_ROWS.flatMap((row) => row.options.map((option) => option.label));
    for (const gone of [/auburn/i, /indigo/i, /^sage top$/i, /plum rose/i, /olive/i]) {
      expect(labels.some((label) => gone.test(label)), String(gone)).toBe(false);
    }
    // The colours used to be a second list here, and it had drifted from the character.
    expect(CSS).not.toMatch(/\.town-swatch--/);
    expect(cssRule('.town-swatch[data-tone="dark"]')).toMatch(/color: var\(--noche-text\)/);
  });

  it('draws each swatch in its colour, as a radio group with one tab stop and arrow keys', async () => {
    const picked: string[] = [];
    const pack = await loadActiveSpanishTownPack();
    renderWithCoqui(
      createTownTestEnv({ pack, withFamilyHouse: true }).services,
      <CharacterCreatorScreen
        mode="firstCreator"
        learnerLevel="a1"
        initialAppearance={DEFAULT_KID_APPEARANCE}
        onConfirm={(appearance) => {
          picked.push(appearance.primaryColorId, appearance.hairColorId);
        }}
      />,
    );
    const rows = screen.getAllByRole('radiogroup');
    expect(rows.map((row) => row.getAttribute('aria-label'))).toEqual([
      TOWN_WORDING.skinToneLabel,
      TOWN_WORDING.hairColorLabel,
      TOWN_WORDING.topColorLabel,
      TOWN_WORDING.bottomColorLabel,
    ]);
    for (const [index, row] of CREATOR_SWATCH_ROWS.entries()) {
      const group = rows[index];
      if (group === undefined) throw new Error('a swatch row is missing');
      const radios = within(group).getAllByRole('radio');
      expect(radios.map((radio) => radio.getAttribute('aria-label'))).toEqual(
        row.options.map((option) => option.label),
      );
      for (const [at, radio] of radios.entries()) {
        const option = row.options[at];
        if (option === undefined) throw new Error('a swatch is missing');
        const paint = creatorSwatchPaint(row.kind, option.id);
        expect(radio.tagName).toBe('BUTTON');
        expect(new THREE.Color(radio.style.backgroundColor).getHexString()).toBe(paint.color.slice(1));
        expect(radio.getAttribute('data-tone')).toBe(paint.tone);
      }
      // One ticked, and it is the row's only stop for the Tab key.
      expect(radios.filter((radio) => radio.getAttribute('aria-checked') === 'true')).toHaveLength(1);
      expect(radios.filter((radio) => radio.tabIndex === 0)).toHaveLength(1);
      expect(radios.find((radio) => radio.tabIndex === 0)?.getAttribute('aria-checked')).toBe('true');
    }

    // The arrow keys move the pick along the row, round the end, and take the focus with it.
    const tops = within(screen.getByRole('radiogroup', { name: TOWN_WORDING.topColorLabel }));
    const sand = tops.getByRole('radio', { name: 'Warm sand top' });
    expect(sand.getAttribute('aria-checked')).toBe('true');
    fireEvent.keyDown(sand, { key: 'ArrowRight' });
    const blue = tops.getByRole('radio', { name: 'Light blue top' });
    expect(blue.getAttribute('aria-checked')).toBe('true');
    expect(blue.tabIndex).toBe(0);
    expect(document.activeElement).toBe(blue);
    fireEvent.keyDown(blue, { key: 'ArrowLeft' });
    fireEvent.keyDown(tops.getByRole('radio', { name: 'Warm sand top' }), { key: 'ArrowLeft' });
    fireEvent.keyDown(tops.getByRole('radio', { name: 'Pink top' }), { key: 'ArrowLeft' });
    fireEvent.keyDown(tops.getByRole('radio', { name: 'Teal top' }), { key: 'ArrowLeft' });
    expect(tops.getByRole('radio', { name: 'Sage green top' }).getAttribute('aria-checked')).toBe('true');

    // A tap still picks, and Start saves the picks by their ids.
    fireEvent.click(screen.getByRole('radio', { name: 'Golden brown hair' }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));
    expect(picked).toEqual(['shirt_sage', 'hair_auburn']);
  });

  it('on a phone the choices get the room: a shorter preview, and the last row ends clear of Start', () => {
    const preview = cssRule('.town-creator-preview');
    expect(preview).toMatch(/block-size: clamp\(168px, 26vh, 340px\)/);
    const options = cssRule('.town-creator-options');
    expect(options).toMatch(/overflow-y: auto/);
    // More than the fade's depth under the last row, so it stops above the fade and above Start.
    expect(options).toMatch(/padding: 4px 4px 56px/);
    expect(options).toMatch(/scroll-padding-block: 8px 56px/);
    // The list says it goes on: a quiet scroll bar where one is drawn, and a fade to the ground
    // at the box's foot, deep enough to lie over a cut-off row.
    expect(options).toMatch(/scrollbar-color: var\(--noche-line\) transparent/);
    const fade = cssRule('.town-creator-options::after');
    expect(fade).toMatch(/position: sticky/);
    expect(fade).toMatch(/block-size: 40px/);
    expect(fade).toMatch(/margin-block: -16px -40px/);
    expect(fade).toMatch(/linear-gradient\(to bottom, transparent, var\(--noche-ground\) 85%\)/);
    expect(fade).toMatch(/inset-block-end: -56px/);
    expect(fade).toMatch(/pointer-events: none/);
  });
});

// --- (D) Back from the town map, the task is still on screen -----------------------------------

describeHouseModes('(D) The quest line and tip survive a trip to the town map', () => {
  it('coming back to the porch mid-quest shows the step’s line again, and its tip', async () => {
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    const line = resolveBeatCaption(m.pack, 'q03_1_u2', 'male');
    if (line === null) throw new Error('the pack has no line for q03_1_u2');

    const captionText = (): string =>
      (screen.queryByTestId('town-caption-card')?.textContent ?? '').replace(/\s+/g, ' ').trim();
    const squeezed = (text: string): string => text.replace(/\s+/g, '');
    // The task line was said before this visit: nothing plays, and the line is on screen to read.
    expect(squeezed(captionText())).toContain(squeezed(line.text));
    expect(screen.getByTestId('town-first-quest-tip')).toHaveTextContent(TOWN_WORDING.ringTip);
    const playsBefore = m.env.host.clipPlayer.calls.filter((call) => call.kind === 'play').length;

    // Out by the street (a tap that lands on the way out), and the town map opens.
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'exit_to_town_map' }, { x: 0.5, y: 0.95 });
    });
    await flush();
    expect(screen.getByRole('heading', { name: TOWN_WORDING.townMapButton })).toBeInTheDocument();
    expect(screen.queryByTestId('town-caption-card')).toBeNull();

    // Back in: the same step, its line and its tip, and the quest did not move.
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.backToRoomButton }));
    await flush();
    expect(m.step()).toBe('q3PickWater1');
    expect(squeezed(captionText())).toContain(squeezed(line.text));
    expect(screen.getByTestId('town-first-quest-tip')).toHaveTextContent(TOWN_WORDING.ringTip);
    // It is a line to read, not said again by itself; the replay button says it on request.
    expect(m.env.host.clipPlayer.calls.filter((call) => call.kind === 'play')).toHaveLength(playsBefore);
    if (line.clipId !== null) {
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.replayLineSemantic }));
      await flush();
      expect(m.env.host.clipPlayer.calls.at(-1)).toMatchObject({ kind: 'play', clipId: line.clipId });
    }
  }, 60_000);

  it('coming back by the map’s own card for the house does the same', async () => {
    const m = await mountHouse('q2OpenDoor', 2, { abuelaAt: 'at_window', porchShutters: 'open' });
    const line = resolveBeatCaption(m.pack, 'q02_2_u1', 'male');
    if (line === null) throw new Error('the pack has no line for q02_2_u1');
    const squeezed = (): string =>
      (screen.queryByTestId('town-caption-card')?.textContent ?? '').replace(/\s+/g, '');
    expect(squeezed()).toContain(line.text.replace(/\s+/g, ''));

    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'exit_to_town_map' }, { x: 0.5, y: 0.95 });
    });
    await flush();
    const house = m.pack.layout.buildings.find((building) => building.id === 'family_house');
    if (house === undefined) throw new Error('the pack has no family house');
    const label = resolveBuildingLabel(house, m.pack);
    const card = screen
      .getAllByRole('listitem')
      .find((item) => (item.getAttribute('aria-label') ?? '').includes(label));
    if (card === undefined) throw new Error('the map has no card for the house');
    fireEvent.click(card);
    await flush();
    expect(m.step()).toBe('q2OpenDoor');
    expect(squeezed()).toContain(line.text.replace(/\s+/g, ''));
  }, 60_000);

  it('before the story’s first tap nothing is put on the caption, so "tap Mamá" still leads', async () => {
    const m = await mountHouse('q0SayMami', 0);
    expect(m.step()).toBe('q0SayMami');
    expect(screen.queryByTestId('town-caption-card')).toBeNull();
    expect(screen.getByTestId('town-first-quest-tip')).toHaveAttribute('data-tip', 'q0SayMami');
  }, 60_000);
});

// --- (E) The ring tip, and the house map ------------------------------------------------------

describeHouseModes('(E) The ring tip goes once the tasks are opened', () => {
  it('only the step with the ring tip has a ring tip key', () => {
    expect(ringTipKey('q3PickWater1')).toBe('q3PickWater1');
    expect(tipTextForStep('q3PickWater1', 'Mami')).toBe(TOWN_WORDING.ringTip);
    expect(TOWN_WORDING.instructions).toContain(TOWN_WORDING.ringTip);
    for (const step of ['q0SayMami', 'q1TapDoor', 'q2HowAreYou', 'q6DrinkWater', 'q15SleepBed']) {
      expect(ringTipKey(step), step).toBeNull();
    }
  });

  it('tapping the ring opens the tasks and closes the tip that asked for it, for good', async () => {
    const m = await mountHouse('q3PickWater1', 3, { abuelaAt: 'porch' });
    expect(screen.getByTestId('town-first-quest-tip')).toHaveTextContent(TOWN_WORDING.ringTip);

    fireEvent.click(screen.getByRole('button', { name: /^Goal: / }));
    await flush();
    const sheet = screen.getByRole('dialog', { name: TOWN_WORDING.questSheetTitle });
    expect(screen.queryByTestId('town-first-quest-tip')).toBeNull();
    // Tips as a whole stay on: only this one is done with.
    expect(within(sheet).getByRole('switch', { name: TOWN_WORDING.tipsWhilePlaying })).toBeChecked();

    fireEvent.click(within(sheet).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    await flush();
    expect(screen.queryByTestId('town-first-quest-tip')).toBeNull();

    // It stays closed after the room is left and come back to.
    act(() => {
      m.stage.emitTap({ kind: 'doorway', id: 'exit_to_town_map' }, { x: 0.5, y: 0.95 });
    });
    await flush();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.backToRoomButton }));
    await flush();
    expect(m.step()).toBe('q3PickWater1');
    expect(screen.queryByTestId('town-first-quest-tip')).toBeNull();
  }, 60_000);

  it('opening the tasks leaves another step’s tip alone', async () => {
    await mountHouse('q1TapDoor', 1);
    const tip = screen.getByTestId('town-first-quest-tip');
    expect(tip).toHaveAttribute('data-tip', 'q1TapDoor');
    fireEvent.click(screen.getByRole('button', { name: /^Goal: / }));
    await flush();
    fireEvent.click(
      within(screen.getByRole('dialog', { name: TOWN_WORDING.questSheetTitle })).getByRole('button', {
        name: TOWN_WORDING.closeLabel,
      }),
    );
    await flush();
    expect(screen.getByTestId('town-first-quest-tip')).toHaveAttribute('data-tip', 'q1TapDoor');
  }, 60_000);
});

describeHouseModes('(E) The house map lists the rooms in the order of the house', () => {
  const HOUSE_ORDER = [
    FAMILY_HOUSE_ROOMS.front,
    FAMILY_HOUSE_ROOMS.living,
    FAMILY_HOUSE_ROOMS.kitchen,
    FAMILY_HOUSE_ROOMS.patio,
    FAMILY_HOUSE_ROOMS.bathroom,
    FAMILY_HOUSE_ROOMS.bedroom,
  ];

  it('orders by the walk through the house, not by the alphabet of the ids', async () => {
    const pack = await loadActiveSpanishTownPack();
    const rooms = Object.values(pack.rooms).filter((room) => room.buildingId === 'family_house');
    expect(orderHouseMapRooms(rooms).map((room) => room.id)).toEqual(HOUSE_ORDER);
    expect(orderHouseMapRooms([...rooms].reverse()).map((room) => room.id)).toEqual(HOUSE_ORDER);
    // The alphabet puts the bathroom and the bedroom first.
    expect([...HOUSE_ORDER].sort()).not.toEqual(HOUSE_ORDER);
    // Rooms the order does not know come after, the building's way in first.
    const other = (id: string) => ({ ...rooms[0], id }) as (typeof rooms)[number];
    expect(
      orderHouseMapRooms([other('zz_back'), other('aa_side'), other('mm_entry'), ...rooms], 'mm_entry')
        .map((room) => room.id)
        .slice(6),
    ).toEqual(['mm_entry', 'aa_side', 'zz_back']);
  });

  it('shows six real buttons in a real list, in that order, with the room you are in marked', async () => {
    const m = await mountHouse('q1TapDoor', 1);
    const frontLabel = resolveRoomLabel(m.pack, FRONT, 'family_house');
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.housePlanToggleSemantic(frontLabel) }));
    const map = screen.getByRole('dialog', { name: TOWN_WORDING.housePlanTitle });
    const list = within(map).getByRole('list');
    expect(list.tagName).toBe('UL');
    const rows = within(list).getAllByRole('listitem');
    expect(rows).toHaveLength(6);
    const buttons = rows.map((row) => {
      expect(row.tagName).toBe('LI');
      // The row is a list item; what is pressed is a button inside it, announced as a button.
      const button = within(row).getByRole('button');
      expect(button.getAttribute('role')).toBeNull();
      return button;
    });
    expect(buttons.map((button) => button.getAttribute('data-room'))).toEqual(HOUSE_ORDER);
    expect(buttons.map((button) => button.getAttribute('aria-label'))).toEqual(
      HOUSE_ORDER.map((roomId) =>
        TOWN_WORDING.housePlanRoomSemantic(resolveRoomLabel(m.pack, roomId, 'family_house'), {
          isCurrent: roomId === FRONT,
          // The whole house is open while a quest is on (issue #1890): no row says "opens later".
          isLocked: false,
        }),
      ),
    );
    expect(buttons.map((button) => button.getAttribute('aria-current'))).toEqual([
      'location',
      null,
      null,
      null,
      null,
      null,
    ]);
    const kitchen = buttons[2];
    if (kitchen === undefined) throw new Error('no kitchen row');
    fireEvent.click(kitchen);
    if (innerHouse()) {
      // This engine plays a house of its own and will not let the learner through: a pick it
      // turns down still answers. The learner is told, and stays put.
      await waitFor(() => {
        expect(document.querySelector('.town-locked-notice')).toHaveTextContent(
          TOWN_WORDING.roomOpensLaterHint(resolveRoomLabel(m.pack, FAMILY_HOUSE_ROOMS.kitchen, 'family_house')),
        );
      });
      expect(document.querySelector('.town-locked-notice')).toHaveAttribute('role', 'status');
      expect(m.env.townEngine.state.currentRoomId).toBe(FRONT);
    } else {
      // The runner plays the house (the live app): the learner walks to the kitchen.
      await waitFor(() => {
        expect(m.env.townEngine.state.currentRoomId).toBe(FAMILY_HOUSE_ROOMS.kitchen);
      });
      expect(document.querySelector('.town-locked-notice')).toBeNull();
    }
    // And the pick did not stand in for the knock this step asks for.
    expect(m.step()).toBe('q1TapDoor');
  }, 60_000);
});
