// @vitest-environment node
import { access, mkdtemp, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { chromium, type Browser } from 'playwright';
import { createServer, type ViteDevServer } from 'vite';
import { describe, expect, it } from 'vitest';
import type {
  Scenario1Result,
  Scenario2Result,
  TownStageRestoreHarness,
} from './webgl-restore-harness.ts';

const WEBGL_ERROR_RE = /WebGL.*(?:INVALID_|OUT_OF_MEMORY|failed)/i;

async function launchHeadlessChromium(): Promise<Browser> {
  const args = [
    '--mute-audio',
    '--enable-unsafe-swiftshader',
    '--use-angle=swiftshader',
    '--enable-webgl',
  ];
  if (!process.env['CI']) {
    const found = await access(chromium.executablePath()).then(
      () => true,
      () => false,
    );
    if (found) {
      try {
        return await chromium.launch({ headless: true, args });
      } catch {
        // Fall back to installed Chrome when Playwright's bundled Chromium cannot launch.
      }
    }
  }
  return chromium.launch({ headless: true, args, channel: 'chrome' });
}

describe('Real headless Chromium WebGL2 context loss & restore regression', () => {
  it(
    'restores default WebGLRenderer and injected renderer + cached SkinnedMesh GLB with 0 WebGL/console errors and 0 leaks',
    async () => {
      const pkgDir = path.resolve(import.meta.dirname, '..');
      const cacheDir = await mkdtemp(path.join(os.tmpdir(), 'town-stage-vite-'));
      let server: ViteDevServer | null = null;
      let browser: Browser | null = null;

      try {
        server = await createServer({
          root: pkgDir,
          cacheDir,
          server: { host: '127.0.0.1', port: 0, strictPort: false },
          logLevel: 'silent',
        });
        await server.listen();
        const address = server.httpServer?.address();
        if (!address || typeof address === 'string') {
          throw new Error('Failed to bind Vite dev server port');
        }
        const url = `http://127.0.0.1:${String(address.port)}/test/webgl-restore-harness.html`;

        browser = await launchHeadlessChromium();
        const page = await browser.newPage({ viewport: { width: 420, height: 900 } });

        const capturedErrors: string[] = [];
        page.on('console', (msg) => {
          const text = msg.text();
          if (msg.type() === 'error' || WEBGL_ERROR_RE.test(text)) {
            capturedErrors.push(`[console:${msg.type()}] ${text}`);
          }
        });
        page.on('pageerror', (err) => {
          capturedErrors.push(`[pageerror] ${err.message}`);
        });
        page.on('crash', () => {
          capturedErrors.push('[page:crash] Renderer process crashed');
        });

        await page.goto(url, { waitUntil: 'networkidle' });
        await page.waitForFunction(() => {
          const w = window as unknown as {
            townStageRestoreHarness?: TownStageRestoreHarness;
          };
          return w.townStageRestoreHarness !== undefined;
        });

        // Scenario 1: Default WebGLRenderer (no createRenderer override)
        const s1 = await page.evaluate((): Promise<Scenario1Result> => {
          const w = window as unknown as {
            townStageRestoreHarness?: TownStageRestoreHarness;
          };
          if (!w.townStageRestoreHarness) {
            throw new Error('Harness not initialized');
          }
          return w.townStageRestoreHarness.runScenario1();
        });

        expect(s1.initialStats.draws).toBeGreaterThan(0);
        expect(s1.initialStats.geometries).toBeGreaterThan(0);
        expect(s1.initialStats.textures).toBeGreaterThan(0);
        expect(s1.initialBackdropIsCanvasTexture).toBe(true);
        expect(s1.initialPick).toEqual({ kind: 'item', id: 'sofa' });

        expect(s1.isContextLostDuringLoss).toBe(true);
        expect(s1.contextLostCountAfterLoss).toBe(1);
        expect(s1.isContextLostAfterRestore).toBe(false);
        expect(s1.restoredStats.draws).toBeGreaterThan(0);
        expect(s1.restoredBackdropIsCanvasTexture).toBe(true);
        expect(s1.restoredBackdropIsFreshInstance).toBe(true);
        expect(s1.restoredPick).toEqual({ kind: 'item', id: 'sofa' });

        expect(s1.switchSamples.length).toBe(4);
        const [b1, f1, b2, f2] = s1.switchSamples;
        expect(b1?.geometries).toBeGreaterThan(0);
        expect(b2?.geometries).toBe(b1?.geometries);
        expect(b2?.textures).toBe(b1?.textures);
        expect(f1?.geometries).toBeGreaterThan(0);
        expect(f2?.geometries).toBe(f1?.geometries);
        expect(f2?.textures).toBe(f1?.textures);
        expect(s1.finalStats.geometries).toBe(0);
        expect(s1.finalStats.textures).toBe(0);
        expect(s1.finalRendererMemory.geometries).toBe(0);
        expect(s1.finalRendererMemory.textures).toBe(0);

        // Scenario 2: Injected createRenderer factory + cached SkinnedMesh GLB
        const s2 = await page.evaluate((): Promise<Scenario2Result> => {
          const w = window as unknown as {
            townStageRestoreHarness?: TownStageRestoreHarness;
          };
          if (!w.townStageRestoreHarness) {
            throw new Error('Harness not initialized');
          }
          return w.townStageRestoreHarness.runScenario2();
        });

        expect(s2.initialGlbStats.draws).toBeGreaterThan(0);
        expect(s2.initialGlbStats.geometries).toBeGreaterThan(0);
        expect(s2.initialGlbStats.textures).toBeGreaterThan(0);
        expect(s2.contextLostCountAfterLoss1).toBe(1);
        expect(s2.restoredStats.draws).toBeGreaterThan(0);
        expect(s2.restoredPick).toEqual({ kind: 'item', id: 'sofa' });

        expect(s2.revisitedGlbStats.draws).toBeGreaterThan(0);
        expect(s2.revisitedGlbPick).toEqual({ kind: 'item', id: 'glb_skinned_prop' });

        expect(s2.switchSamples.length).toBe(3);
        const [sf1, sg2, sf2] = s2.switchSamples;
        expect(sg2?.geometries).toBe(s2.revisitedGlbStats.geometries);
        expect(sg2?.textures).toBe(s2.revisitedGlbStats.textures);
        expect(sf2?.geometries).toBe(sf1?.geometries);
        expect(sf2?.textures).toBe(sf1?.textures);

        expect(s2.contextLostCountAfterLoss2).toBe(2);
        expect(s2.rendererDisposedCount).toBe(1);
        expect(s2.finalStats.geometries).toBe(0);
        expect(s2.finalStats.textures).toBe(0);
        expect(s2.finalRendererMemory.geometries).toBe(0);
        expect(s2.finalRendererMemory.textures).toBe(0);

        expect(capturedErrors).toEqual([]);
      } finally {
        if (browser) {
          await browser.close();
        }
        if (server) {
          await server.close();
        }
        await rm(cacheDir, { recursive: true, force: true });
      }
    },
    60_000,
  );
});
