import { describe, expect, test } from 'vitest';
import {
  parseTownEnvTraces,
  TOWN_ENV_TRACES_MAX_APERTURES,
  TOWN_ENV_TRACES_MAX_PLACED,
  TOWN_ENV_TRACES_MAX_PROP_STATES,
  TOWN_ENV_TRACES_MAX_ROOMS,
  TOWN_ENV_TRACES_VERSION,
  type TownEnvTracesV1,
  townEnvTracesToJson,
  type TownRoomTraceV1,
  validateTownEnvTraces,
} from '../src/index';

const canonical = {
  v: 1,
  r: [
    {
      id: 'family_house_kitchen',
      ap: [['back_door', true]],
      ps: [['lamp', 'on']],
      pl: [['cup', 'table_1']],
    },
  ],
};
const traces: TownEnvTracesV1 = {
  version: 1,
  rooms: [
    {
      roomId: 'family_house_kitchen',
      apertures: [{ id: 'back_door', open: true }],
      propStates: [{ id: 'lamp', state: 'on' }],
      placed: [{ itemId: 'cup', spotId: 'table_1' }],
    },
  ],
};
const room = (over: Partial<TownRoomTraceV1> = {}): TownRoomTraceV1 => ({
  roomId: 'r',
  apertures: [{ id: 'a', open: false }],
  propStates: [],
  placed: [],
  ...over,
});
const rooms = (...list: TownRoomTraceV1[]): TownEnvTracesV1 => ({ version: 1, rooms: list });
const many = <T>(n: number, make: (i: number) => T): T[] => Array.from({ length: n }, (_, i) => make(i));

test('constants', () => {
  expect(TOWN_ENV_TRACES_VERSION).toBe(1);
  expect(TOWN_ENV_TRACES_MAX_ROOMS).toBe(64);
  expect(TOWN_ENV_TRACES_MAX_APERTURES).toBe(16);
  expect(TOWN_ENV_TRACES_MAX_PROP_STATES).toBe(32);
  expect(TOWN_ENV_TRACES_MAX_PLACED).toBe(32);
});

test('exact JSON and round trip', () => {
  expect(JSON.stringify(townEnvTracesToJson(traces))).toBe(JSON.stringify(canonical));
  expect(parseTownEnvTraces(canonical)).toEqual(traces);
});

test('empty lists are omitted and read back as []', () => {
  const only = rooms(room());
  expect(JSON.stringify(townEnvTracesToJson(only))).toBe('{"v":1,"r":[{"id":"r","ap":[["a",false]]}]}');
  expect(parseTownEnvTraces({ v: 1, r: [{ id: 'r', ps: [['lamp', 'on']] }] })).toEqual(
    rooms(room({ apertures: [], propStates: [{ id: 'lamp', state: 'on' }] })),
  );
});

test('absent and empty read as undefined', () => {
  expect(parseTownEnvTraces(null)).toBeUndefined();
  expect(parseTownEnvTraces(undefined)).toBeUndefined();
  expect(parseTownEnvTraces({ v: 1, r: [] })).toBeUndefined();
});

describe('problems', () => {
  test('valid', () => {
    expect(validateTownEnvTraces(traces)).toEqual([]);
    expect(validateTownEnvTraces(rooms())).toEqual([]);
  });

  test('version, rooms', () => {
    expect(validateTownEnvTraces({ version: 2 as unknown as 1, rooms: [] })).toEqual([
      'unsupported version 2',
    ]);
    expect(
      validateTownEnvTraces(rooms(...many(65, (i) => room({ roomId: `r${String(i)}` })))),
    ).toEqual(['more than 64 rooms']);
    expect(
      validateTownEnvTraces(rooms(...many(64, (i) => room({ roomId: `r${String(i)}` })))),
    ).toEqual([]);
    expect(validateTownEnvTraces(rooms(room({ roomId: '' })))).toEqual([
      'room with an empty roomId',
    ]);
    expect(validateTownEnvTraces(rooms(room(), room()))).toEqual(['duplicate roomId "r"']);
    expect(validateTownEnvTraces(rooms(room({ apertures: [] })))).toEqual([
      'room "r" has no traces',
    ]);
  });

  test('apertures', () => {
    const aps = (n: number) => room({ apertures: many(n, (i) => ({ id: `a${String(i)}`, open: true })) });
    expect(validateTownEnvTraces(rooms(aps(16)))).toEqual([]);
    expect(validateTownEnvTraces(rooms(aps(17)))).toEqual(['room "r" has more than 16 apertures']);
    expect(validateTownEnvTraces(rooms(room({ apertures: [{ id: '', open: true }] })))).toEqual([
      'room "r" has an aperture with an empty id',
    ]);
    expect(
      validateTownEnvTraces(
        rooms(room({ apertures: [{ id: 'a', open: true }, { id: 'a', open: false }] })),
      ),
    ).toEqual(['room "r" repeats aperture "a"']);
  });

  test('prop states', () => {
    const props = (n: number) =>
      room({ apertures: [], propStates: many(n, (i) => ({ id: `p${String(i)}`, state: 'on' })) });
    expect(validateTownEnvTraces(rooms(props(32)))).toEqual([]);
    expect(validateTownEnvTraces(rooms(props(33)))).toEqual([
      'room "r" has more than 32 prop states',
    ]);
    const one = (id: string, state: string) =>
      validateTownEnvTraces(rooms(room({ apertures: [], propStates: [{ id, state }] })));
    expect(one('', 'on')).toEqual(['room "r" has a prop state with an empty id']);
    expect(one('lamp', 'On')).toEqual(['room "r" prop "lamp" has invalid state "On"']);
    expect(
      validateTownEnvTraces(
        rooms(
          room({
            apertures: [],
            propStates: [{ id: 'l', state: 'on' }, { id: 'l', state: 'off' }],
          }),
        ),
      ),
    ).toEqual(['room "r" repeats prop state "l"']);
  });

  test('placed', () => {
    const placed = (n: number) =>
      room({ apertures: [], placed: many(n, (i) => ({ itemId: `i${String(i)}`, spotId: 's' })) });
    expect(validateTownEnvTraces(rooms(placed(32)))).toEqual([]);
    expect(validateTownEnvTraces(rooms(placed(33)))).toEqual([
      'room "r" has more than 32 placed items',
    ]);
    expect(
      validateTownEnvTraces(rooms(room({ apertures: [], placed: [{ itemId: '', spotId: 's' }] }))),
    ).toEqual(['room "r" has a placed item with an empty itemId']);
    expect(
      validateTownEnvTraces(rooms(room({ apertures: [], placed: [{ itemId: 'i', spotId: '' }] }))),
    ).toEqual(['room "r" has a placed item with an empty spotId']);
  });

  test('the encoder throws RangeError', () => {
    expect(() => townEnvTracesToJson(rooms(room({ apertures: [] })))).toThrow(RangeError);
    expect(() => townEnvTracesToJson(rooms(room(), room()))).toThrow(RangeError);
  });

  test.each<[string, unknown]>([
    ['not an object', 5],
    ['v 2', { v: 2, r: [] }],
    ['r missing', { v: 1 }],
    ['room not an object', { v: 1, r: [5] }],
    ['id not a string', { v: 1, r: [{ id: 1, ap: [['a', true]] }] }],
    ['aperture open not a boolean', { v: 1, r: [{ id: 'r', ap: [['a', 1]] }] }],
    ['pair of 3', { v: 1, r: [{ id: 'r', ps: [['a', 'on', 'x']] }] }],
    ['bad state name', { v: 1, r: [{ id: 'r', ps: [['a', 'On']] }] }],
    ['room with no traces', { v: 1, r: [{ id: 'r' }] }],
    ['duplicate room', { v: 1, r: [{ id: 'r', ap: [['a', true]] }, { id: 'r', ap: [['a', true]] }] }],
    ['empty spotId', { v: 1, r: [{ id: 'r', pl: [['i', '']] }] }],
  ])('parse rejects %s', (_name, json) => {
    expect(() => parseTownEnvTraces(json)).toThrow(TypeError);
  });
});
