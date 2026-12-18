// @vitest-environment node
import { existsSync } from 'node:fs';
import path from 'node:path';
import { createServer } from 'vite';
import { expect, it } from 'vitest';
import type { inspectWardrobe } from './real-wardrobe.ts';
import { launchHeadlessChromium } from './webgl-browser.ts';

// The starter pack is external. A configured but incomplete pack must fail.
const models = process.env['COQUI_QA_MODELS'] ?? '/tmp/coqui-starter-pack-full/models';
it.skipIf(!process.env['COQUI_QA_MODELS'] && !existsSync(models))(
  'renders six tones and separate bottom colors on all eight real walking atlases', async () => {
    const server = await createServer({
      root: path.resolve(import.meta.dirname, '..'),
      server: { host: '127.0.0.1', port: 0, hmr: false }, logLevel: 'silent',
    });
    const browser = await launchHeadlessChromium();
    try {
      await server.listen();
      const address = server.httpServer?.address();
      if (!address || typeof address === 'string') throw new Error('No local server');
      const page = await browser.newPage();
      const errors: string[] = [];
      page.on('console', (msg) => { if (msg.type() === 'error') errors.push(msg.text()); });
      await page.route('**/models/*.glb', (route) => route.fulfill({
        path: path.join(models, path.basename(route.request().url())), contentType: 'model/gltf-binary',
      }));
      await page.goto('http://127.0.0.1:' + String(address.port) + '/test/webgl-visual-harness.html');
      type Report = Awaited<ReturnType<typeof inspectWardrobe>>;
      const result = await page.evaluate<Report>("import('/test/real-wardrobe.ts').then(m => m.inspectWardrobe())");
      expect(errors).toEqual([]);
      expect(result.floor).toBeCloseTo(0);
      expect(result.height).toBeCloseTo(0.29);
      expect(result.seating).toHaveLength(2);
      for (const seat of result.seating) {
        expect(seat.rootY, seat.id).toBeGreaterThanOrEqual(0);
        expect(seat.hipY, seat.id).toBeGreaterThan(0.64);
        expect(seat.hipY, seat.id).toBeLessThan(0.8);
        expect(seat.footClearance, seat.id).toBeGreaterThan(0);
        expect(seat.kneeClearance, seat.id).toBeGreaterThan(0);
      }
      expect(result.rows).toHaveLength(8);
      for (const row of result.rows) {
        expect.soft(row.face, row.bodyId).toBeGreaterThan(100);
        if (row.bodyId === 'body_kid_hoodie') {
          expect.soft(row.neck, 'exposed neck below the chin').toBeGreaterThan(100);
          expect.soft(row.untintedNeck, 'neck pixels left at the original tone').toBe(0);
          expect.soft(row.collar, 'hoodie color around the neck').toBeGreaterThan(300);
        }
        if (row.bodyId === 'body_apron') expect.soft(row.trousers, 'brown trousers').toBeGreaterThan(1000);
        expect.soft(row.pants, row.bodyId).toBeGreaterThan(100);
        expect.soft(Math.min(row.eyes, row.hairPixels, row.shoes, row.shirt, row.frames, row.cap, row.pack), row.bodyId).toBeGreaterThan(10);
        expect.soft(row.bleed, row.bodyId).toBe(0);
        expect.soft(new Set(row.lumas).size, row.bodyId).toBe(6);
        expect.soft(row.lumas, row.bodyId).toEqual([...row.lumas].sort((a, b) => b - a));
      }
    } finally {
      await browser.close();
      await server.close();
    }
  }, 120_000,
);
