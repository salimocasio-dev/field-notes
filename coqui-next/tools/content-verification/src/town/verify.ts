import { strict as assert } from 'node:assert';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { TownPackLoader } from '@coqui/content';
import type { LoadedTownPack } from '@coqui/content';
import { trim } from '../json.ts';

export function diskReader(root: string): (path: string) => Promise<string> {
  return (path) => readFile(resolve(root, path), 'utf8');
}

export type ReadPackText = ReturnType<typeof diskReader>;

export function assertMeanings(pack: LoadedTownPack): void {
  for (const item of Object.values(pack.items)) {
    const meaning = item.meaning ?? '';
    assert(meaning !== '' && meaning === trim(meaning), `${item.id} missing non-empty trimmed meaning`);
  }
}

export async function loadPack(code: string, read: ReadPackText): Promise<LoadedTownPack> {
  const pack = await new TownPackLoader(read).load(code);
  assert.equal(pack.packCode, code, 'loaded pack code');
  assertMeanings(pack);
  return pack;
}
