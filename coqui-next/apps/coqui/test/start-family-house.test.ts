// @vitest-environment node
// The Spanish start loads the Family House quest pack with its own Town pack; no other language
// reads it, and a pack that cannot load stops the start.
import { openWebStorage } from '@coqui/platform';
import { ProgressStores } from '@coqui/progress';
import { FakeClock } from '@coqui/testing';
import { describe, expect, it } from 'vitest';

import type { Host } from '../src/start/host.ts';
import { startCoqui } from '../src/start/start.ts';
import { startOptions } from './device.ts';
import { fakeHost, MemoryStorage } from './fake-host.ts';
import { SEED_NOW } from './helpers.ts';

const FOLDER = 'coqui-next/packages/core/content/quests/family_house/';

/** A fresh device whose chosen language is `language`, its host watched, and `refuse` unreadable. */
async function device(language: string, refuse?: string) {
  const memory = new MemoryStorage();
  const stores = new ProgressStores(openWebStorage(memory).progress, new FakeClock(SEED_NOW));
  stores.currentLanguageCode = language;
  await stores.flush();
  stores.dispose();
  const { host } = fakeHost({ storage: memory });
  const reads: string[] = [];
  const watched: Host = {
    ...host,
    readText: (path) => {
      reads.push(path);
      return path === refuse ? Promise.reject(new Error(`${path}: 404`)) : host.readText(path);
    },
  };
  return { host: watched, reads };
}

describe('the Family House quests at start', () => {
  it('are loaded for Spanish, with the Town pack the run uses', async () => {
    const { host, reads } = await device('es');
    const run = await startCoqui(host, startOptions);
    try {
      const quests = run.services.familyHouseQuests;
      expect(quests?.quests).toHaveLength(16);
      expect(quests?.world).toBeDefined();
      expect(quests?.houseTurns).toEqual(run.services.townPack.houseTurns);
      expect(reads.filter((path) => path.startsWith(FOLDER))).toContain(`${FOLDER}family_house.ink`);
    } finally {
      await run.dispose();
    }
  });

  it('are not provided, nor read, for another language', async () => {
    for (const code of ['fr', 'ar']) {
      const { host, reads } = await device(code);
      const run = await startCoqui(host, startOptions);
      try {
        expect(run.services.language.code).toBe(code);
        expect(run.services.familyHouseQuests).toBeUndefined();
        expect(reads.filter((path) => path.startsWith(FOLDER))).toEqual([]);
      } finally {
        await run.dispose();
      }
    }
  });

  it('stop the start when one quest cannot be read', async () => {
    const { host } = await device('es', `${FOLDER}q07.json`);
    await expect(startCoqui(host, startOptions)).rejects.toThrow(/q07\.json/u);
  });
});
