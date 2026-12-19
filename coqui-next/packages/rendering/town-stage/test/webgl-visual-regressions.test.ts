// @vitest-environment node
import { mkdtemp, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import type { Browser, Page } from 'playwright';
import { createServer, type ViteDevServer } from 'vite';
import { describe, expect, it } from 'vitest';
import { launchHeadlessChromium } from './webgl-browser.ts';
import type {
  RoomRenderResult,
  TownStageVisualHarness,
  VisualRoomId,
} from './webgl-visual-harness.ts';

const WEBGL_ERROR_RE = /WebGL.*(?:INVALID_|OUT_OF_MEMORY|failed)/i;

interface PixelMetrics {
  readonly crushedBlackPercent: number;
  readonly dynamicRange: number;
  readonly warmOchreCount: number;
}

async function measureScreenshotMetrics(
  page: Page,
  png: Buffer,
  northWallBand: RoomRenderResult['northWallScreenBand'],
): Promise<PixelMetrics> {
  const src = `data:image/png;base64,${png.toString('base64')}`;
  return page.evaluate(
    async ({ dataUrl, band }) => {
      const img = new Image();
      img.src = dataUrl;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      const ctx = canvas.getContext('2d', { willReadFrequently: true });
      if (!ctx) throw new Error('Canvas 2D unavailable');
      ctx.drawImage(img, 0, 0);
      const data = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
      const count = canvas.width * canvas.height;
      const lumas = new Uint32Array(count);
      let crushedBlack = 0;
      let warmOchreCount = 0;

      for (let py = 0; py < canvas.height; py += 1) {
        for (let px = 0; px < canvas.width; px += 1) {
          const idx = py * canvas.width + px;
          const off = idx * 4;
          const r = data[off] ?? 0;
          const g = data[off + 1] ?? 0;
          const b = data[off + 2] ?? 0;
          const weighted = 2126 * r + 7152 * g + 722 * b;
          const luma = weighted / 10_000;
          lumas[idx] = weighted;
          if (luma < 12) crushedBlack += 1;

          if (
            band &&
            px >= band.minX &&
            px <= band.maxX &&
            py >= band.minY &&
            py <= band.maxY &&
            r >= 115 &&
            g >= 80 &&
            r > g &&
            g > b &&
            r - b >= 28
          ) {
            warmOchreCount += 1;
          }
        }
      }

      lumas.sort();
      const p5 = (lumas[Math.ceil(0.05 * count) - 1] ?? 0) / 10_000;
      const p95 = (lumas[Math.ceil(0.95 * count) - 1] ?? 0) / 10_000;
      return {
        crushedBlackPercent: (crushedBlack / count) * 100,
        dynamicRange: p95 - p5,
        warmOchreCount,
      };
    },
    { dataUrl: src, band: northWallBand },
  );
}

describe('Real headless Chromium WebGL2 visual regressions (#1703)', () => {
  it(
    'renders family_house rooms without GLB models with readable dynamic range, warm ochre north wall, zero WebGL/console errors, and accurate Layer-1 picking',
    async () => {
      const pkgDir = path.resolve(import.meta.dirname, '..');
      const cacheDir = await mkdtemp(path.join(os.tmpdir(), 'town-stage-visual-vite-'));
      let server: ViteDevServer | null = null;
      let browser: Browser | null = null;

      try {
        server = await createServer({
          root: pkgDir,
          cacheDir,
          // A dependency optimization reload can discard the harness between room captures.
          server: { host: '127.0.0.1', port: 0, strictPort: false, hmr: false },
          logLevel: 'silent',
        });
        await server.listen();
        const address = server.httpServer?.address();
        if (!address || typeof address === 'string') {
          throw new Error('Failed to bind Vite dev server port');
        }
        const url = `http://127.0.0.1:${String(address.port)}/test/webgl-visual-harness.html`;

        browser = await launchHeadlessChromium();
        const page = await browser.newPage({ viewport: { width: 390, height: 844 }, hasTouch: true });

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
            townStageVisualHarness?: TownStageVisualHarness;
          };
          return w.townStageVisualHarness !== undefined;
        });

        const rooms: readonly VisualRoomId[] = [
          'family_house_front',
          'family_house_living',
          'family_house_kitchen',
          'family_house_bedroom',
          'family_house_bathroom',
          'family_house_patio',
        ];

        for (const roomId of rooms) {
          const result = await page.evaluate((id: VisualRoomId): Promise<RoomRenderResult> => {
            const w = window as unknown as {
              townStageVisualHarness?: TownStageVisualHarness;
            };
            if (!w.townStageVisualHarness) {
              throw new Error('Visual harness not initialized');
            }
            return w.townStageVisualHarness.renderRoom(id);
          }, roomId);

          expect(result.stats.draws, `${roomId} draws`).toBeGreaterThan(0);

          const png = await page.screenshot({ type: 'png', scale: 'css' });
          const metrics = await measureScreenshotMetrics(page, png, result.northWallScreenBand);
          expect(metrics.crushedBlackPercent, `${roomId} crushedBlackPercent`).toBeLessThan(6);
          expect(metrics.dynamicRange, `${roomId} dynamicRange`).toBeGreaterThanOrEqual(40);

          if (roomId === 'family_house_front') {
            expect(result.northWallScreenBand).not.toBeNull();
            expect(metrics.warmOchreCount, 'family_house_front warm ochre north-wall pixels').toBeGreaterThan(50);
            expect(result.picks['ta_fh_front_house']).toEqual({ kind: 'item', id: 'ta_fh_front_house' });
            expect(result.picks['ta_fh_front_window']).toEqual({ kind: 'item', id: 'ta_fh_front_window' });
            expect(result.picks['ta_fh_front_drinking_glass']).toEqual({
              kind: 'item',
              id: 'ta_fh_front_drinking_glass',
            });
            expect(result.picks['door_to_living']).toEqual({ kind: 'doorway', id: 'door_to_living' });
            expect(result.picks['exit_to_town_map']).toEqual({ kind: 'doorway', id: 'exit_to_town_map' });

            // Exercise real pointer capture and browser touch handling on the canvas.
            const cameraState = () => page.evaluate(() => window.townStageVisualHarness?.cameraState());
            const before = await cameraState();
            await page.mouse.move(120, 300);
            await page.mouse.down();
            await page.mouse.move(200, 340);
            await page.mouse.up();
            const dragged = await cameraState();
            expect(dragged?.orbitYawOffset).toBeCloseTo(-0.36);
            expect(dragged?.orbitPitchOffset).toBeCloseTo(0.12);
            expect(dragged?.position.x).not.toEqual(before?.position.x);

            const cdp = await page.context().newCDPSession(page);
            await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 200, y: 340 }] });
            await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 120, y: 300 }] });
            await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
            await cdp.detach();
            const restored = await cameraState();
            expect(restored?.orbitYawOffset).toBeCloseTo(0);
            expect(restored?.orbitPitchOffset).toBeCloseTo(0);
            expect(restored?.position.x).toBeCloseTo(before?.position.x ?? 0);
          } else if (roomId === 'family_house_kitchen') {
            expect(result.picks['ta_fh_kitchen_kitchen']).toEqual({
              kind: 'item',
              id: 'ta_fh_kitchen_kitchen',
            });
          } else if (roomId === 'family_house_bedroom') {
            expect(result.picks['ta_fh_bedroom_bedroom']).toEqual({
              kind: 'item',
              id: 'ta_fh_bedroom_bedroom',
            });
          } else if (roomId === 'family_house_bathroom') {
            expect(result.picks['ta_fh_bathroom_bathroom']).toEqual({
              kind: 'item',
              id: 'ta_fh_bathroom_bathroom',
            });
          }
        }

        await page.evaluate(() => {
          const w = window as unknown as {
            townStageVisualHarness?: TownStageVisualHarness;
          };
          w.townStageVisualHarness?.dispose();
        });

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
