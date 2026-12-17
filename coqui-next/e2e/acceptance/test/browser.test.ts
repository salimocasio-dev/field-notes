import assert from 'node:assert/strict';
import { mkdir, symlink, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { test } from 'node:test';
import type { Browser, Page } from 'playwright';
import { heading, launchBrowser, tab, withPage } from './browser.ts';
import { flutterFile } from './fixture.ts';
import { build, serve, withScratch } from './host.ts';
import { acceptanceAudit, exerciseFeatures, startTown, verifyReducedMotion } from './journey.ts';

const strict = process.argv.includes('--strict');
const useStarter = process.argv.includes('--starter');
const starterPack = process.env['COQUI_STARTER_PACK_DIR'];
const starterDist = process.env['COQUI_ACCEPTANCE_DIST'];
const legacyKey = 'coqui.palabras.v1';

async function legacyUpgrade(browser: Browser, origin: string): Promise<void> {
  const sample = JSON.parse(flutterFile.keys['coqui.es.palabras.v1'] ?? '') as {
    ajustes: { bienvenida: number; min: number };
    dias: Record<string, number>;
    minutos: number;
  };
  sample.ajustes.bienvenida = 1;
  sample.ajustes.min = 60;
  sample.dias = { '2026-11-20': 1 };
  sample.minutos = 12;
  const raw = JSON.stringify(sample);
  await withPage(browser, origin, async (page) => {
    await heading(page, 'Your character').waitFor();
    assert.equal(await page.getByRole('dialog').count(), 0, 'Legacy welcome preference migrated');
    const stored = await page.evaluate((key) => ({
      legacy: localStorage.getItem(key),
      spanish: localStorage.getItem('coqui.es.palabras.v1'),
      shared: localStorage.getItem('coqui.shared.v1'),
    }), legacyKey);
    assert.equal(stored.spanish, raw, 'The live app copied the legacy Spanish record byte for byte');
    assert.equal(stored.legacy, raw, 'The old key stayed readable during upgrade');
    const shared = JSON.parse(stored.shared ?? '') as { minutos: number; dias: Record<string, number> };
    assert.equal(shared.minutos, 12);
    assert.deepEqual(shared.dias, sample.dias);
    await tab(page, 'words').tap();
    await heading(page, 'When your 1 word comes back').waitFor();
    await page.getByText('pan', { exact: true }).waitFor();
    assert((await page.reload())?.ok());
    await heading(page, 'When your 1 word comes back').waitFor();
    await page.getByText('pan', { exact: true }).waitFor();
    await tab(page, 'me').tap();
    await heading(page, 'Me').waitFor();
    assert.equal(await page.getByRole('radio', { name: '60 min', exact: true }).getAttribute('aria-checked'), 'true');
  }, { name: legacyKey, value: raw });
}

// Read the production room graph from the browser's loopback origin. Course
// progression controls door entry, so this traversal is of data, not UI taps.
async function verifyFamilyHouseGraph(page: Page): Promise<void> {
  const visited = await page.evaluate(async () => {
    const queue = ['family_house_front'];
    const rooms = new Set<string>();
    for (const id of queue) {
      if (rooms.has(id)) continue;
      const response = await fetch(`content/town/es/rooms/${id}.json`);
      if (!response.ok) throw new Error(`Missing room: ${id}`);
      const room = await response.json() as {
        id: string; buildingId: string;
        doorways: { targetKind: string; targetRoomId?: string }[];
      };
      if (room.id !== id || room.buildingId !== 'family_house') throw new Error(`Wrong room: ${id}`);
      rooms.add(id);
      for (const door of room.doorways) {
        if (door.targetKind === 'room' && door.targetRoomId) queue.push(door.targetRoomId);
      }
    }
    return [...rooms].sort();
  });
  assert.deepEqual(visited, [
    'family_house_bathroom', 'family_house_bedroom', 'family_house_front',
    'family_house_kitchen', 'family_house_living', 'family_house_patio',
  ]);
}

void test('real offline browser acceptance', { timeout: 180_000 }, async () => {
  assert(!useStarter || Boolean(starterPack) !== Boolean(starterDist),
    'Set exactly one of COQUI_STARTER_PACK_DIR or COQUI_ACCEPTANCE_DIST with --starter');
  await withScratch(async (directory) => {
    const dist = useStarter && starterDist ? resolve(starterDist) : join(directory, 'dist');
    if (!useStarter || !starterDist) build(dist, useStarter ? starterPack : undefined);
    const { origin, close } = await serve(dist);
    try {
      const browser = await launchBrowser();
      try {
        if (!useStarter) {
          await legacyUpgrade(browser, origin);
          console.log('Cold migration: Spanish raw record, shared minutes/streak, word and goal survived reload');
        }
        await withPage(browser, origin, async (page, requests, networkDefects) => {
          const a11y = acceptanceAudit(page, strict);
          const defects: string[] = [];
          await startTown(page, useStarter ? () => Promise.resolve() : a11y.record);
          if (useStarter) {
            await verifyFamilyHouseGraph(page);
            const glbs = [...requests].filter((path) => /^\/models\/[^/]+\.glb$/u.test(path));
            assert(glbs.length > 0, 'No staged GLB was loaded from disk');
            console.log(`Staged browser entered the Family House front, verified its six-room graph and loaded ${String(glbs.length)} local GLBs`);
          } else {
            await verifyReducedMotion(page);
            await exerciseFeatures(page, a11y.record, defects);
            const touchFailures = a11y.findings();
            for (const defect of new Set([...defects, ...networkDefects])) console.log(`Known acceptance defect: ${defect}`);
            const failures = [...touchFailures, ...(strict ? [...defects, ...new Set(networkDefects)] : [])];
            assert(failures.length === 0, failures.join('\n'));
          }
          assert(requests.has('/historia/audio/ready.json'));
          assert(requests.has('/historia/audio/marcas.json'));
          assert(requests.has('/content/town/es/rooms/family_house_front.json'));
        });
      } finally {
        await browser.close();
      }
    } finally {
      await close();
    }
  });
});

if (!useStarter) {
  void test('static host keeps traversal and symlinks outside the served directory inaccessible', () =>
    withScratch(async (directory) => {
      const dist = join(directory, 'dist');
      const privateFile = join(directory, 'private.txt');
      await mkdir(dist);
      await writeFile(join(dist, 'index.html'), 'index');
      await writeFile(privateFile, 'outside');
      await symlink(privateFile, join(dist, 'linked.txt'));
      const { origin, close } = await serve(dist);
      try {
        assert.equal(await (await fetch(origin)).text(), 'index');
        for (const path of ['/..%2fprivate.txt', '/linked.txt']) {
          assert.equal((await fetch(origin + path)).status, 403);
        }
      } finally {
        await close();
      }
    }));
}
