import { describe, expect, test } from 'vitest';
import {
  MOBILE_TOWN_STAGE_QUALITY,
  isTownPropStateName,
  TOWN_STAGE_ACTOR_MOODS,
  TOWN_STAGE_ANIMATIONS,
  TOWN_STAGE_TURN_STYLES,
  TOWN_STAGE_CONTRACT_VERSION,
  TOWN_STAGE_ERROR_CODES,
  TOWN_STAGE_REJECT_REASONS,
  makeCharacterAppearance,
  type TownStageActorView,
  type TownStageApertureView,
  type TownStageCommand,
  townStagePixelRatio,
  type TownStageSafeInsets,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
  validateTownStageSafeInsets,
  validateTownStageSnapshot,
} from '../src/index';

const player: TownStageActorView = {
  id: 'me',
  kind: 'player',
  position: { x: 1, y: 2 },
  heading: 0,
  animation: 'idle',
  appearance: makeCharacterAppearance({
    bodyId: 'body_1',
    skinToneId: 'skin_1',
    hairId: 'hair_1',
    hairColorId: 'hair_brown',
    accentColorId: 'accent_1',
  }),
};
const npc: TownStageActorView = { ...player, id: 'mama', kind: 'npc', appearance: null };

const valid: TownStageSnapshot = {
  version: TOWN_STAGE_CONTRACT_VERSION,
  sceneId: 'kitchen',
  buildingId: 'family_house',
  roomId: 'family_house_kitchen',
  timeBlock: 'morning',
  actors: [player, npc],
  items: [
    { id: 'cup', position: null, state: 'highlighted' },
    { id: 'plate', position: { x: 3, y: 4 }, state: 'normal' },
  ],
  doorways: [{ id: 'door', open: true, highlighted: false }],
  camera: { mode: 'follow', actorId: 'me' },
  reducedMotion: false,
};

test('the contract constants', () => {
  expect(TOWN_STAGE_CONTRACT_VERSION).toBe(1);
  expect(TOWN_STAGE_ANIMATIONS).toEqual(['idle', 'walk', 'talk', 'wave']);
  expect(TOWN_STAGE_REJECT_REASONS).toEqual([
    'unknownActor',
    'unknownTarget',
    'unreachable',
    'disposed',
  ]);
  expect(TOWN_STAGE_ERROR_CODES).toEqual(['webglUnavailable', 'sceneMissing', 'assetLoadFailed']);
  expect(MOBILE_TOWN_STAGE_QUALITY).toEqual({
    maxPixelRatio: 1.5,
    shadows: false,
    floatEnvironmentMaps: false,
  });
  expect(Object.isFrozen(MOBILE_TOWN_STAGE_QUALITY)).toBe(true);
});

test.each<[number, number, number]>([
  [1, 1.5, 1],
  [1.25, 1.5, 1.25],
  [1.5, 1.5, 1.5],
  [3, 1.5, 1.5],
  [3, 4, 3],
  [0.5, 1.5, 1],
  [2, 0.5, 1],
  [0, 1.5, 1],
  [-2, 1.5, 1],
  [Number.NaN, 1.5, 1],
  [Number.POSITIVE_INFINITY, 1.5, 1],
  // A budget that is not a finite number above 0 counts as 1.
  [2, Number.NaN, 1],
  [2, Number.POSITIVE_INFINITY, 1],
  [2, Number.NEGATIVE_INFINITY, 1],
  [2, 0, 1],
  [2, -1, 1],
])('screen ratio %d under a budget of %d draws at %d', (screen, budget, expected) => {
  expect(
    townStagePixelRatio(
      { width: 390, height: 844, devicePixelRatio: screen },
      { ...MOBILE_TOWN_STAGE_QUALITY, maxPixelRatio: budget },
    ),
  ).toBe(expected);
});

describe('validateTownStageSnapshot', () => {
  test.each<[string, Partial<TownStageSnapshot>]>([
    ['the base snapshot', {}],
    [
      'an npc with its own look',
      {
        actors: [
          player,
          {
            ...npc,
            appearance: makeCharacterAppearance({
              bodyId: 'body_2',
              skinToneId: 'skin_2',
              hairId: 'hair_2',
              hairColorId: 'hair_black',
              accentColorId: 'accent_2',
            }),
          },
        ],
      },
    ],
    ['an overview', { camera: { mode: 'overview' } }],
    ['focus on an item', { camera: { mode: 'focus', target: { kind: 'item', id: 'cup' } } }],
    ['focus on a doorway', { camera: { mode: 'focus', target: { kind: 'doorway', id: 'door' } } }],
    ['focus on an actor', { camera: { mode: 'focus', target: { kind: 'actor', id: 'mama' } } }],
    [
      'focus on a point',
      { camera: { mode: 'focus', target: { kind: 'point', point: { x: 0, y: 0 } } } },
    ],
    ['no room and nobody', { roomId: null, actors: [], camera: { mode: 'overview' } }],
  ])('accepts %s', (_, changes) => {
    expect(validateTownStageSnapshot({ ...valid, ...changes })).toEqual([]);
  });

  test.each<[string, Partial<TownStageSnapshot>, string]>([
    ['another version', { version: 2 as 1 }, 'unsupported version 2'],
    ['an empty scene', { sceneId: '' }, 'empty sceneId'],
    ['two actors of one id', { actors: [player, npc, npc] }, 'duplicate actor id "mama"'],
    [
      'two items of one id',
      { items: [...valid.items, { id: 'cup', position: null, state: 'hidden' }] },
      'duplicate item id "cup"',
    ],
    [
      'two doorways of one id',
      { doorways: [...valid.doorways, ...valid.doorways] },
      'duplicate doorway id "door"',
    ],
    [
      'two players',
      { actors: [player, { ...player, id: 'other' }] },
      'more than one player actor',
    ],
    [
      'a player with no look',
      { actors: [{ ...player, appearance: null }, npc] },
      'player actor "me" has no appearance',
    ],
    [
      'an actor nowhere',
      { actors: [player, { ...npc, position: { x: Number.NaN, y: 0 } }] },
      'actor "mama" position is not finite',
    ],
    [
      'an actor facing nowhere',
      { actors: [player, { ...npc, heading: Number.POSITIVE_INFINITY }] },
      'actor "mama" heading is not finite',
    ],
    [
      'an item nowhere',
      { items: [{ id: 'cup', position: { x: 0, y: Number.NaN }, state: 'normal' }] },
      'item "cup" position is not finite',
    ],
    [
      'following nobody',
      { camera: { mode: 'follow', actorId: 'ghost' } },
      'camera follows missing actor "ghost"',
    ],
    [
      'focusing a missing actor',
      { camera: { mode: 'focus', target: { kind: 'actor', id: 'ghost' } } },
      'camera focuses missing actor "ghost"',
    ],
    [
      'focusing a missing item',
      { camera: { mode: 'focus', target: { kind: 'item', id: 'door' } } },
      'camera focuses missing item "door"',
    ],
    [
      'focusing a missing doorway',
      { camera: { mode: 'focus', target: { kind: 'doorway', id: 'cup' } } },
      'camera focuses missing doorway "cup"',
    ],
    [
      'focusing nowhere',
      { camera: { mode: 'focus', target: { kind: 'point', point: { x: Number.NaN, y: 0 } } } },
      'camera focus point is not finite',
    ],
  ])('reports %s', (_, changes, problem) => {
    expect(validateTownStageSnapshot({ ...valid, ...changes })).toEqual([problem]);
  });
});

describe('symbolic placement, apertures and safe insets', () => {
  const shutter: TownStageApertureView = { id: 'shutter', open: false, highlighted: true };
  const frontDoor: TownStageApertureView = {
    id: 'front_door',
    open: true,
    locked: false,
    highlighted: false,
  };
  const insets: TownStageSafeInsets = { top: 56, right: 0, bottom: 120, left: 0 };

  test('snapshots without the new fields stay valid', () => {
    expect(valid.apertures).toBeUndefined();
    expect(valid.safeInsets).toBeUndefined();
    expect(validateTownStageSnapshot(valid)).toEqual([]);
  });

  test('a viewport may carry the HUD insets', () => {
    const viewport: TownStageViewport = {
      width: 390,
      height: 844,
      devicePixelRatio: 3,
      safeInsets: insets,
    };
    expect(validateTownStageSafeInsets(viewport.safeInsets ?? insets)).toEqual([]);
    // Pixel ratio ignores the insets.
    expect(townStagePixelRatio(viewport, MOBILE_TOWN_STAGE_QUALITY)).toBe(1.5);
  });

  test('walkTo may name a spot and keeps its point', () => {
    const bySpot: Extract<TownStageCommand, { type: 'walkTo' }> = {
      type: 'walkTo',
      requestId: 'r1',
      actorId: 'me',
      to: { x: 0, y: 0 },
      spotId: 'porch_step',
    };
    const byPoint: Extract<TownStageCommand, { type: 'walkTo' }> = {
      type: 'walkTo',
      requestId: 'r2',
      actorId: 'me',
      to: { x: 1, y: 1 },
    };
    expect(bySpot.spotId).toBe('porch_step');
    expect(byPoint.spotId).toBeUndefined();
    const commands: readonly TownStageCommand[] = [bySpot, byPoint];
    expect(commands.map((command) => command.type)).toEqual(['walkTo', 'walkTo']);
  });

  test.each<[string, Partial<TownStageSnapshot>]>([
    ['actors on spots and anchors', {
      actors: [
        { ...player, spotId: 'porch_step' },
        { ...npc, anchorId: 'mama_anchor', spotId: 'porch_chair' },
      ],
    }],
    ['items on spots and anchors', {
      items: [
        { id: 'cup', position: null, state: 'highlighted', spotId: 'table_left' },
        { id: 'plate', position: { x: 3, y: 4 }, state: 'normal', anchorId: 'plate_anchor' },
      ],
    }],
    ['no apertures', { apertures: [] }],
    ['a door and a shutter', { apertures: [frontDoor, shutter] }],
    ['a locked aperture', { apertures: [{ ...shutter, locked: true }] }],
    ['an aperture sharing a doorway id', { apertures: [{ ...frontDoor, id: 'door' }] }],
    ['HUD insets', { safeInsets: insets }],
    ['zero insets', { safeInsets: { top: 0, right: 0, bottom: 0, left: 0 } }],
    ['fractional insets', { safeInsets: { top: 0.5, right: 12.25, bottom: 34, left: 1 } }],
  ])('accepts %s', (_, changes) => {
    expect(validateTownStageSnapshot({ ...valid, ...changes })).toEqual([]);
  });

  test.each<[string, Partial<TownStageSnapshot>, string]>([
    ['an actor on an empty spot', { actors: [{ ...player, spotId: '' }, npc] },
      'actor "me" has an empty spotId'],
    ['an actor on an empty anchor', { actors: [player, { ...npc, anchorId: '' }] },
      'actor "mama" has an empty anchorId'],
    ['an item on an empty spot',
      { items: [{ id: 'cup', position: null, state: 'normal', spotId: '' }] },
      'item "cup" has an empty spotId'],
    ['an item on an empty anchor',
      { items: [{ id: 'cup', position: null, state: 'normal', anchorId: '' }] },
      'item "cup" has an empty anchorId'],
    ['two apertures of one id', { apertures: [shutter, { ...shutter, open: true }] },
      'duplicate aperture id "shutter"'],
    ['an aperture with no id', { apertures: [{ ...shutter, id: '' }] },
      'aperture with an empty id'],
    ['a negative inset', { safeInsets: { ...insets, top: -1 } },
      'safeInsets top is not a finite number of at least 0'],
    ['an infinite inset', { safeInsets: { ...insets, right: Number.POSITIVE_INFINITY } },
      'safeInsets right is not a finite number of at least 0'],
    ['a NaN inset', { safeInsets: { ...insets, bottom: Number.NaN } },
      'safeInsets bottom is not a finite number of at least 0'],
    ['a minus-infinity inset', { safeInsets: { ...insets, left: Number.NEGATIVE_INFINITY } },
      'safeInsets left is not a finite number of at least 0'],
    ['a non-number inset', { safeInsets: { ...insets, left: '4' as unknown as number } },
      'safeInsets left is not a finite number of at least 0'],
  ])('reports %s', (_, changes, problem) => {
    expect(validateTownStageSnapshot({ ...valid, ...changes })).toEqual([problem]);
  });

  test('reports every problem at once', () => {
    expect(
      validateTownStageSnapshot({
        ...valid,
        actors: [{ ...player, spotId: '', anchorId: '' }, npc],
        apertures: [shutter, shutter, { ...shutter, id: '' }],
        safeInsets: { top: -1, right: Number.NaN, bottom: 0, left: 0 },
      }),
    ).toEqual([
      'actor "me" has an empty spotId',
      'actor "me" has an empty anchorId',
      'duplicate aperture id "shutter"',
      'aperture with an empty id',
      'safeInsets top is not a finite number of at least 0',
      'safeInsets right is not a finite number of at least 0',
    ]);
  });

  test('validateTownStageSafeInsets checks each side', () => {
    expect(validateTownStageSafeInsets(insets)).toEqual([]);
    expect(
      validateTownStageSafeInsets({ top: -0.1, right: -2, bottom: Number.NaN, left: 3 }),
    ).toEqual([
      'safeInsets top is not a finite number of at least 0',
      'safeInsets right is not a finite number of at least 0',
      'safeInsets bottom is not a finite number of at least 0',
    ]);
  });
});

describe('Living-World stage fields', () => {
  const withActors = (...actors: TownStageActorView[]): TownStageSnapshot => ({
    ...valid,
    actors,
  });

  test('constants', () => {
    expect(TOWN_STAGE_ACTOR_MOODS).toEqual(['calm', 'cheerful', 'busy', 'tired', 'worried']);
    expect(TOWN_STAGE_TURN_STYLES).toEqual(['immediate', 'reactive']);
  });

  test('a snapshot without any new field still validates', () => {
    expect(validateTownStageSnapshot(valid)).toEqual([]);
  });

  test('turnTo takes a style', () => {
    const command: TownStageCommand = {
      type: 'turnTo',
      requestId: 'r1',
      actorId: 'mama',
      target: { kind: 'actor', id: 'me' },
      style: 'reactive',
    };
    expect(command.type).toBe('turnTo');
  });

  test('moods', () => {
    for (const mood of TOWN_STAGE_ACTOR_MOODS) {
      expect(validateTownStageSnapshot(withActors(player, { ...npc, mood }))).toEqual([]);
    }
    const bad = { ...npc, mood: 'angry' } as unknown as TownStageActorView;
    expect(validateTownStageSnapshot(withActors(player, bad))).toEqual([
      'actor "mama" has unknown mood "angry"',
    ]);
  });

  test('look targets', () => {
    const look = (lookTarget: TownStageActorView['lookTarget']) =>
      validateTownStageSnapshot(
        withActors(player, { ...npc, ...(lookTarget === undefined ? {} : { lookTarget }) }),
      );
    expect(look({ kind: 'actor', id: 'me' })).toEqual([]);
    expect(look({ kind: 'item', id: 'cup' })).toEqual([]);
    expect(look({ kind: 'doorway', id: 'door' })).toEqual([]);
    expect(look({ kind: 'point', point: { x: 1, y: 2 } })).toEqual([]);
    expect(look({ kind: 'point', point: { x: Number.NaN, y: 2 } })).toEqual([
      'actor "mama" looks at a point that is not finite',
    ]);
    expect(look({ kind: 'actor', id: 'ghost' })).toEqual([
      'actor "mama" looks at missing actor "ghost"',
    ]);
    expect(look({ kind: 'item', id: 'ghost' })).toEqual([
      'actor "mama" looks at missing item "ghost"',
    ]);
    expect(look({ kind: 'doorway', id: 'ghost' })).toEqual([
      'actor "mama" looks at missing doorway "ghost"',
    ]);
    expect(look({ kind: 'actor', id: 'mama' })).toEqual(['actor "mama" looks at itself']);
    expect(look({ kind: 'spot', id: 'x' } as unknown as TownStageTarget)).toEqual([
      'actor "mama" looks at unknown target kind "spot"',
    ]);
  });

  test('prop states', () => {
    const props = (propStates: TownStageSnapshot['propStates']) =>
      validateTownStageSnapshot({ ...valid, ...(propStates === undefined ? {} : { propStates }) });
    expect(props([{ id: 'lamp', state: 'on' }, { id: 'radio', state: 'playing2' }])).toEqual([]);
    expect(props([])).toEqual([]);
    expect(
      props([
        { id: 'lamp', state: 'on' },
        { id: 'lamp', state: 'off' },
      ]),
    ).toEqual(['duplicate prop state id "lamp"']);
    expect(props([{ id: '', state: 'on' }])).toEqual(['prop state with an empty id']);
    expect(props([{ id: 'lamp', state: 'On' }])).toEqual([
      'prop state "lamp" has invalid state "On"',
    ]);
  });

  test('isTownPropStateName', () => {
    expect(isTownPropStateName('on')).toBe(true);
    expect(isTownPropStateName('halfOpen2')).toBe(true);
    expect(isTownPropStateName('a'.repeat(32))).toBe(true);
    expect(isTownPropStateName('a'.repeat(33))).toBe(false);
    for (const value of ['', 'On', '1a', 'a-b', 'a b', 3, null, undefined]) {
      expect(isTownPropStateName(value)).toBe(false);
    }
  });
});
