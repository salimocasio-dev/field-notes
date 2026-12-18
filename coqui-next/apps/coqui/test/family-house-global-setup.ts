// The real Family House load compiles the Ink, which takes seconds. It is made once per test run
// here, and every worker reads the result from a temp file.
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { isDeepStrictEqual } from 'node:util';

import { loadFamilyHouseQuests, TownPackLoader, type ReadText } from '@coqui/content';
import { prepareActiveTownPack } from '@coqui/town-overlays';
import type { TestProject } from 'vitest/node';

declare module 'vitest' {
  interface ProvidedContext {
    familyHouseFixture: string;
  }
}

export default async function setup(project: TestProject): Promise<() => void> {
  const root = resolve(process.cwd(), '../../..');
  const reader: ReadText = (path) => Promise.resolve(readFileSync(resolve(root, path), 'utf8'));
  const pack = prepareActiveTownPack(await new TownPackLoader(reader).load('es'));
  const loaded = await loadFamilyHouseQuests(reader, pack);
  const text = JSON.stringify(loaded);
  if (!isDeepStrictEqual(loaded, JSON.parse(text))) {
    throw new Error('The Family House quests do not survive a JSON round trip.');
  }
  const folder = mkdtempSync(join(tmpdir(), 'coqui-family-house-'));
  const file = join(folder, 'quests.json');
  writeFileSync(file, text);
  project.provide('familyHouseFixture', file);
  return () => {
    rmSync(folder, { recursive: true, force: true });
  };
}
