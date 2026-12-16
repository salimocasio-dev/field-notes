import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { expect, test } from 'vitest';
import type { Skill } from '@coqui/contracts';

const files = {
  palabras_scheduler: new URL('./fixtures/parity-v1/palabras_scheduler.json', import.meta.url),
  placement_spread: new URL('./fixtures/parity-v1/placement_spread.json', import.meta.url),
  study_calendar: new URL('./fixtures/parity-v1/study_calendar.json', import.meta.url),
  word_keys: new URL('./fixtures/parity-v1/word_keys.json', import.meta.url),
  progress_backup: new URL('./fixtures/parity-v1/progress_backup.json', import.meta.url),
  town_engine_state: new URL('./fixtures/parity-v1/town_engine_state.json', import.meta.url),
} as const;

// coqui-next/tools/parity/fixtures/v1/digests.json
const digests = {
  palabras_scheduler: '876009ef38f9e3e3b30b8185f4ecf07daefa191893063256812fd5fd90e5f511',
  placement_spread: 'e6d58157cd80a3508dea969cb2f20cbbeed9ec5a764649a0bcc4a8dc7e9bae0f',
  study_calendar: 'df8b9625e7b4a2be575342b55f611e759bef9a4a278136594d59d9c4b23b4e7a',
  word_keys: '9996638925b95662758873fd033471d813dfae963c6a40e557324c1084705b32',
  progress_backup: 'a086b04b837c13e8cc90f53e9ed5d9265c8740fce5286769026a8373aa0a76e1',
  town_engine_state: '105113fc8001e60f1c233133c5bd7e3bde6ff01bab07187be0181ab2ccda6034',
} as const;

type FixtureName = keyof typeof files;
export interface Step {
  readonly operation: string;
  readonly input: Readonly<Record<string, unknown>>;
  readonly expected: unknown;
}

interface Scenario {
  readonly id: string;
  readonly setup: Readonly<Record<string, unknown>>;
  readonly steps: readonly Step[];
}

interface Fixture {
  readonly scenarios: readonly Scenario[];
}

export function fixture(name: FixtureName): Fixture {
  const bytes = readFileSync(files[name]);
  test(`${name} is the byte-identical M06 fixture`, () => {
    expect(createHash('sha256').update(bytes).digest('hex')).toBe(digests[name]);
  });
  return JSON.parse(bytes.toString('utf8')) as Fixture;
}

export function text(value: unknown): string {
  if (typeof value !== 'string') throw new Error('Expected a string fixture value.');
  return value;
}

export function num(value: unknown): number {
  if (typeof value !== 'number') throw new Error('Expected a numeric fixture value.');
  return value;
}

export function skill(value: unknown): Skill {
  if (value === 'ear' || value === 'mouth' || value === 'read') return value;
  throw new Error('Expected a fixture skill.');
}
