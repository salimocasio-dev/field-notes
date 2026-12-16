// Replays the shared parity fixtures (coqui-next/tools/parity/fixtures/v1), copied byte
// for byte into this package. Zero drift from the Dart behaviour is required.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';
import { mergeWordKeyRecords, Mulberry32, wordProgressKey } from '../src/index';

// Source: coqui-next/tools/parity/fixtures/v1/digests.json
const DIGESTS = {
  rng: 'f28a7fa65e92e33bb9ebb2c518cc13bb42b23a1c8b7476357463956abeae61cc',
  word_keys: '9996638925b95662758873fd033471d813dfae963c6a40e557324c1084705b32',
} as const;

// Written out so the import-boundary check can read every path.
const FILES = {
  rng: new URL('./fixtures/parity-v1/rng.json', import.meta.url),
  word_keys: new URL('./fixtures/parity-v1/word_keys.json', import.meta.url),
} as const;

interface Step {
  readonly operation: string;
  readonly input: { readonly [key: string]: unknown };
  readonly expected: unknown;
}
interface Scenario {
  readonly id: string;
  readonly setup: { readonly [key: string]: unknown };
  readonly steps: readonly Step[];
}
interface Fixture {
  readonly scenarios: readonly Scenario[];
}

function bytes(name: keyof typeof DIGESTS): Buffer {
  return readFileSync(FILES[name]);
}

function fixture(name: keyof typeof DIGESTS): Fixture {
  return JSON.parse(bytes(name).toString('utf8')) as Fixture;
}

// A JSON round trip, so an undefined value cannot hide a missing key.
function canonical(value: unknown): unknown {
  return JSON.parse(JSON.stringify(value)) as unknown;
}

function text(value: unknown): string {
  if (typeof value !== 'string') throw new Error('expected a string input');
  return value;
}

function replayed(data: Fixture): { scenarios: number; steps: number } {
  return {
    scenarios: data.scenarios.length,
    steps: data.scenarios.reduce((total, scenario) => total + scenario.steps.length, 0),
  };
}

test.each(Object.keys(DIGESTS) as (keyof typeof DIGESTS)[])(
  '%s.json is the recorded fixture',
  (name) => {
    expect(createHash('sha256').update(bytes(name)).digest('hex')).toBe(DIGESTS[name]);
  },
);

describe('rng parity', () => {
  const data = fixture('rng');

  test.each(data.scenarios)('$id', (scenario) => {
    const rng = new Mulberry32(Number(scenario.setup['seed']));
    for (const step of scenario.steps) {
      expect(step.operation).toBe('next');
      const values = Array.from({ length: Number(step.input['count']) }, () => rng.next());
      expect(values).toEqual(step.expected);
    }
  });

  test('replays every scenario and step', () => {
    console.info('rng parity', replayed(data));
    expect(replayed(data).steps).toBeGreaterThan(0);
  });
});

describe('word_keys parity', () => {
  const data = fixture('word_keys');

  test.each(data.scenarios)('$id', (scenario) => {
    let words = (scenario.setup['initialWords'] ?? {}) as Record<string, unknown>;
    for (const step of scenario.steps) {
      let actual: unknown;
      switch (step.operation) {
        case 'wordProgressKey':
          actual = wordProgressKey(text(step.input['word']));
          break;
        case 'mergeWordKey': {
          const result = mergeWordKeyRecords(
            words,
            text(step.input['from']),
            text(step.input['into']),
          );
          words = result.words;
          actual = result;
          break;
        }
        case 'reload':
          words = JSON.parse(JSON.stringify(words)) as Record<string, unknown>;
          actual = { words };
          break;
        default:
          throw new Error(`unknown operation ${step.operation}`);
      }
      expect(canonical(actual)).toEqual(step.expected);
    }
  });

  test('replays every scenario and step', () => {
    console.info('word_keys parity', replayed(data));
    expect(replayed(data).steps).toBeGreaterThan(0);
  });
});
