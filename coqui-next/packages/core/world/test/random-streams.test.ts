import { Mulberry32 } from '@coqui/contracts';
import { expect, test } from 'vitest';
import { restoreMulberry32, townDraw } from '../src/index';

const uint32 = 2 ** 32;

test('tracked Mulberry32 preserves legacy output and resumes at the next draw', () => {
  const legacy = new Mulberry32(314159);
  const tracked = restoreMulberry32(314159, 0);
  for (let draw = 0; draw < 21; draw += 1) expect(tracked.next()).toBe(legacy.next());
  const { seed, draws } = tracked.cursor;
  const resumed = restoreMulberry32(seed, draws);
  expect(resumed.next()).toBe(legacy.next());
  expect(resumed.cursor).toEqual({ seed: 314159, draws: 22 });
  expect(tracked.cursor.draws).toBe(21);
  expect(restoreMulberry32(seed, 2 ** 40 + draws).next() * uint32).toBe(3862726958);
});

test('rejects invalid draw counts and detects cursor overflow before advancing', () => {
  for (const count of [-1, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]) {
    expect(() => restoreMulberry32(0, count)).toThrow(RangeError);
  }
  const atLimit = restoreMulberry32(0, Number.MAX_SAFE_INTEGER);
  expect(() => atLimit.next()).toThrow(RangeError);
  expect(atLimit.cursor.draws).toBe(Number.MAX_SAFE_INTEGER);
});

test('town-draw-v1 pins code-unit hashing, tuple boundaries and the draw ordinal', () => {
  expect(townDraw(7, 1, 0, 'ana', 'idle', 0) * uint32).toBe(147013087);
  expect(townDraw(7, 1, 0, 'ana', 'idle', 1) * uint32).toBe(2131797191);
  expect(townDraw(7, 2, 16, '🐸', 'mirar:al lado', 8) * uint32).toBe(2958929580);
  expect(townDraw(7, 1, 0, 'a,b', 'c', 0) * uint32).toBe(4183083318);
  expect(townDraw(7, 1, 0, 'a', 'b,c', 0) * uint32).toBe(2044183036);
});

test('ambient rolls survive actor reordering and leave the legacy cursor alone', () => {
  const rng = restoreMulberry32(22, 0);
  const legacy = new Mulberry32(22);
  expect(rng.next()).toBe(legacy.next());
  const roll = (id: string): [string, number] => [id, townDraw(18, 6, 12, id, 'idle', 3)];
  const original = Object.fromEntries(['ana', 'luis', 'coqui'].map(roll));
  const reordered = Object.fromEntries(['coqui', 'mama', 'luis', 'ana'].map(roll));
  expect(reordered).toMatchObject(original);
  expect(rng.cursor.draws).toBe(1);
  expect(rng.next()).toBe(legacy.next());
});
