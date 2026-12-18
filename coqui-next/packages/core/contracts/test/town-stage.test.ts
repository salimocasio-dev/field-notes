import { describe, expect, test } from 'vitest';
import {
  MOBILE_TOWN_STAGE_QUALITY,
  TOWN_STAGE_ANIMATIONS,
  TOWN_STAGE_CONTRACT_VERSION,
  TOWN_STAGE_ERROR_CODES,
  TOWN_STAGE_REJECT_REASONS,
  makeCharacterAppearance,
  type TownStageActorView,
  townStagePixelRatio,
  type TownStageSnapshot,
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
