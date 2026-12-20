import { describe, expect, test } from 'vitest';
import {
  resolveSpotResourceId,
  SPOT_RESOURCE_CATALOG_VERSION,
  SPOT_RESOURCE_MAX_CAPACITY,
  type SpotResource,
  type SpotResourceCatalog,
  TOWN_SPOT_POSTURES,
  TOWN_SPOT_RESERVATION_PHASES,
  validateSpotResourceCatalog,
} from '../src/index';

const chair: SpotResource = {
  resourceId: 'chair_1',
  spotIds: ['chair_seat', 'chair_1_seat'],
  capacity: 1,
  postures: ['sit'],
  verbs: ['eat', 'listenRadio'],
};
const counter: SpotResource = {
  resourceId: 'counter',
  spotIds: ['counter_a'],
  capacity: 2,
  postures: ['stand', 'sit'],
  verbs: [],
};
const catalog: SpotResourceCatalog = {
  version: SPOT_RESOURCE_CATALOG_VERSION,
  roomId: 'kitchen',
  resources: [chair, counter],
};
const withResources = (...resources: SpotResource[]): SpotResourceCatalog => ({
  ...catalog,
  resources,
});
const problemsOf = (resource: Partial<SpotResource>) =>
  validateSpotResourceCatalog(withResources({ ...chair, ...resource }));

test('constants', () => {
  expect(TOWN_SPOT_POSTURES).toEqual(['stand', 'sit', 'lie']);
  expect(TOWN_SPOT_RESERVATION_PHASES).toEqual(['approaching', 'occupied', 'posture']);
  expect(SPOT_RESOURCE_MAX_CAPACITY).toBe(8);
});

describe('validateSpotResourceCatalog', () => {
  test('a valid catalog has no problems', () => {
    expect(validateSpotResourceCatalog(catalog)).toEqual([]);
    expect(validateSpotResourceCatalog(withResources())).toEqual([]);
  });

  test('version and room', () => {
    expect(
      validateSpotResourceCatalog({ ...catalog, version: 2 as unknown as 1 }),
    ).toEqual(['unsupported version 2']);
    expect(validateSpotResourceCatalog({ ...catalog, roomId: '' })).toEqual(['empty roomId']);
  });

  test('ids', () => {
    expect(problemsOf({ resourceId: '' })).toEqual(['resource with an empty resourceId']);
    expect(validateSpotResourceCatalog(withResources(chair, { ...chair, spotIds: ['x'] }))).toEqual([
      'duplicate resourceId "chair_1"',
    ]);
  });

  test('spots', () => {
    expect(problemsOf({ spotIds: [] })).toEqual(['resource "chair_1" has no spotIds']);
    expect(problemsOf({ spotIds: ['a', ''] })).toEqual(['resource "chair_1" has an empty spotId']);
    expect(problemsOf({ spotIds: ['a', 'a'] })).toEqual([
      'resource "chair_1" reuses spotId "a"',
    ]);
    expect(
      validateSpotResourceCatalog(withResources(chair, { ...counter, spotIds: ['chair_seat'] })),
    ).toEqual(['resource "counter" reuses spotId "chair_seat"']);
  });

  test.each([0, 9, 1.5, Number.NaN, Number.MAX_SAFE_INTEGER + 2])('capacity %s', (capacity) => {
    expect(problemsOf({ capacity })).toEqual([
      'resource "chair_1" capacity must be a safe integer in [1, 8]',
    ]);
  });

  test('capacity bounds are allowed', () => {
    expect(problemsOf({ capacity: 1 })).toEqual([]);
    expect(problemsOf({ capacity: 8 })).toEqual([]);
  });

  test('postures', () => {
    expect(problemsOf({ postures: [] })).toEqual(['resource "chair_1" has no postures']);
    expect(problemsOf({ postures: ['sit', 'sit'] })).toEqual([
      'resource "chair_1" repeats posture "sit"',
    ]);
    expect(problemsOf({ postures: ['fly' as 'sit'] })).toEqual([
      'resource "chair_1" has unknown posture "fly"',
    ]);
  });

  test('verbs', () => {
    expect(problemsOf({ verbs: ['Cook'] })).toEqual(['resource "chair_1" has invalid verb "Cook"']);
    expect(problemsOf({ verbs: ['cook', 'cook'] })).toEqual([
      'resource "chair_1" repeats verb "cook"',
    ]);
  });
});

test('resolveSpotResourceId maps an alias to the canonical id, or null', () => {
  expect(resolveSpotResourceId(catalog, 'chair_1_seat')).toBe('chair_1');
  expect(resolveSpotResourceId(catalog, 'chair_seat')).toBe('chair_1');
  expect(resolveSpotResourceId(catalog, 'counter_a')).toBe('counter');
  expect(resolveSpotResourceId(catalog, 'nowhere')).toBeNull();
});
