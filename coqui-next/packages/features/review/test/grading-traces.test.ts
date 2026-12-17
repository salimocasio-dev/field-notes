import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { Mulberry32, skillRecordToJson, SPANISH } from '@coqui/contracts';
import { PalabrasStore } from '@coqui/progress';
import { createFakeHost, FakeKeyValueStore } from '@coqui/testing';
import { expect, it } from 'vitest';
import { ReviewSession } from '../src/session';
import { current, model } from './rig';

interface Trace {
  readonly id: string;
  readonly setup: {
    readonly startMs: number;
    readonly initialWords: Record<string, unknown>;
    readonly utcOffsetMinutes: number;
    readonly legacyScheduler: boolean;
  };
  readonly steps: readonly {
    readonly operation: 'answer' | 'reload';
    readonly input: { atMs: number; word: string; ok: boolean; responseMs: number | null; legacyScheduler: boolean };
    readonly expected: unknown;
  }[];
}

// Use the pinned capture directly. The parity workspace separately verifies its SHA-256.
const path = resolve(import.meta.dirname, '../../../../tools/parity/fixtures/v1/palabras_scheduler.json');
const fixture = JSON.parse(readFileSync(path, 'utf8')) as { seed: number; scenarios: Trace[] };

it.each(fixture.scenarios)('replays M06 through the Repaso choice gate: $id', async ({ setup, steps }) => {
  const { clock, clipPlayer } = createFakeHost();
  const rng = new Mulberry32(fixture.seed);
  const storage = new FakeKeyValueStore([
    [PalabrasStore.storageKey, JSON.stringify({ palabras: setup.initialWords })],
  ]);
  clock.set(setup.startMs);
  const load = (legacy: boolean) => new PalabrasStore(storage, clock, {
    utcOffset: setup.utcOffsetMinutes, palabrasJsScheduler: legacy,
  });
  let progress = load(setup.legacyScheduler);
  const { data, pairs, pictures } = model();
  const word = Object.keys(setup.initialWords)[0];
  const template = data.words[0];
  const pair = pairs[0];
  if (!word || !template || !pair) throw new Error('Expected a single M06 target');
  const prompt = { ...template, word, pairLines: [{ clip: 'prompt', story: null, text: word }] };
  pictures.set(word, { yes: 'word_assets/yes.png', no: 'word_assets/no.png' });
  for (const { operation, input, expected } of steps) {
    if (operation === 'reload') {
      progress.dispose();
      progress = load(input.legacyScheduler);
    } else {
      expect(input.word).toBe(word);
      const latency = input.responseMs ?? 0;
      clock.set(input.atMs - latency);
      const session = new ReviewSession({
        data: { ...data, words: [prompt] }, pictures, pairs: [{ ...pair, word }], clock, rng,
        audio: clipPlayer, language: SPANISH, progress,
      });
      await session.start();
      const { item } = current(session);
      if (item.kind !== 'cual') throw new Error('Expected picture choice');
      clock.advance(latency);
      session.choose(input.ok ? item.answer : 1 - item.answer);
      expect(session.getSnapshot().answers).toHaveLength(1);
      session.close();
    }
    const record = progress.word(word);
    if (!record) throw new Error('Missing target record');
    expect(skillRecordToJson(record.ear)).toEqual(expected);
    expect(progress.streak).toBe(0);
  }
  progress.dispose();
});
