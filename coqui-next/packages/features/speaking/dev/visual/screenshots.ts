// Screenshots every scenario of the visual harness and checks the numbers the Flutter screens fix.
// Everything runs on fakes at $0. Any request that leaves this machine fails the run.
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { chromium, type Page } from 'playwright';
import { createServer } from 'vite';

const packageRoot = path.resolve(import.meta.dirname, '../..');
const outDir = path.join(packageRoot, 'test/screenshots');

const SCENARIOS = [
  'hablar-locked',
  'hablar-unlocked',
  'hablar-low',
  'hablar-empty',
  'call-live',
  'call-error',
  'call-done',
] as const;
const VIEWPORTS = [
  { width: 393, height: 852, scale: 2 },
  { width: 1280, height: 800, scale: 1 },
] as const;

const LOOPBACK = new Set(['127.0.0.1', 'localhost', '[::1]', '::1']);

interface Result {
  readonly label: string;
  readonly ok: boolean;
  readonly detail: string;
}

const results: Result[] = [];
const blocked: string[] = [];

function check(label: string, ok: boolean, detail: string): void {
  results.push({ label, ok, detail });
  process.stdout.write(`${ok ? 'PASS' : 'FAIL'}  ${label}: ${detail}\n`);
}

async function box(page: Page, selector: string) {
  return page.locator(selector).first().boundingBox();
}

async function assertScenario(page: Page, scenario: string, width: number, height: number): Promise<void> {
  const tag = `${scenario} ${String(width)}x${String(height)}`;

  const overflow = await page.evaluate(() => ({
    scroll: document.documentElement.scrollWidth,
    client: document.documentElement.clientWidth,
  }));
  check(`${tag} no horizontal overflow`, overflow.scroll <= overflow.client, `scrollWidth ${String(overflow.scroll)} <= ${String(overflow.client)}`);

  const text = await page.evaluate(() => document.body.innerText);
  check(`${tag} no "Danny" text`, !/danny/i.test(text), 'page text searched');

  const shellSelector = scenario.startsWith('hablar') ? '.coqui-speak-shell' : '.coqui-call-shell';
  const shell = await box(page, shellSelector);
  check(`${tag} column width <= 480`, shell !== null && shell.width <= 480, `${String(shell?.width)}px`);

  if (scenario.startsWith('hablar')) {
    const action = await box(page, '.coqui-speak-action-button');
    const gap = action === null ? -1 : height - (action.y + action.height);
    check(`${tag} action bottom >= 136px above viewport bottom`, gap >= 136, `${String(gap)}px`);
  }

  if (scenario === 'hablar-locked') {
    const count = await page.evaluate(() => {
      const element = document.querySelector('.coqui-speak-gate__count');
      if (element === null) return null;
      const style = getComputedStyle(element);
      const rect = element.getBoundingClientRect();
      return { fontSize: style.fontSize, zoom: style.zoom, height: rect.height };
    });
    const effective = count === null ? 0 : parseFloat(count.fontSize) * parseFloat(count.zoom);
    check(
      `${tag} gate count renders 48px on a 52px line`,
      count !== null && Math.abs(effective - 48) < 0.01 && Math.abs(count.height - 52) < 0.5,
      `computed font-size ${count?.fontSize ?? '?'} x zoom ${count?.zoom ?? '?'} = ${String(effective)}px, box ${String(count?.height)}px`,
    );
  }

  if (scenario === 'call-live' || scenario === 'call-error') {
    const close = await box(page, '[data-testid="call-close"] button');
    check(`${tag} close hit target 48x48`, close !== null && close.width === 48 && close.height === 48, `${String(close?.width)}x${String(close?.height)}`);
  }
  if (scenario === 'call-live') {
    const help = await box(page, '[data-testid="call-help"]');
    const visible = await page.locator('[data-testid="call-help"] button').isVisible();
    check(`${tag} Help width 90 and visible`, help !== null && help.width === 90 && visible, `${String(help?.width)}px, visible ${String(visible)}`);
  }
}

async function main(): Promise<void> {
  mkdirSync(outDir, { recursive: true });
  const server = await createServer({ configFile: path.join(packageRoot, 'vite.visual.config.ts') });
  await server.listen();
  const address = server.httpServer?.address();
  if (address === null || address === undefined || typeof address === 'string') throw new Error('no dev server address');
  const origin = `http://127.0.0.1:${String(address.port)}`;
  // The Playwright download when present, else the installed Chrome (or CHROME_PATH).
  const browser = await chromium.launch().catch(() =>
    process.env['CHROME_PATH'] !== undefined && process.env['CHROME_PATH'] !== ''
      ? chromium.launch({ executablePath: process.env['CHROME_PATH'] })
      : chromium.launch({ channel: 'chrome' }),
  );
  const written: string[] = [];
  try {
    for (const viewport of VIEWPORTS) {
      const context = await browser.newContext({
        viewport: { width: viewport.width, height: viewport.height },
        deviceScaleFactor: viewport.scale,
        reducedMotion: 'reduce',
      });
      await context.route('**/*', async (route) => {
        const url = new URL(route.request().url());
        if (LOOPBACK.has(url.hostname)) {
          await route.continue();
          return;
        }
        blocked.push(route.request().url());
        await route.abort();
      });
      for (const scenario of SCENARIOS) {
        const page = await context.newPage();
        const errors: string[] = [];
        page.on('pageerror', (error) => errors.push(error.message));
        await page.goto(`${origin}/?scenario=${scenario}`);
        await page.waitForSelector(`html[data-ready="${scenario}"]`, { timeout: 20000 });
        await page.evaluate(() => document.fonts.ready);
        const file = path.join(outDir, `${scenario}_${String(viewport.width)}x${String(viewport.height)}.png`);
        await page.screenshot({ path: file });
        written.push(file);
        await assertScenario(page, scenario, viewport.width, viewport.height);
        check(`${scenario} ${String(viewport.width)}x${String(viewport.height)} no page errors`, errors.length === 0, errors.join('; ') || 'none');
        await page.close();
      }
      await context.close();
    }
  } finally {
    await browser.close();
    await server.close();
  }
  check('no request left this machine', blocked.length === 0, blocked.length === 0 ? '0 non-loopback requests' : blocked.join(', '));
  process.stdout.write(`\n${String(written.length)} screenshots:\n${written.join('\n')}\n`);
  const failed = results.filter((result) => !result.ok);
  process.stdout.write(`${String(results.length - failed.length)} passed, ${String(failed.length)} failed\n`);
  if (failed.length > 0) process.exitCode = 1;
}

await main();
