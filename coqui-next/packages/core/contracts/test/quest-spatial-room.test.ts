import { describe, expect, test } from 'vitest';
import { roomSchema, validRoom, withValue } from './quest-support';

function paths(input: unknown): unknown[] {
  const result = roomSchema.safeParse(input);
  return result.success ? [] : result.error.issues.map((issue) => issue.path);
}

describe('a spatial room', () => {
  test('a valid room parses, with a null arrival spawn', () => {
    expect(paths(validRoom())).toEqual([]);
    expect(paths(withValue(validRoom(), ['doors', 0, 'arrivalSpawnId'], null))).toEqual([]);
  });

  test('unknown ids fail at their exact path', () => {
    expect(paths(withValue(validRoom(), ['roomId'], 'garage'))).toEqual([['roomId']]);
    expect(paths(withValue(validRoom(), ['doors', 0, 'toRoomId'], 'garage'))).toEqual([
      ['doors', 0, 'toRoomId'],
    ]);
    expect(paths(withValue(validRoom(), ['doors', 0, 'doorId'], 'gate'))).toEqual([
      ['doors', 0, 'doorId'],
    ]);
    expect(paths(withValue(validRoom(), ['propAnchors', 0, 'propId'], 'sword'))).toEqual([
      ['propAnchors', 0, 'propId'],
    ]);
    expect(paths(withValue(validRoom(), ['npcAnchors', 0, 'npcId'], 'abuela'))).toEqual([
      ['npcAnchors', 0, 'npcId'],
    ]);
  });

  test('an extra key fails', () => {
    expect(paths(withValue(validRoom(), ['extra'], 1))).toEqual([[]]);
    expect(paths(withValue(validRoom(), ['spawnPoints', 0, 'extra'], 1))).toEqual([
      ['spawnPoints', 0],
    ]);
  });

  test('NaN and Infinity are not accepted as numbers', () => {
    expect(paths(withValue(validRoom(), ['spawnPoints', 0, 'position', 'x'], Number.NaN))).toEqual([
      ['spawnPoints', 0, 'position', 'x'],
    ]);
    expect(
      paths(
        withValue(validRoom(), ['spawnPoints', 0, 'facingYawRadians'], Number.POSITIVE_INFINITY),
      ),
    ).toEqual([['spawnPoints', 0, 'facingYawRadians']]);
  });

  test('a polygon with fewer than 3 points fails', () => {
    expect(paths(withValue(validRoom(), ['zones', 0, 'polygon'], [{ x: 0, z: 0 }]))).toEqual([
      ['zones', 0, 'polygon'],
    ]);
  });

  test('no walkableFloor zone fails at zones', () => {
    expect(paths(withValue(validRoom(), ['zones', 0, 'kind'], 'obstacle'))).toEqual([['zones']]);
  });

  test('no spawn point fails at spawnPoints', () => {
    expect(paths(withValue(validRoom(), ['spawnPoints'], []))).toEqual([['spawnPoints']]);
  });

  test('duplicate ids fail at the later id field', () => {
    const room = validRoom();
    const zone = (room['zones'] as unknown[])[0];
    expect(paths(withValue(room, ['zones'], [zone, zone]))).toEqual([['zones', 1, 'zoneId']]);
    const spawn = (room['spawnPoints'] as unknown[])[0];
    expect(paths(withValue(room, ['spawnPoints'], [spawn, spawn]))).toEqual([
      ['spawnPoints', 1, 'spawnId'],
    ]);
    const door = (room['doors'] as unknown[])[0];
    expect(paths(withValue(room, ['doors'], [door, door]))).toEqual([['doors', 1, 'doorId']]);
    const prop = (room['propAnchors'] as unknown[])[0];
    expect(paths(withValue(room, ['propAnchors'], [prop, prop]))).toEqual([
      ['propAnchors', 1, 'propId'],
    ]);
    const npc = (room['npcAnchors'] as unknown[])[0];
    expect(paths(withValue(room, ['npcAnchors'], [npc, npc]))).toEqual([
      ['npcAnchors', 1, 'npcId'],
    ]);
  });

  test('a door to its own room fails', () => {
    expect(paths(withValue(validRoom(), ['doors', 0, 'toRoomId'], 'kitchen'))).toEqual([
      ['doors', 0, 'toRoomId'],
    ]);
  });

  test.each([
    'rooms/kitchen\u0000.json',
    'https://example.org/a.json',
    'file:///a.json',
    './a.json',
    'a//b.json',
    'a/../b.json',
    'a/b/',
    'C:\\a.json',
    'my room/a.json',
    '/navmeshes/kitchen.json',
    '../kitchen.json',
    'a/../kitchen.json',
    'navmeshes\\kitchen.json',
    'navmeshes/kitchen.bin',
    'navmeshes/kitchen',
  ])('the navmesh path %s fails', (path) => {
    expect(paths(withValue(validRoom(), ['navmesh', 'path'], path))).toEqual([['navmesh', 'path']]);
  });

  test('a plain relative path passes', () => {
    expect(
      paths(withValue(validRoom(), ['navmesh', 'path'], 'rooms/kitchen.navmesh.json')),
    ).toEqual([]);
  });

  test('another navmesh format fails', () => {
    expect(paths(withValue(validRoom(), ['navmesh', 'format'], 'recast'))).toEqual([
      ['navmesh', 'format'],
    ]);
  });
});
