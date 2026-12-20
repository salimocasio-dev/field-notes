// @vitest-environment node
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { createServer } from 'vite';
import { expect, it } from 'vitest';
import type { inspectCast } from './real-cast.ts';
import { launchHeadlessChromium } from './webgl-browser.ts';

// The model folder is external (flat body_*_walking.glb and hair_*.glb). A
// configured but incomplete folder must fail; no folder skips the test.
const models = process.env['COQUI_QA_MODELS'] ?? '';
const out = process.env['COQUI_QA_OUT'] ?? '';
it.skipIf(!models || !existsSync(models))(
  'fits glasses, mustache, cap and backpack on the real cast and wardrobe, at rest and mid-stride', async () => {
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
      type Report = Awaited<ReturnType<typeof inspectCast>>;
      const report = await page.evaluate<Report>(
        `import('/test/real-cast.ts').then(m => m.inspectCast(${JSON.stringify(Boolean(out))}))`);
      expect(errors).toEqual([]);
      if (out) {
        // Written outside the repo only, and only when asked for.
        mkdirSync(out, { recursive: true });
        for (const [name, url] of Object.entries(report.sheets)) {
          writeFileSync(path.join(out, `cast-contact-${name}.png`),
            Buffer.from(url.replace(/^data:image\/png;base64,/, ''), 'base64'));
        }
        writeFileSync(path.join(out, 'cast-probes.json'), JSON.stringify(report.probes, null, 1));
      }
      // 6 cast members, 4 bodies x 4 hairs x 4 gear combos, and 4 bodies x 4 tail hairs
      // x 2 capped combos, each at rest and mid-stride.
      expect(report.probes).toHaveLength((6 + 64 + 32) * 2);
      const failures = report.probes.filter((p) => p.failures.length > 0)
        .map((p) => `${p.label} (${p.pose}): ${p.failures.join('; ')}`);
      expect(failures).toEqual([]);
    } finally {
      await browser.close();
      await server.close();
    }
  }, 300_000,
);
