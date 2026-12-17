// Screenshots every scenario of the visual harness and checks the numbers the Flutter screens fix.
// Everything runs on fakes at $0. Any request that leaves this machine fails the run.
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { chromium, type Browser, type BrowserContext, type BrowserContextOptions, type Page } from 'playwright';
import { createServer } from 'vite';

const packageRoot = path.resolve(import.meta.dirname, '../..');
const outDir = path.join(packageRoot, 'test/screenshots');

const SCENARIOS = [
  'hablar-locked',
  'hablar-unlocked',
  'hablar-low',
  'hablar-empty',
  'call-live',
  'call-long',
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

  if (scenario === 'call-live' || scenario === 'call-long' || scenario === 'call-error') {
    const close = await box(page, '[data-testid="call-close"] button');
    check(`${tag} close hit target 48x48`, close !== null && close.width === 48 && close.height === 48, `${String(close?.width)}x${String(close?.height)}`);

    const closeCallCount = await page.getByRole('button', { name: 'Close call' }).count();
    const closeStoryCount = await page.getByRole('button', { name: 'Close story' }).count();
    check(
      `${tag} close button accessible name`,
      closeCallCount === 1 && closeStoryCount === 0,
      `Close call=${String(closeCallCount)}, Close story=${String(closeStoryCount)}`,
    );

    const regionCount = await page.getByRole('region', { name: 'Call Juan' }).count();
    check(`${tag} Call Juan landmark`, regionCount === 1, `count=${String(regionCount)}`);
  }

  if (scenario === 'call-live' || scenario === 'call-long') {
    const help = await box(page, '[data-testid="call-help"]');
    const visible = await page.locator('[data-testid="call-help"] button').isVisible();
    check(`${tag} Help width 90 and visible`, help !== null && help.width === 90 && visible, `${String(help?.width)}px, visible ${String(visible)}`);
  }

  if (scenario === 'call-long') {
    const docScroll = await page.evaluate(() => ({
      scrollHeight: document.documentElement.scrollHeight,
      clientHeight: document.documentElement.clientHeight,
    }));
    check(
      `${tag} document does not expand past viewport`,
      docScroll.scrollHeight <= height,
      `doc scrollHeight ${String(docScroll.scrollHeight)} <= ${String(height)}`,
    );

    const close = await box(page, '[data-testid="call-close"] button');
    const micStage = await box(page, '[data-testid="call-mic-stage"]');
    const help = await box(page, '[data-testid="call-help"]');
    check(
      `${tag} close stays near top`,
      close !== null && close.y >= 0 && close.y <= 16,
      `close.y=${String(close?.y)}`,
    );
    check(
      `${tag} mic and help stay on screen`,
      micStage !== null && help !== null && micStage.y + micStage.height <= height && help.y + help.height <= height,
      `mic bottom=${String(micStage ? micStage.y + micStage.height : '?')}, help bottom=${String(help ? help.y + help.height : '?')} <= ${String(height)}`,
    );

    const scrollCheck = await page.evaluate(() => {
      const transcript = document.querySelector<HTMLElement>('.coqui-call-transcript');
      const closeBtn = document.querySelector('[data-testid="call-close"] button');
      const helpBtn = document.querySelector('[data-testid="call-help"] button');
      if (transcript === null || closeBtn === null || helpBtn === null) {
        return null;
      }
      const beforeCloseTop = closeBtn.getBoundingClientRect().top;
      const beforeHelpBottom = helpBtn.getBoundingClientRect().bottom;
      const scrollHeight = transcript.scrollHeight;
      const clientHeight = transcript.clientHeight;
      transcript.scrollTop = scrollHeight;
      const afterScrollTop = transcript.scrollTop;
      const afterCloseTop = closeBtn.getBoundingClientRect().top;
      const afterHelpBottom = helpBtn.getBoundingClientRect().bottom;
      transcript.scrollTop = 0;
      return {
        scrollHeight,
        clientHeight,
        afterScrollTop,
        closeDelta: Math.abs(afterCloseTop - beforeCloseTop),
        helpDelta: Math.abs(afterHelpBottom - beforeHelpBottom),
      };
    });
    check(
      `${tag} transcript scrolls internally without moving chrome`,
      scrollCheck !== null &&
        scrollCheck.scrollHeight > scrollCheck.clientHeight &&
        scrollCheck.afterScrollTop > 0 &&
        scrollCheck.closeDelta < 0.5 &&
        scrollCheck.helpDelta < 0.5,
      scrollCheck === null
        ? 'missing elements'
        : `scrollHeight=${String(scrollCheck.scrollHeight)} > clientHeight=${String(scrollCheck.clientHeight)}, scrollTop=${String(scrollCheck.afterScrollTop)}, closeDelta=${String(scrollCheck.closeDelta)}, helpDelta=${String(scrollCheck.helpDelta)}`,
    );
  }

  if (scenario === 'call-error') {
    const arrival = await box(page, '.coqui-call-arrival');
    check(
      `${tag} error arrival top-aligned under top bar`,
      arrival !== null && Math.abs(arrival.y - 88) <= 2,
      `arrival.y=${String(arrival?.y)} (expected ~88)`,
    );
  }
}

async function createLoopbackContext(browser: Browser, options: BrowserContextOptions): Promise<BrowserContext> {
  const context = await browser.newContext(options);
  await context.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (LOOPBACK.has(url.hostname)) {
      await route.continue();
      return;
    }
    blocked.push(route.request().url());
    await route.abort();
  });
  return context;
}

function isZeroDuration(duration: string): boolean {
  return duration.split(',').every((part) => {
    const trimmed = part.trim();
    return trimmed === '0s' || trimmed === '0ms';
  });
}

async function verifyServiceReducedMotion(browser: Browser, origin: string): Promise<void> {
  const context = await createLoopbackContext(browser, {
    viewport: { width: 393, height: 852 },
    deviceScaleFactor: 2,
    reducedMotion: 'no-preference',
  });
  try {
    // 1. hablar-locked: service reduceMotion=1 vs default motion
    const gateReducedPage = await context.newPage();
    await gateReducedPage.goto(`${origin}/?scenario=hablar-locked&reduceMotion=1`);
    await gateReducedPage.waitForSelector('html[data-ready="hablar-locked"]', { timeout: 20000 });
    const gateReduced = await gateReducedPage.evaluate(() => {
      const el = document.querySelector('.coqui-speak-gate__fill');
      if (el === null) return null;
      const style = getComputedStyle(el);
      return { duration: style.transitionDuration, property: style.transitionProperty };
    });
    check(
      'service reduceMotion=1 disables gate fill transition under OS motion',
      gateReduced !== null && (isZeroDuration(gateReduced.duration) || gateReduced.property === 'none'),
      `duration=${gateReduced?.duration ?? '?'}, property=${gateReduced?.property ?? '?'}`,
    );
    await gateReducedPage.close();

    const gateNormalPage = await context.newPage();
    await gateNormalPage.goto(`${origin}/?scenario=hablar-locked`);
    await gateNormalPage.waitForSelector('html[data-ready="hablar-locked"]', { timeout: 20000 });
    const gateNormal = await gateNormalPage.evaluate(() => {
      const el = document.querySelector('.coqui-speak-gate__fill');
      if (el === null) return null;
      const style = getComputedStyle(el);
      return { duration: style.transitionDuration, property: style.transitionProperty };
    });
    check(
      'default motion keeps gate fill transition under OS motion',
      gateNormal !== null && !isZeroDuration(gateNormal.duration) && gateNormal.property !== 'none',
      `duration=${gateNormal?.duration ?? '?'}, property=${gateNormal?.property ?? '?'}`,
    );
    await gateNormalPage.close();

    // 2. call-live: service reduceMotion=1 vs default motion
    const callReducedPage = await context.newPage();
    await callReducedPage.goto(`${origin}/?scenario=call-live&reduceMotion=1`);
    await callReducedPage.waitForSelector('html[data-ready="call-live"]', { timeout: 20000 });
    const callReduced = await callReducedPage.evaluate(() => {
      const help = document.querySelector('[data-testid="call-help"]');
      const bars = Array.from(document.querySelectorAll('.noche-mic__bar'));
      const rises = Array.from(document.querySelectorAll('.coqui-call-rise'));
      const helpStyle = help === null ? null : getComputedStyle(help);
      return {
        helpDuration: helpStyle?.transitionDuration ?? null,
        helpProperty: helpStyle?.transitionProperty ?? null,
        barCount: bars.length,
        barAnims: bars.map((el) => getComputedStyle(el).animationName),
        riseCount: rises.length,
        riseAnims: rises.map((el) => getComputedStyle(el).animationName),
      };
    });
    check(
      'service reduceMotion=1 disables Help transition, mic bars, and rise animations under OS motion',
      callReduced.helpDuration !== null &&
        (isZeroDuration(callReduced.helpDuration) || callReduced.helpProperty === 'none') &&
        callReduced.barCount > 0 &&
        callReduced.barAnims.every((name) => name === 'none') &&
        callReduced.riseCount > 0 &&
        callReduced.riseAnims.every((name) => name === 'none'),
      `help=${callReduced.helpDuration ?? '?'}/${callReduced.helpProperty ?? '?'}, bars=${String(callReduced.barCount)} [${callReduced.barAnims.join(',')}], rises=${String(callReduced.riseCount)} [${callReduced.riseAnims.join(',')}]`,
    );
    await callReducedPage.close();

    const callNormalPage = await context.newPage();
    await callNormalPage.goto(`${origin}/?scenario=call-live`);
    await callNormalPage.waitForSelector('html[data-ready="call-live"]', { timeout: 20000 });
    const callNormal = await callNormalPage.evaluate(() => {
      const help = document.querySelector('[data-testid="call-help"]');
      const bars = Array.from(document.querySelectorAll('.noche-mic__bar'));
      const helpStyle = help === null ? null : getComputedStyle(help);
      return {
        helpDuration: helpStyle?.transitionDuration ?? null,
        helpProperty: helpStyle?.transitionProperty ?? null,
        barCount: bars.length,
        barAnims: bars.map((el) => getComputedStyle(el).animationName),
      };
    });
    check(
      'default motion keeps Help transition and noche-mic-bar animation under OS motion',
      callNormal.helpDuration !== null &&
        !isZeroDuration(callNormal.helpDuration) &&
        callNormal.helpProperty !== 'none' &&
        callNormal.barCount > 0 &&
        callNormal.barAnims.every((name) => name === 'noche-mic-bar'),
      `help=${callNormal.helpDuration ?? '?'}/${callNormal.helpProperty ?? '?'}, bars=${String(callNormal.barCount)} [${callNormal.barAnims.join(',')}]`,
    );
    await callNormalPage.close();
  } finally {
    await context.close();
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
      const context = await createLoopbackContext(browser, {
        viewport: { width: viewport.width, height: viewport.height },
        deviceScaleFactor: viewport.scale,
        reducedMotion: 'reduce',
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
    await verifyServiceReducedMotion(browser, origin);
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
