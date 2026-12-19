// @vitest-environment node
// The Spanish start loads the Family House quest pack with its own Town pack; no other language
// reads it, and a pack that cannot load stops the start.
import { readFileSync } from 'node:fs';

import { openWebStorage } from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock } from '@coqui/testing';
import { describe, expect, inject, it } from 'vitest';

import type { Host } from '../src/start/host.ts';
import { startCoqui } from '../src/start/start.ts';
import { startOptions } from './device.ts';
import { fakeHost, MemoryStorage } from './fake-host.ts';
import { realFamilyHouseLoads } from './family-house-fixture.ts';
import { readRepo, SEED_NOW } from './helpers.ts';

const FOLDER = 'coqui-next/packages/core/content/quests/family_house/';

/** A reader of the repository that records its paths, and refuses `refuse` the first `times` times. */
function reader(refuse?: string, times = Infinity) {
  const reads: string[] = [];
  let refused = 0;
  const readText: Host['readText'] = (path) => {
    reads.push(path);
    if (path === refuse && refused < times) {
      refused += 1;
      return Promise.reject(new Error(`${path}: 404`));
    }
    return readRepo(path);
  };
  realFamilyHouseLoads.add(readText);
  return { readText, reads };
}

/** A fresh device whose chosen language is `language`, reading through `read`. */
async function device(language: string, read: Host['readText']): Promise<Host> {
  const memory = new MemoryStorage();
  const stores = new ProgressStores(openWebStorage(memory).progress, new FakeClock(SEED_NOW));
  stores.currentLanguageCode = language;
  await stores.flush();
  stores.dispose();
  const { host } = fakeHost({ storage: memory });
  return { ...host, readText: read };
}

const inFolder = (reads: readonly string[]): string[] => reads.filter((path) => path.startsWith(FOLDER));

describe('the Family House quests at start', { timeout: 60_000 }, () => {
  it('are loaded for Spanish, with the Town pack the run uses', async () => {
    const { readText, reads } = reader();
    const host = await device('es', readText);
    const run = await startCoqui(host, startOptions);
    try {
      const quests = run.services.familyHouseQuests;
      expect(quests?.quests).toHaveLength(16);
      // The engine is built without the native house; the Town feature hosts the unified quests.
      expect(run.engine.familyHouse).toBeNull();
      expect(run.services.townEngine).toBe(run.engine);
      expect(quests?.world).toBeDefined();
      expect(quests?.houseTurns).toEqual(run.extras.townPack.houseTurns);
      expect(inFolder(reads)).toContain(`${FOLDER}family_house.ink`);
    } finally {
      await run.dispose();
    }
  });

  it('are not provided, nor read, for another language', async () => {
    for (const code of ['fr', 'ar']) {
      const { readText, reads } = reader();
      const host = await device(code, readText);
      const run = await startCoqui(host, startOptions);
      try {
        expect(run.services.language.code).toBe(code);
        expect(run.services.familyHouseQuests).toBeUndefined();
        expect(inFolder(reads)).toEqual([]);
      } finally {
        await run.dispose();
      }
    }
  });

  it('stop the start when one quest cannot be read', async () => {
    const { readText } = reader(`${FOLDER}q07.json`);
    const host = await device('es', readText);
    await expect(startCoqui(host, startOptions)).rejects.toThrow(/q07\.json/u);
  });

  it('are read once for two starts that share a reader', async () => {
    const { readText, reads } = reader();
    const first = await startCoqui(await device('es', readText), startOptions);
    const once = inFolder(reads).length;
    expect(once).toBeGreaterThan(0);
    const second = await startCoqui(await device('es', readText), startOptions);
    try {
      expect(inFolder(reads)).toHaveLength(once);
      expect(second.services.familyHouseQuests).toBe(first.services.familyHouseQuests);
    } finally {
      await first.dispose();
      await second.dispose();
    }
  });

  it('are tried again after a failed load, with the same reader', async () => {
    const { readText } = reader(`${FOLDER}q07.json`, 1);
    await expect(startCoqui(await device('es', readText), startOptions)).rejects.toThrow(/q07\.json/u);
    const run = await startCoqui(await device('es', readText), startOptions);
    try {
      expect(run.services.familyHouseQuests?.quests).toHaveLength(16);
    } finally {
      await run.dispose();
    }
  });

  it('are the one shared load for a start on the shared reader', async () => {
    const { host } = fakeHost();
    const run = await startCoqui(host, startOptions);
    try {
      const fixture: unknown = JSON.parse(readFileSync(inject('familyHouseFixture'), 'utf8'));
      expect(run.services.familyHouseQuests).toEqual(fixture);
    } finally {
      await run.dispose();
    }
  });
});
