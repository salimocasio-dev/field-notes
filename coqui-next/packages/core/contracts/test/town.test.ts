// Port of town_contracts_test.dart. Its value-equality, hashCode, toString and runtime
// immutability cases have no counterpart: these values are plain readonly records.
// Its exhaustive switches are compile-time checks here.
import { describe, expect, test } from 'vitest';
import {
  buildingById,
  buyItem,
  type CharacterAppearance,
  characterAppearanceToJson,
  CHARACTER_SEXES,
  CEFR_LEVELS,
  completeStop,
  DEFAULT_PRIMARY_COLOR_ID,
  hasRoomPlacement,
  isNpcVisibleFor,
  isTownFlagMet,
  makeCharacterAppearance,
  makeTownFlagCondition,
  makeTownItem,
  makeTownNpc,
  makeTownRoomDoorway,
  makeTownSnapshot,
  nodeById,
  normalizeConfidence,
  parseCharacterAppearance,
  parseTownDialogueRule,
  parseTownFlagCondition,
  parseTownItem,
  parseTownLayout,
  parseTownLifeStage,
  parseTownNpc,
  parseTownRoomDoorway,
  parseTownRoomLayout,
  parseTownSave,
  parseTownTouchArea,
  payExpense,
  placeHomeItem,
  roomForBlock,
  schedulePlan,
  SKILLS,
  tapObject,
  topGuess,
  TOWN_DOORWAY_DIRECTIONS,
  TOWN_LIFE_STAGES,
  TOWN_SAVE_SCHEMA_VERSION,
  TOWN_TIME_BLOCKS,
  townDialogueRuleToJson,
  townFlagConditionToJson,
  townItemToJson,
  townLayoutToJson,
  type TownNpc,
  type TownNpcInput,
  townNpcToJson,
  townRoomDoorwayToJson,
  townRoomLayoutToJson,
  townSaveToJson,
  townTouchAreaToJson,
  travelTo,
} from '../src/index';
import type { Json } from './fixtures/old-code';

const appearance: CharacterAppearance = makeCharacterAppearance({
  bodyId: 'body_b',
  skinToneId: 'tone_4',
  hairId: 'hair_bun',
  hairColorId: 'brown',
  accentColorId: 'amber',
  gearIds: ['apron'],
});

function reread(json: unknown): Json {
  return JSON.parse(JSON.stringify(json)) as Json;
}

test('the closed lists keep the Dart order', () => {
  expect(SKILLS).toEqual(['ear', 'mouth', 'read']);
  expect(CHARACTER_SEXES).toEqual(['male', 'female']);
  expect(CEFR_LEVELS).toEqual(['a1', 'a2', 'b1', 'b2']);
  expect(TOWN_LIFE_STAGES).toEqual(['a1_kid', 'a2_adult']);
});

test('speech results', () => {
  const empty = { alternatives: [], error: null, msToSound: null, confidence: null };
  expect(topGuess(empty)).toBeNull();
  expect(topGuess({ ...empty, alternatives: ['hola', 'ola'] })).toBe('hola');
  expect(normalizeConfidence(0.9, false)).toBeNull();
  for (const raw of [null, -1, 0, Number.NaN, Number.POSITIVE_INFINITY]) {
    expect(normalizeConfidence(raw)).toBeNull();
  }
  expect(normalizeConfidence(0.42)).toBe(0.42);
  expect(normalizeConfidence(1.5)).toBe(1);
});

describe('items and dialogue rules', () => {
  test('a full item round-trips', () => {
    const item = makeTownItem({
      id: 'verb_quiero',
      lemma: 'quiero',
      kind: 'verbForm',
      level: 'a2',
      speakingTier: 'receptiveFirst',
      situationId: 's3',
      area: 'hungry',
      isFalseFriend: true,
      forms: { singular: 'quiero', infinitive: 'querer' },
      synonyms: ['deseo'],
      tags: new Set(['polite', 'cafe']),
      isCore: true,
      meaning: 'I want',
    });
    expect(parseTownItem(reread(townItemToJson(item)))).toEqual(item);
  });

  test('a minimal item gets defaults and writes no meaning', () => {
    const minimal = parseTownItem({ id: 'pan', lemma: 'pan', kind: 'word', level: 'a1' });
    expect(minimal).toEqual(makeTownItem({ id: 'pan', lemma: 'pan', kind: 'word', level: 'a1' }));
    expect(townItemToJson(minimal)).not.toHaveProperty('meaning');
    expect(() => parseTownItem({ id: 'pan', lemma: 'pan', kind: 'noun', level: 'a1' })).toThrow(
      TypeError,
    );
  });

  test('a dialogue rule round-trips with nested criteria', () => {
    const json = {
      id: 'greet_bakery',
      criteria: { building: 'bakery', time: ['morning'], flags: { firstVisit: true, count: 2 } },
      template: 'Buenos días, ¿quieres {word}?',
      clipId: 'clip_greet_1',
      cooldownTicks: 3,
      dueWordSlot: 'word',
    };
    expect(townDialogueRuleToJson(parseTownDialogueRule(json))).toEqual(json);
    const minimal = parseTownDialogueRule({ id: 'plain', template: 'Hola' });
    expect(minimal).toMatchObject({ clipId: null, dueWordSlot: null, cooldownTicks: 0 });
    expect(minimal.criteria).toEqual({});
  });
});

describe('appearance', () => {
  const legacy = {
    bodyId: 'body_a',
    skinToneId: 'tone_2',
    hairId: 'hair_curls',
    hairColorId: 'black',
    accentColorId: 'teal',
  };

  test('defaults cover missing and null fields', () => {
    expect(DEFAULT_PRIMARY_COLOR_ID).toBe('shirt_teal');
    for (const json of [legacy, { ...legacy, sex: null, primaryColorId: null, gearIds: [] }]) {
      expect(parseCharacterAppearance(json)).toEqual(makeCharacterAppearance(legacy));
    }
  });

  test('round-trips and refuses an unknown sex', () => {
    const geared = makeCharacterAppearance({ ...legacy, sex: 'female', gearIds: ['hat'] });
    expect(parseCharacterAppearance(reread(characterAppearanceToJson(geared)))).toEqual(geared);
    expect(() => parseCharacterAppearance({ ...legacy, sex: 'other' })).toThrow(TypeError);
  });
});

describe('layout', () => {
  const layout = {
    nodes: [
      { id: 'n_home', x: 10, y: 20 },
      { id: 'n_bakery', x: 50, y: 25.5 },
    ],
    streets: [
      {
        id: 'st_main',
        fromNodeId: 'n_home',
        toNodeId: 'n_bakery',
        waypoints: [{ x: 20, y: 22 }],
      },
    ],
    buildings: [
      {
        id: 'bakery',
        nodeId: 'n_bakery',
        lockedUntilLevel: 'a2',
        unlockWords: ['pan', 'cafe'],
        entryRoomId: 'bakery_front',
        primaryArea: 'hungry',
      },
    ],
  };

  test('round-trips and looks up by id', () => {
    const parsed = parseTownLayout(layout);
    expect(townLayoutToJson(parsed)).toEqual(layout);
    expect(nodeById(parsed, 'n_bakery')).toEqual({ id: 'n_bakery', x: 50, y: 25.5 });
    expect(nodeById(parsed, 'missing')).toBeNull();
    expect(buildingById(parsed, 'bakery')?.unlockWords).toEqual(['pan', 'cafe']);
    expect(buildingById(parsed, 'missing')).toBeNull();
  });

  const room = {
    id: 'bakery_front',
    buildingId: 'bakery',
    level: 'a1',
    sizeW: 320,
    sizeH: 180,
    spots: { counter: { x: 100, y: 80.5 } },
    touchAreas: [{ id: 'bread_tray', itemId: 'pan', x: 90, y: 60, w: 32, h: 24 }],
    signAnchors: [{ id: 'sign_1', textKey: 'bakery_sign', x: 12, y: 10, w: 48, h: 16 }],
    walkablePolygon: [{ x: 20, y: 90 }],
    dynamicOverlays: [{ id: 'open_lamp', kind: 'lamp', stateFlag: 'bakery_open', x: 140, y: 30 }],
  };

  test('a room round-trips and writes no empty doorways', () => {
    const parsed = parseTownRoomLayout(room);
    expect(parsed.doorways).toEqual([]);
    expect(townRoomLayoutToJson(parsed)).toEqual(room);
  });

  test('a touch area writes propId only when present', () => {
    const raw = { id: 't1', itemId: 'sofa', x: 1, y: 2, w: 3, h: 4 };
    expect(parseTownTouchArea(raw).propId).toBeNull();
    expect(townTouchAreaToJson(parseTownTouchArea(raw))).toEqual(raw);
    const withProp = { ...raw, propId: 'prop_mailbox' };
    expect(townTouchAreaToJson(parseTownTouchArea(withProp))).toEqual(withProp);
  });

  const door = {
    id: 'd1',
    targetKind: 'room',
    targetRoomId: 'kitchen',
    x: 10,
    y: 20.5,
    w: 30,
    h: 40,
    direction: 'north',
  };

  test('both kinds of doorway round-trip', () => {
    const exit = { ...door, targetKind: 'townMap', targetRoomId: undefined, labelKey: 'out' };
    expect(townRoomDoorwayToJson(parseTownRoomDoorway(door))).toEqual(door);
    expect(reread(townRoomDoorwayToJson(parseTownRoomDoorway(exit)))).toEqual(reread(exit));
    const withDoors = { ...room, doorways: [door] };
    expect(townRoomLayoutToJson(parseTownRoomLayout(withDoors))).toEqual(withDoors);
    for (const direction of TOWN_DOORWAY_DIRECTIONS) {
      expect(parseTownRoomDoorway({ ...door, direction }).direction).toBe(direction);
    }
  });

  test.each<[string, string | null]>([
    ['room', null],
    ['room', ''],
    ['room', '  '],
    ['townMap', 'kitchen'],
    ['townMap', ''],
  ])('a %s doorway to %j is refused', (targetKind, targetRoomId) => {
    expect(() => parseTownRoomDoorway({ ...door, targetKind, targetRoomId })).toThrow(TypeError);
    expect(() =>
      makeTownRoomDoorway({
        ...parseTownRoomDoorway(door),
        targetKind: targetKind === 'room' ? 'room' : 'townMap',
        targetRoomId,
      }),
    ).toThrow(TypeError);
  });

  test('unknown doorway names are refused', () => {
    expect(() => parseTownRoomDoorway({ ...door, direction: 'up' })).toThrow(TypeError);
    expect(() => parseTownRoomDoorway({ ...door, targetKind: 'outside' })).toThrow(TypeError);
  });
});

describe('npcs', () => {
  const npc = (fields: Partial<TownNpcInput> = {}): TownNpc =>
    makeTownNpc({ id: 'rosa', name: 'Rosa', role: 'baker', appearance, ...fields });
  const legacy = {
    id: 'luis',
    name: 'Luis',
    role: 'neighbor',
    appearance: characterAppearanceToJson(appearance),
  };
  const newKeys = [
    'homeRoomId',
    'roomSchedule',
    'minLifeStage',
    'spriteId',
    'requiresFlag',
  ] as const;

  test('a full npc round-trips with the exact JSON shape', () => {
    const full = npc({
      level: 'a2',
      homeBuildingId: 'family_house',
      voiceId: 'voice_rosa',
      tags: new Set(['shopkeeper']),
      homeRoomId: 'kitchen',
      roomSchedule: { morning: 'kitchen', midday: null, evening: 'front' },
      minLifeStage: 'a1_kid',
      spriteId: 'ani_coqui',
      requiresFlag: makeTownFlagCondition('chosenSpouseId', 'spouse_f'),
    });
    const json = townNpcToJson(full);
    expect(json).toMatchObject({
      homeRoomId: 'kitchen',
      roomSchedule: { morning: 'kitchen', midday: null, evening: 'front' },
      minLifeStage: 'a1_kid',
      spriteId: 'ani_coqui',
      requiresFlag: { key: 'chosenSpouseId', equals: 'spouse_f' },
    });
    expect(parseTownNpc(reread(json))).toEqual(full);
  });

  test('legacy and explicit-null JSON give defaults and write no new keys', () => {
    const nulls = { ...legacy, ...Object.fromEntries(newKeys.map((key) => [key, null])) };
    for (const json of [legacy, nulls]) {
      const parsed = parseTownNpc(json);
      expect(parsed).toMatchObject({ level: 'a1', homeBuildingId: null, voiceId: null });
      expect(hasRoomPlacement(parsed)).toBe(false);
      for (const key of newKeys) expect(townNpcToJson(parsed)).not.toHaveProperty(key);
    }
  });

  test('roomForBlock and hasRoomPlacement', () => {
    const home = npc({ homeRoomId: 'home' });
    const scheduled = npc({ homeRoomId: 'home', roomSchedule: { morning: 'kitchen' } });
    for (const block of TOWN_TIME_BLOCKS) {
      expect(roomForBlock(npc(), block)).toBeNull();
      expect(roomForBlock(home, block)).toBe('home');
      expect(roomForBlock(scheduled, block)).toBe(block === 'morning' ? 'kitchen' : null);
    }
    expect(hasRoomPlacement(home)).toBe(true);
    const offStage = npc({ roomSchedule: { night: null } });
    expect(hasRoomPlacement(offStage)).toBe(true);
    expect(roomForBlock(offStage, 'night')).toBeNull();
  });

  test('visibility follows level and life stage', () => {
    for (const npcLevel of CEFR_LEVELS) {
      for (const learnerLevel of CEFR_LEVELS) {
        expect(
          isNpcVisibleFor(npc({ level: npcLevel }), { learnerLevel, lifeStage: 'a1_kid' }),
        ).toBe(CEFR_LEVELS.indexOf(learnerLevel) >= CEFR_LEVELS.indexOf(npcLevel));
      }
    }
    const adult = npc({ minLifeStage: 'a2_adult' });
    expect(isNpcVisibleFor(adult, { learnerLevel: 'b2', lifeStage: 'a1_kid' })).toBe(false);
    expect(isNpcVisibleFor(adult, { learnerLevel: 'b2', lifeStage: 'a2_adult' })).toBe(true);
  });

  test('visibility keeps the two spouses apart', () => {
    const spouse = (id: string): TownNpc =>
      npc({ requiresFlag: makeTownFlagCondition('chosenSpouseId', id) });
    const seen = (id: string, worldFlags?: Record<string, unknown>): boolean =>
      isNpcVisibleFor(spouse(id), {
        learnerLevel: 'b2',
        lifeStage: 'a2_adult',
        ...(worldFlags === undefined ? {} : { worldFlags }),
      });
    expect(seen('spouse_f')).toBe(false);
    expect(seen('spouse_f', { chosenSpouseId: 'spouse_f' })).toBe(true);
    expect(seen('spouse_m', { chosenSpouseId: 'spouse_f' })).toBe(false);
    expect(seen('spouse_m', { chosenSpouseId: 'spouse_m' })).toBe(true);
  });

  test('flag conditions', () => {
    const isTrue = makeTownFlagCondition('k');
    expect(isTownFlagMet(isTrue, { k: true })).toBe(true);
    for (const flags of [{ k: 'true' }, { k: 1 }, { k: false }, {}]) {
      expect(isTownFlagMet(isTrue, flags)).toBe(false);
    }
    expect(isTownFlagMet(makeTownFlagCondition('k', false), { k: false })).toBe(true);
    expect(isTownFlagMet(makeTownFlagCondition('k', false), {})).toBe(false);
    expect(isTownFlagMet(makeTownFlagCondition('k', 3), { k: 3 })).toBe(true);
    expect(isTownFlagMet(makeTownFlagCondition('k', 3), { k: 4 })).toBe(false);
    expect(isTownFlagMet(makeTownFlagCondition('k', [1, 2]), { k: [1, 2] })).toBe(true);
    expect(townFlagConditionToJson(isTrue)).toEqual({ key: 'k' });
    const json = townFlagConditionToJson(makeTownFlagCondition('k', 3));
    expect(parseTownFlagCondition(json)).toEqual(makeTownFlagCondition('k', 3));
  });

  test('bad values are refused', () => {
    for (const stage of ['a3_senior', null, 'a1Kid']) {
      expect(() => parseTownLifeStage(stage)).toThrow(TypeError);
    }
    expect(() => parseTownNpc({ ...legacy, minLifeStage: 'old' })).toThrow(TypeError);
    expect(() => parseTownNpc({ ...legacy, roomSchedule: { dawn: 'a' } })).toThrow(TypeError);
    for (const blank of ['', '  ']) {
      expect(() => npc({ roomSchedule: { morning: blank } })).toThrow(TypeError);
      expect(() => parseTownNpc({ ...legacy, roomSchedule: { morning: blank } })).toThrow(
        TypeError,
      );
    }
  });
});

describe('the Town save', () => {
  const save = {
    schemaVersion: 1,
    townDay: 3,
    timeBlock: 'afternoon',
    currentBuildingId: 'home',
    currentRoomId: 'home_kitchen',
    money: 45,
    slumpLevel: 1,
    ownedHomeItems: ['kettle', 'lamp'],
    activePlans: [
      { id: 'plan_1', wordId: 'pan', buildingId: 'bakery', townDay: 2, timeBlock: 'morning' },
    ],
    appearance: characterAppearanceToJson({ ...appearance, sex: 'female' }),
    dialogueCooldowns: { greet_bakery: 2 },
    worldFlags: { metRosa: true, nested: { steps: 4 } },
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-12-01',
  };

  test('round-trips, with and without a room', () => {
    expect(TOWN_SAVE_SCHEMA_VERSION).toBe(1);
    expect(townSaveToJson(parseTownSave(save))).toEqual(save);
    const outside: Json = { ...save };
    delete outside['currentRoomId'];
    expect(townSaveToJson(parseTownSave(outside))).toEqual(outside);
  });

  test('reads a save from before sex and primary colour', () => {
    const old = reread(save);
    const stored = old['appearance'] as Json;
    delete stored['sex'];
    delete stored['primaryColorId'];
    expect(parseTownSave(old).appearance).toMatchObject({
      sex: 'male',
      primaryColorId: DEFAULT_PRIMARY_COLOR_ID,
    });
  });

  test.each([0, 2])('refuses schemaVersion %i', (schemaVersion) => {
    expect(() => parseTownSave({ ...save, schemaVersion })).toThrow(TypeError);
  });

  describe('the Living-World fields', () => {
    // The writer's key order, so a byte-for-byte comparison is meaningful.
    const ordered = {
      ...save,
      appearance: {
        sex: 'female',
        bodyId: 'body_b',
        skinToneId: 'tone_4',
        hairId: 'hair_bun',
        hairColorId: 'brown',
        primaryColorId: 'shirt_teal',
        accentColorId: 'amber',
        gearIds: ['apron'],
      },
    };
    const life = {
      v: 1,
      s: ['mama', 'bread.location', 'colmado'],
      a: [[0, [[1, 2, 4, 1]], []]],
    };
    const ownership = { v: 1, t: [['bread_1', 'bread', 'player']] };
    const envTraces = { v: 1, r: [{ id: 'home_kitchen', ps: [['lamp', 'on']] }] };
    const living = { ...ordered, life, ownership, envTraces };
    const text = (value: unknown) => JSON.stringify(value);
    const through = (value: unknown) =>
      text(townSaveToJson(parseTownSave(JSON.parse(text(value)))));

    test.each([
      ['with a room', ordered],
      ['without a room', Object.fromEntries(Object.entries(ordered).filter(([key]) => key !== 'currentRoomId'))],
    ])('a legacy save is byte-identical %s', (_name, legacy) => {
      expect(through(legacy)).toBe(text(legacy));
      const parsed = parseTownSave(JSON.parse(text(legacy)));
      for (const key of ['life', 'ownership', 'envTraces']) expect(key in parsed).toBe(false);
    });

    test('a save with all three fields is byte-identical and they follow lastRealDayUtc', () => {
      expect(through(living)).toBe(text(living));
      const keys = Object.keys(townSaveToJson(parseTownSave(living)));
      expect(keys.slice(-4)).toEqual(['lastRealDayUtc', 'life', 'ownership', 'envTraces']);
    });

    test('the new fields never appear inside worldFlags', () => {
      const parsed = parseTownSave(living);
      expect(parsed.worldFlags).toEqual(ordered.worldFlags);
      const written = townSaveToJson(parsed);
      expect(Object.keys(written['worldFlags'] as object)).toEqual(Object.keys(ordered.worldFlags));
    });

    test('null reads like absent', () => {
      const parsed = parseTownSave({ ...ordered, life: null, ownership: null, envTraces: null });
      for (const key of ['life', 'ownership', 'envTraces']) expect(key in parsed).toBe(false);
      expect(text(townSaveToJson(parsed))).toBe(text(ordered));
    });

    test('empty in-memory fields are omitted, so the save stays byte-identical', () => {
      const parsed = parseTownSave(JSON.parse(text(ordered)));
      const empty = {
        ...parsed,
        life: { version: 1, actors: [] },
        ownership: { version: 1, tokens: [] },
        envTraces: { version: 1, rooms: [] },
      } as const;
      expect(text(townSaveToJson(empty))).toBe(text(ordered));
    });

    test.each([
      ['life', { ...life, v: 2 }],
      ['ownership', { v: 1, t: [['a', 'b', 'box', 'x']] }],
      ['envTraces', { v: 1, r: [{ id: 'r' }] }],
    ])('an invalid %s makes the save refuse', (key, value) => {
      expect(() => parseTownSave({ ...save, [key]: value })).toThrow(TypeError);
    });
  });
});

test('command builders carry the Dart defaults', () => {
  expect(tapObject('t')).toEqual({ type: 'tapObject', touchAreaId: 't', itemId: null });
  expect(travelTo('b')).toEqual({ type: 'travelTo', buildingId: 'b', roomId: null });
  expect(buyItem('i')).toEqual({ type: 'buyItem', itemId: 'i', count: 1 });
  expect(placeHomeItem('i')).toEqual({ type: 'placeHomeItem', itemId: 'i', spotId: null });
  expect(completeStop()).toEqual({
    type: 'completeStop',
    clearedNeedArea: null,
    rewardMoney: 0,
    countsAsNeed: true,
  });
  expect(payExpense('rent', 30)).toEqual({
    type: 'payExpense',
    expenseId: 'rent',
    amount: 30,
    clearedNeedArea: null,
    advanceTownClock: true,
  });
  expect(schedulePlan({ wordId: 'pan', buildingId: 'bakery' })).toEqual({
    type: 'schedulePlan',
    wordId: 'pan',
    buildingId: 'bakery',
    kind: null,
    townDay: null,
    timeBlock: null,
    id: null,
  });
});

test('a snapshot starts with the Dart defaults', () => {
  expect(
    makeTownSnapshot({
      currentBuildingId: 'home',
      timeBlock: 'morning',
      townDay: 1,
      money: 15,
      appearance,
    }),
  ).toMatchObject({
    currentRoomId: null,
    learnerLevel: 'a1',
    slumpTier: 'none',
    activePrompt: null,
    ownedHomeItems: [],
    quietMode: false,
  });
});
