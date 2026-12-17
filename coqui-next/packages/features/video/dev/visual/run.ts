/**
 * Visual proof run for the video screens. Start it with `pnpm test:visual` from this package.
 *
 * It serves the real screens through vite, opens them in headless Chromium with every network
 * request outside 127.0.0.1 refused, saves a PNG for each view at a phone and a desktop size, and
 * measures the layout. A failed measurement or a console or page error exits non-zero.
 *
 * Set COQUI_QA_CHROME to a Chromium or Chrome binary when the installed Playwright browser does
 * not match this repo's Playwright version.
 */
import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { chromium, type Browser, type Locator, type Page } from 'playwright';
import { createServer } from 'vite';

const HERE = dirname(fileURLToPath(import.meta.url));
const SHOTS = join(HERE, 'shots');
const HOST = '127.0.0.1';

interface Size {
  readonly width: number;
  readonly height: number;
  readonly phone: boolean;
}

const SIZES: readonly Size[] = [
  { width: 393, height: 852, phone: true },
  { width: 1280, height: 800, phone: false },
];

interface Metrics {
  readonly [key: string]: number | boolean | string | null | Rect;
}

interface Rect {
  readonly width: number;
  readonly height: number;
}

const failures: string[] = [];
const problems: string[] = [];
const metrics: Record<string, Metrics> = {};

function check(ok: boolean, message: string): void {
  if (!ok) failures.push(message);
}

async function launch(): Promise<Browser> {
  const executablePath = process.env['COQUI_QA_CHROME'];
  if (executablePath) return chromium.launch({ executablePath });
  return chromium.launch();
}

function isLocal(url: string): boolean {
  if (url.startsWith('data:') || url.startsWith('blob:') || url.startsWith('about:')) return true;
  try {
    const parsed = new URL(url);
    return parsed.hostname === HOST || parsed.hostname === 'localhost';
  } catch {
    return false;
  }
}

async function measure(page: Page): Promise<Metrics> {
  return page.evaluate(() => {
    const slot = document.querySelector<HTMLElement>('[data-testid="harness-slot"]');
    const rectOf = (selector: string) => {
      const el = document.querySelector<HTMLElement>(selector);
      if (el === null) return null;
      const box = el.getBoundingClientRect();
      return { width: Math.round(box.width * 100) / 100, height: Math.round(box.height * 100) / 100 };
    };
    let lastBottom = 0;
    if (slot !== null) {
      for (const el of slot.querySelectorAll<HTMLElement>('*')) {
        const box = el.getBoundingClientRect();
        if (box.height > 0 && box.width > 0) lastBottom = Math.max(lastBottom, box.bottom);
      }
    }
    return {
      innerWidth: window.innerWidth,
      innerHeight: window.innerHeight,
      horizontalOverflow:
        document.documentElement.scrollWidth > document.documentElement.clientWidth ||
        (slot !== null && slot.scrollWidth > slot.clientWidth),
      slotScrollTop: slot === null ? 0 : slot.scrollTop,
      slotScrollMax: slot === null ? 0 : slot.scrollHeight - slot.clientHeight,
      windowScrollY: window.scrollY,
      lastElementBottom: Math.round(lastBottom * 100) / 100,
      playerFrame: rectOf('[data-testid="video-player"]'),
      cueList: rectOf('[data-testid="transcript-list"]'),
    };
  });
}

async function scrollSlotToBottom(page: Page): Promise<void> {
  await page.evaluate(() => {
    const slot = document.querySelector<HTMLElement>('[data-testid="harness-slot"]');
    if (slot !== null) slot.scrollTop = slot.scrollHeight;
  });
  await page.waitForTimeout(200);
}

async function shoot(page: Page, name: string, size: Size): Promise<Metrics> {
  const key = `${name}-${String(size.width)}x${String(size.height)}`;
  await page.screenshot({ path: join(SHOTS, `${key}.png`) });
  const result = await measure(page);
  metrics[key] = result;
  check(result['horizontalOverflow'] !== true, `${key}: horizontal overflow`);
  return result;
}

async function tapOrClick(locator: Locator, size: Size): Promise<void> {
  if (size.phone) await locator.tap();
  else await locator.click();
}

async function capture(browser: Browser, origin: string, size: Size): Promise<void> {
  const context = await browser.newContext({
    viewport: { width: size.width, height: size.height },
    deviceScaleFactor: 1,
    isMobile: size.phone,
    hasTouch: size.phone,
    reducedMotion: 'reduce',
  });
  await context.route('**/*', (route) => {
    if (isLocal(route.request().url())) return route.continue();
    return route.abort();
  });

  const open = async (screen: string, ready: string): Promise<Page> => {
    const page = await context.newPage();
    page.on('pageerror', (error) => problems.push(`pageerror ${screen}: ${error.message}`));
    page.on('console', (message) => {
      if (message.type() !== 'error') return;
      if (!isLocal(message.location().url)) return;
      problems.push(`console ${screen}: ${message.text()}`);
    });
    await page.goto(`${origin}/index.html?screen=${screen}`);
    await page.locator(ready).first().waitFor({ state: 'visible', timeout: 20_000 });
    await page.waitForTimeout(600);
    return page;
  };

  // The shelf, then its link field.
  const shelf = await open('shelf', '[data-testid="videos-list"]');
  await shoot(shelf, 'shelf', size);
  await scrollSlotToBottom(shelf);
  const shelfBottom = await shoot(shelf, 'shelf-bottom', size);
  const slotEnd = Number(shelfBottom['innerHeight']);
  const contentEnd = Number(shelfBottom['lastElementBottom']);
  check(
    contentEnd <= slotEnd + 0.5,
    `shelf-bottom ${String(size.width)}: content ends at ${String(contentEnd)}, below the ${String(slotEnd)}px window`,
  );
  await shelf.evaluate(() => {
    const slot = document.querySelector<HTMLElement>('[data-testid="harness-slot"]');
    if (slot !== null) slot.scrollTop = 0;
  });
  await shelf.locator('[data-testid="videos-link"]').focus();
  await shelf.waitForTimeout(300);
  await shoot(shelf, 'link', size);
  await shelf.locator('[data-testid="videos-link"]').fill('hello');
  await shelf.locator('[data-testid="videos-open-wrap"] button').click();
  await shelf.locator('[data-testid="videos-line"]').waitFor({ state: 'visible' });
  await shelf.waitForTimeout(300);
  await shoot(shelf, 'link-error', size);
  await shelf.close();

  // A long saved title must stay left of its Remove button.
  const saved = await open('shelf-saved', '[data-testid^="videos-saved-video-"]');
  const edges = await saved.evaluate(() => {
    const title = document.querySelector<HTMLElement>('[data-testid^="videos-saved-video-"] .coqui-video-ellipsis');
    const remove = document.querySelector<HTMLElement>('[data-testid^="videos-remove-video-"]');
    if (title === null || remove === null) return null;
    return {
      titleRight: title.getBoundingClientRect().right,
      removeLeft: remove.getBoundingClientRect().left,
      clipped: title.scrollWidth > title.clientWidth,
    };
  });
  await shoot(saved, 'shelf-saved', size);
  metrics[`saved-title-${String(size.width)}x${String(size.height)}`] = {
    titleRight: edges?.titleRight ?? -1,
    removeLeft: edges?.removeLeft ?? -1,
    ellipsized: edges?.clipped ?? false,
  };
  check(
    edges !== null && edges.titleRight <= edges.removeLeft + 0.5,
    `shelf-saved ${String(size.width)}: title ends at ${String(edges?.titleRight)}, over Remove at ${String(edges?.removeLeft)}`,
  );
  await saved.close();

  // The playlist.
  const playlist = await open('playlist', '[data-testid^="playlist-"]');
  await shoot(playlist, 'playlist', size);
  await scrollSlotToBottom(playlist);
  await shoot(playlist, 'playlist-bottom', size);
  await playlist.close();

  // The player, a tapped word, and the auto-scroll check.
  const player = await open('player', '[data-testid="transcript-line-0"]');
  const playerMetrics = await shoot(player, 'player', size);
  const frame = playerMetrics['playerFrame'] as Rect | null;
  const cueList = playerMetrics['cueList'] as Rect | null;
  const key = `${String(size.width)}x${String(size.height)}`;
  check(frame !== null, `player ${key}: no player frame`);
  if (frame !== null) {
    const want = size.phone ? { width: 393, height: 221 } : { width: 597, height: 336 };
    check(
      Math.round(frame.width) === want.width && Math.round(frame.height) === want.height,
      `player ${key}: frame is ${String(frame.width)}x${String(frame.height)}, want ${String(want.width)}x${String(want.height)}`,
    );
  }
  check(cueList !== null && Math.round(cueList.height) === 260, `player ${key}: cue list is ${String(cueList?.height)} high, want 260`);

  await scrollSlotToBottom(player);
  await shoot(player, 'player-bottom', size);
  await player.evaluate(() => {
    const slot = document.querySelector<HTMLElement>('[data-testid="harness-slot"]');
    if (slot !== null) slot.scrollTop = 0;
  });

  const listScrollTop = (): Promise<number> =>
    player.evaluate(
      () => document.querySelector<HTMLElement>('[data-testid="transcript-list"]')?.scrollTop ?? -1,
    );
  const before = await measure(player);
  const listBefore = await listScrollTop();
  await player.evaluate(() => {
    window.dispatchEvent(new CustomEvent('harness-seek', { detail: 157 }));
  });
  // The cue that starts at 2:35 must become the active one.
  await player.waitForFunction(() => {
    const row = document.querySelector('[data-testid^="transcript-line-"][data-active="true"]');
    return row?.querySelector('[data-testid^="transcript-time-"]')?.textContent === '2:35';
  });
  await player.waitForTimeout(600);
  const after = await measure(player);
  const listAfter = await listScrollTop();
  const inside = await player.evaluate(() => {
    const list = document.querySelector<HTMLElement>('[data-testid="transcript-list"]');
    const row = document.querySelector<HTMLElement>('[data-testid^="transcript-line-"][data-active="true"]');
    if (list === null || row === null) return false;
    const box = list.getBoundingClientRect();
    const at = row.getBoundingClientRect();
    return at.top >= box.top - 0.5 && at.bottom <= box.bottom + 0.5;
  });
  metrics[`auto-scroll-${key}`] = {
    slotScrollTopBefore: Number(before['slotScrollTop']),
    slotScrollTopAfter: Number(after['slotScrollTop']),
    windowScrollYBefore: Number(before['windowScrollY']),
    windowScrollYAfter: Number(after['windowScrollY']),
    listScrollTopBefore: listBefore,
    listScrollTopAfter: listAfter,
    activeCueInsideList: inside,
  };
  check(listAfter > listBefore, `player ${key}: the cue list did not scroll (${String(listBefore)} to ${String(listAfter)})`);
  check(inside, `player ${key}: the active cue is outside the visible list`);
  check(
    before['slotScrollTop'] === after['slotScrollTop'] && before['windowScrollY'] === after['windowScrollY'],
    `player ${key}: the page scrolled when the active line moved`,
  );
  await player.evaluate(() => {
    window.dispatchEvent(new CustomEvent('harness-seek', { detail: 43 }));
  });
  await player.waitForTimeout(800);

  const word = player.locator('[data-testid^="transcript-word-"]', { hasText: /^Necesito/ }).first();
  await tapOrClick(word, size);
  await player.waitForTimeout(600);
  await shoot(player, 'word', size);
  await player.close();
  await context.close();
}

/** The pinned remove-subtitles sheet must sit entirely below the pinned player. */
async function captureSheet(browser: Browser, origin: string, width: number, height: number): Promise<void> {
  const key = `${String(width)}x${String(height)}`;
  const context = await browser.newContext({
    viewport: { width, height },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true,
    reducedMotion: 'reduce',
  });
  await context.route('**/*', (route) => {
    if (isLocal(route.request().url())) return route.continue();
    return route.abort();
  });
  const page = await context.newPage();
  page.on('pageerror', (error) => problems.push(`pageerror player-remove: ${error.message}`));
  page.on('console', (message) => {
    if (message.type() !== 'error' || !isLocal(message.location().url)) return;
    problems.push(`console player-remove: ${message.text()}`);
  });
  await page.goto(`${origin}/index.html?screen=player-remove`);
  await page.locator('[data-testid="transcript-remove"]').waitFor({ state: 'visible', timeout: 20_000 });
  await page.waitForTimeout(600);
  await page.locator('[data-testid="transcript-remove"]').tap();
  await page.locator('[data-testid="transcript-remove-sheet"]').waitFor({ state: 'visible' });
  await page.waitForTimeout(300);
  await page.screenshot({ path: join(SHOTS, `player-remove-${key}.png`) });
  const boxes = await page.evaluate(() => {
    const rect = (selector: string) => document.querySelector<HTMLElement>(selector)?.getBoundingClientRect();
    const sheet = rect('[data-testid="transcript-remove-sheet"]');
    const frame = rect('[data-testid="video-player"]');
    const cancel = rect('[data-testid="transcript-remove-cancel"]');
    const focused = document.activeElement?.getAttribute('data-testid') ?? null;
    return {
      sheetTop: sheet?.top ?? -1,
      sheetBottom: sheet?.bottom ?? -1,
      frameBottom: frame?.bottom ?? -1,
      cancelBottom: cancel?.bottom ?? -1,
      focused,
      innerHeight: window.innerHeight,
    };
  });
  metrics[`remove-sheet-${key}`] = boxes;
  check(boxes.sheetTop >= boxes.frameBottom - 0.5, `remove sheet ${key}: top ${String(boxes.sheetTop)} is over the player (bottom ${String(boxes.frameBottom)})`);
  check(boxes.sheetBottom <= boxes.innerHeight + 0.5, `remove sheet ${key}: bottom ${String(boxes.sheetBottom)} is below the window`);
  check(boxes.focused === 'transcript-remove-cancel', `remove sheet ${key}: focus is on ${String(boxes.focused)}, want Cancel`);
  await page.keyboard.press('Escape');
  await page.locator('[data-testid="transcript-remove-sheet"]').waitFor({ state: 'detached' });
  const restored = await page.evaluate(() => document.activeElement?.getAttribute('data-testid') ?? null);
  check(restored === 'transcript-remove', `remove sheet ${key}: focus returned to ${String(restored)}, want the Remove subtitles trigger`);
  await context.close();
}

await mkdir(SHOTS, { recursive: true });
const server = await createServer({
  root: HERE,
  configFile: false,
  plugins: [react()],
  logLevel: 'error',
  server: { host: HOST, port: 0, strictPort: false },
});
await server.listen();
const address = server.httpServer?.address();
assert(address !== null && address !== undefined && typeof address === 'object', 'vite did not start');
const origin = `http://${HOST}:${String(address.port)}`;

const browser = await launch();
try {
  for (const size of SIZES) await capture(browser, origin, size);
  await captureSheet(browser, origin, 393, 852);
  await captureSheet(browser, origin, 393, 480);
} finally {
  await browser.close();
  await server.close();
}

await writeFile(join(SHOTS, 'metrics.json'), `${JSON.stringify(metrics, null, 2)}\n`);
for (const line of problems) console.error(line);
for (const line of failures) console.error(`FAIL ${line}`);
if (problems.length > 0 || failures.length > 0) process.exit(1);
console.log(`visual run ok: ${String(Object.keys(metrics).length)} measurements in ${SHOTS}`);
