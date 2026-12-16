// @vitest-environment node
// town_word_key_merge_test.dart
import { SPANISH } from '@coqui/contracts';
import { ProgressStores } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { describe, expect, it } from 'vitest';

import { mergeTownItemIdWords, normalizeTownPackCode } from '../src/start/town-packs.ts';
import { loadPack, SEED_NOW } from './helpers.ts';

const storeWith = (words: readonly string[]) => {
  const stores = new ProgressStores(new FakeKeyValueStore(), new FakeClock(SEED_NOW));
  const progress = stores.forLanguage(SPANISH);
  for (const word of words) progress.markMet(word);
  return progress;
};

describe('Town word names', () => {
  it.each([
    ['es', ['item_bed', 'cama'], ['cama']],
    ['es', ['item_bank', 'item_park_bench'], ['banco']],
    ['fr', ['item_bread', 'item_apple'], ['pain', 'pomme']],
    ['es', ['papa', 'papá'], ['papa', 'papá']],
  ])('%s: %j end up as %j', async (code, saved, names) => {
    const pack = await loadPack(code);
    const progress = storeWith(saved);
    mergeTownItemIdWords(pack, progress);
    const kept = Array.from(progress.words, (record) => record.w).sort();
    expect(kept).toEqual([...names].sort());
    expect(mergeTownItemIdWords(pack, progress)).toBe(0);
  });

  it('leaves a store without word-key merge alone', async () => {
    const pack = await loadPack('es');
    const progress = storeWith(['item_bed']);
    const plain = { word: (name: string) => progress.word(name) };
    expect(mergeTownItemIdWords(pack, plain as never)).toBe(0);
  });

  it('reads any spelling of a pack code, and Spanish for the rest', () => {
    expect(['es-PR', ' FR-fr ', 'ar-XA', 'de', ''].map(normalizeTownPackCode)).toEqual([
      'es',
      'fr',
      'ar',
      'es',
      'es',
    ]);
  });
});
