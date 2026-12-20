import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import type { Browser, Page } from 'playwright';
import { monitorPage, settle, VIEWPORTS } from './browser.ts';
import { checkpoints, names, type Checkpoint } from './house-cases.ts';

const phone = { width: 393, height: 852 };
const desktop = { width: 1280, height: 800 };
export const houseViewports = [phone, ...VIEWPORTS, desktop];
const sheet = process.env['COQUI_TOWN_CONTACT_SHEET_PATH'] ||
  join(import.meta.dirname, '..', 'playwright-report', 'town-contact-sheet.png');

type Panel = { label: string; png: string };
async function writeSheet(page: Page, panels: Panel[]) {
  assert.equal(panels.length, 6);
  const png = await page.evaluate(async (frames) => {
    const canvas = document.createElement('canvas');
    const gutter = 16;
    const labelHeight = 44;
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Missing canvas compositor');
    for (const [i, frame] of frames.entries()) {
      const image = new Image();
      image.src = 'data:image/png;base64,' + frame.png;
      await image.decode();
      const w = image.naturalWidth;
      const h = image.naturalHeight;
      if (i === 0) {
        canvas.width = 3 * (w + gutter) + gutter;
        canvas.height = 2 * (h + labelHeight + gutter) + gutter;
        ctx.fillStyle = '#0c1824';
        ctx.fillRect(0, 0, canvas.width, canvas.height);
      }
      const x = gutter + i % 3 * (w + gutter);
      const y = gutter + Math.floor(i / 3) * (h + gutter + labelHeight);
      ctx.font = 'bold 20px system-ui';
      ctx.fillStyle = '#ffbf44';
      ctx.fillText(String(i + 1).padStart(2, '0'), x, y + 27);
      ctx.fillStyle = '#f1f6fb';
      ctx.fillText(frame.label, x + 42, y + 27);
      ctx.drawImage(image, x, y + labelHeight);
    }
    return canvas.toDataURL('image/png').split(',')[1];
  }, panels);
  assert(png);
  await mkdir(dirname(sheet), { recursive: true });
  await writeFile(sheet, Buffer.from(png, 'base64'));
  console.log(`Family House contact sheet: ${sheet}`);
}

async function ready(page: Page, name: Checkpoint, held = false) {
  const step = held ? 'q7PutGlass' : checkpoints[name].step;
  await page.waitForFunction((expected) => {
    const qa = window.__HOUSE_QA__;
    if (qa?.errors.length) throw new Error(qa.errors.join('\n'));
    if (document.querySelector('.town-stage-fallback')) throw new Error('Stage failed to mount');
    return qa?.ready && qa.step === expected.step && qa.held === expected.held &&
      document.querySelector('.town-caption-card .noche-caption') !== null;
  }, { step, held }, { timeout: 20_000 });
  await page.evaluate(async () => { await document.fonts.ready; });
  await settle(page, 2); // React commit and ResizeObserver delivery after layout.
}

async function audit(page: Page) {
  return page.evaluate(() => {
    const result = window.__HOUSE_AUDIT__;
    if (!result) throw new Error('Missing production HUD evidence');
    return result;
  });
}

export async function runHouse(browser: Browser, url: string, directory: string) {
  // Let the real stage snap walks, camera and shutters using its reduced-motion path.
  const page = await browser.newPage({ viewport: phone, deviceScaleFactor: 1, reducedMotion: 'reduce' });
  const errors = await monitorPage(page, url);
  const panels: Panel[] = [];
  const results = [];
  const failures: string[] = [];
  try {
    for (const name of names) {
      try {
        await page.setViewportSize(phone);
        const response = await page.goto(`${url}/house.html?${name}`, { waitUntil: 'load' });
        assert(response?.ok());
        await ready(page, name);
        if (name === 'meaning') {
          await page.waitForFunction(
            () => (document.querySelector('.town-caption-card .noche-caption')?.textContent ?? '')
              .includes('Ven. Mira, la puerta. Toca la puerta.'),
            undefined,
            { timeout: 15_000 },
          );
          const door = page.locator('.noche-caption__word').filter({ hasText: /puerta/i }).first();
          await door.click({ timeout: 15_000 });
          await page.locator('.noche-popover__meaning').waitFor({ timeout: 15_000 });
          assert.match(await page.locator('.noche-popover__meaning').innerText(), /door/i);
        }
        if (name === 'glass') {
          const pickup = await audit(page);
          results.push({ name: 'pickup', viewport: phone, shot: null, ...pickup });
          await page.mouse.click(pickup.point.x, pickup.point.y);
          await ready(page, name, true);
          assert.match(await page.getByTestId('town-held-pill').innerText(), /vaso/i);
        }
        if (name === 'living') assert.equal(await page.locator('.town-room-plate__name').innerText(), 'La sala');
        for (const viewport of houseViewports) {
          if (viewport !== phone) {
            await page.setViewportSize(viewport);
            await ready(page, name, name === 'glass');
          }
          const shot = viewport === phone || viewport === desktop ? `house-${name}-${String(viewport.width)}.png` : null;
          if (shot) {
            const png = await page.screenshot({ path: join(directory, shot), scale: 'css' });
            if (viewport === phone) panels.push({ label: checkpoints[name].label, png: png.toString('base64') });
          }
          try {
            results.push({ name, viewport, shot, ...await audit(page) });
          } catch (error) {
            failures.push(`${name} at ${String(viewport.width)}: ${String(error)}`);
          }
          assert.deepEqual(await page.evaluate(() => window.__HOUSE_QA__?.errors), []);
          assert.deepEqual(errors, []);
        }
        console.log(`Family House: inspected ${name} at 393, 360, 390 and 1280 px`);
      } catch (error) {
        await page.screenshot({ path: join(directory, `failed-${name}.png`) }).catch(() => {});
        const state = await page.evaluate(() => window.__HOUSE_QA__).catch(() => null);
        throw new Error(`${name} ${JSON.stringify(page.viewportSize())}: ${String(error)}\n${JSON.stringify(state)}\n${errors.join('\n')}`,
          { cause: error });
      }
    }
    await writeSheet(page, panels);
  } finally {
    await page.close();
  }
  assert.deepEqual(errors, []);
  for (const { name, viewport, spatialIssues } of results) {
    for (const problem of spatialIssues) failures.push(`${name} at ${String(viewport.width)}: ${problem}`);
  }
  return { sheet, results, failures };
}
