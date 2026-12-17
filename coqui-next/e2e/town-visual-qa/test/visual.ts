import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Browser, Page } from 'playwright';
import type { Viewport } from './browser.ts';
import type { CORNERS } from './cases.ts';

type Corner = typeof CORNERS[number];
export const LIMITS = {
  blackBelowLuma: 12, whiteAboveLuma: 248,
  crushedBlackPercent: 6, blownWhitePercent: 4,
  minimumDynamicRange: 64, maximumMeanSaturation: 0.68,
  shadowMaximumLuma: 70, shadowChannelDifference: 5,
};

function imageUrl(png: Buffer) {
  return `data:image/png;base64,${png.toString('base64')}`;
}

// Pixel metrics from world-taste-check.mjs, using the same luma and thresholds.
async function measure(page: Page, src: string) {
  return page.evaluate(async ({ src, limits }) => {
    const image = new Image();
    image.src = src;
    await image.decode();
    const canvas = document.createElement('canvas');
    canvas.width = image.naturalWidth;
    canvas.height = image.naturalHeight;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    if (!ctx) throw new Error('Canvas 2D unavailable for measurements');
    ctx.drawImage(image, 0, 0);
    const pixels = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
    const count = pixels.length / 4;
    const lumas = new Uint32Array(count);
    let totalLuma = 0;
    let saturation = 0;
    let crushedBlack = 0;
    let blownWhite = 0;
    let shadowCount = 0;
    let shadowRed = 0;
    let shadowGreen = 0;
    let shadowBlue = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      const r = pixels[i] ?? 0;
      const g = pixels[i + 1] ?? 0;
      const b = pixels[i + 2] ?? 0;
      const weighted = 2126 * r + 7152 * g + 722 * b;
      const luma = weighted / 10_000;
      const max = Math.max(r, g, b);
      lumas[i / 4] = weighted;
      totalLuma += luma;
      saturation += max ? (max - Math.min(r, g, b)) / max : 0;
      if (luma < limits.blackBelowLuma) crushedBlack += 1;
      else if (luma > limits.whiteAboveLuma) blownWhite += 1;
      else if (luma <= limits.shadowMaximumLuma) {
        shadowCount += 1;
        shadowRed += r;
        shadowGreen += g;
        shadowBlue += b;
      }
    }
    lumas.sort();
    const percentile = (p: number) => (lumas[Math.ceil(p * count) - 1] ?? 0) / 10_000;
    const blueMinusRed = shadowCount ? (shadowBlue - shadowRed) / shadowCount : null;
    return {
      width: canvas.width, height: canvas.height, pixels: count,
      meanLuma: totalLuma / count, p5Luma: percentile(0.05), p95Luma: percentile(0.95),
      dynamicRange: percentile(0.95) - percentile(0.05),
      crushedBlackPercent: crushedBlack / count * 100, blownWhitePercent: blownWhite / count * 100,
      meanSaturation: saturation / count, shadowCount,
      shadowMeanRgb: shadowCount ? [shadowRed, shadowGreen, shadowBlue].map((sum) => sum / shadowCount) : null,
      blueMinusRed,
      shadowCast: blueMinusRed === null ? 'no samples'
        : blueMinusRed >= limits.shadowChannelDifference ? 'cool'
        : blueMinusRed <= -limits.shadowChannelDifference ? 'warm' : 'neutral',
    };
  }, { src, limits: LIMITS });
}

type Metrics = Awaited<ReturnType<typeof measure>>;
function flags(metrics: Metrics) {
  const readings = [];
  if (metrics.crushedBlackPercent > LIMITS.crushedBlackPercent) readings.push('Crushed blacks');
  if (metrics.blownWhitePercent > LIMITS.blownWhitePercent) readings.push('Blown whites');
  if (metrics.dynamicRange < LIMITS.minimumDynamicRange) readings.push('Flat dynamic range');
  if (metrics.meanSaturation > LIMITS.maximumMeanSaturation) readings.push('Oversaturation');
  return readings;
}

type Shot = {
  key: string; room: string; corner: Corner; file: string; png: Buffer; width: number; height: number;
};

export async function capture(page: Page, directory: string, room: string, corner: Corner, viewport: Viewport): Promise<Shot> {
  const file = `${String(viewport.width)}x${String(viewport.height)}-${room}-${corner}.png`;
  const png = await page.screenshot({ path: join(directory, file), type: 'png', scale: 'css' });
  return { key: `${String(viewport.width)}x${String(viewport.height)}/${room}/${corner}`, room, corner, file, png, ...viewport };
}

export async function writeContactSheet(page: Page, file: string, title: string,
  panels: readonly (readonly { png: Buffer; label: string }[])[]) {
  const rows = panels.map((row) => row.map(({ png, label }) => ({ src: imageUrl(png), label })));
  const data = await page.evaluate(async ({ rows, title }) => {
    const cardWidth = 166;
    const cardHeight = 365;
    const gap = 12;
    const header = 62;
    const caption = 28;
    const canvas = document.createElement('canvas');
    canvas.width = 4 * cardWidth + 5 * gap;
    canvas.height = header + rows.length * (cardHeight + caption + gap);
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Canvas 2D unavailable for contact sheet');
    ctx.fillStyle = '#1a222d';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.fillStyle = '#f4e7d4';
    ctx.font = '600 18px sans-serif';
    ctx.fillText(title, gap, 36);
    ctx.imageSmoothingQuality = 'high';
    for (const [row, tiles] of rows.entries()) {
      for (const [column, { src, label }] of tiles.entries()) {
        const image = new Image();
        image.src = src;
        await image.decode();
        const x = gap + column * (cardWidth + gap);
        const y = header + row * (cardHeight + caption + gap);
        const scale = Math.min(cardWidth / image.naturalWidth, cardHeight / image.naturalHeight);
        const width = image.naturalWidth * scale;
        const height = image.naturalHeight * scale;
        ctx.drawImage(image, x + (cardWidth - width) / 2, y + (cardHeight - height) / 2, width, height);
        ctx.font = '12px sans-serif';
        ctx.fillText(label, x, y + cardHeight + 18, cardWidth);
      }
    }
    return canvas.toDataURL('image/png').split(',')[1];
  }, { rows, title });
  assert(data, 'Contact sheet encoding failed');
  await writeFile(file, Buffer.from(data, 'base64'));
}

export async function reportVisual(browser: Browser, directory: string, shots: readonly Shot[]) {
  const page = await browser.newPage();
  const images = [];
  const sheets = [];
  try {
    for (const { png, ...shot } of shots) {
      const metrics = await measure(page, imageUrl(png));
      assert.equal(metrics.width, shot.width, `${shot.key} PNG width`);
      assert.equal(metrics.height, shot.height, `${shot.key} PNG height`);
      assert(metrics.dynamicRange > 0, `${shot.key} has no readable image`);
      images.push({ ...shot, metrics, flags: flags(metrics) });
    }
    for (const width of new Set(shots.map((shot) => shot.width))) {
      const group = shots.filter((shot) => shot.width === width);
      const rooms = [...new Set(group.map(({ room }) => room))];
      for (let index = 0; index < rooms.length; index += 6) {
        const batch = rooms.slice(index, index + 6);
        const file = `contact-${String(width)}-${String(1 + index / 6)}.png`;
        const panels = batch.map((id) => group.filter(({ room }) => room === id)
          .map(({ png, room, corner }) => ({ png, label: `${room} / ${corner}` })));
        await writeContactSheet(page, join(directory, file), `Coquí Town / ${String(width)} CSS px`, panels);
        sheets.push(file);
      }
    }
  } finally {
    await page.close();
  }
  return { images, sheets, limits: LIMITS };
}
