// @vitest-environment node
import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import type { Server } from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { chromium, type Browser, type Page } from 'playwright';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { buildProbe, findChrome, onCi, serveSite } from './helpers.ts';

const chrome = findChrome();
if (chrome === undefined && onCi) throw new Error('Chrome is required when CI is set: install it or set CHROME_PATH');
const suite = chrome === undefined ? describe.skip : describe;
if (chrome === undefined) console.warn('review browser test skipped: no Chrome found (set CHROME_PATH)');

const shots = process.env['REVIEW_SCREENSHOTS'] === '1';
const shotDir = path.join(import.meta.dirname, '..', 'screenshots');
const viewports = [{ width: 393, height: 852 }, { width: 1280, height: 800 }] as const;

type Step = (page: Page) => Promise<void>;

const pictures = (page: Page) => page.locator('button[aria-label^="Picture"]');
const enabledPictures = (page: Page) => page.locator('button[aria-label^="Picture"]:not([disabled])');

async function imageNames(page: Page): Promise<string[]> {
  return pictures(page).evaluateAll((buttons) => buttons.map((button) =>
    decodeURIComponent(button.querySelector('img')?.getAttribute('src') ?? '')));
}

async function start(page: Page): Promise<void> {
  await page.getByTestId('review-start-disc').click();
}

/** Touches the right picture of a ¿Cuál? round (the wrong one is "other"). */
async function answerRight(page: Page): Promise<void> {
  await enabledPictures(page).first().waitFor();
  const names = await imageNames(page);
  const right = names.findIndex((name) => !name.includes('>other<'));
  await pictures(page).nth(right).click();
}

async function touchWrong(page: Page): Promise<void> {
  await enabledPictures(page).first().waitFor();
  const names = await imageNames(page);
  await pictures(page).nth(names.findIndex((name) => name.includes('>other<'))).click();
}

async function next(page: Page): Promise<void> {
  await page.getByRole('button', { name: 'Next' }).click();
}

/** Plays the three scored words that come before the first bonus round. */
async function toBonus(page: Page, kind: string): Promise<void> {
  await start(page);
  for (let round = 0; round < 3; round++) {
    await answerRight(page);
    await next(page);
  }
  await page.locator(`.rv-round[data-kind="${kind}"]`).waitFor();
}

const pause = (page: Page) => page.waitForTimeout(250);

interface Case {
  readonly name: string;
  readonly state: string;
  /** How many dashes the bar has; none when it has none. */
  readonly dashes?: number;
  readonly steps?: Step;
}

const cases: readonly Case[] = [
  { name: 'start', state: 'start', dashes: 6 },
  { name: 'start-card', state: 'start-card', dashes: 4 },
  { name: 'cual', state: 'scored', dashes: 6, steps: async (page) => { await start(page); await enabledPictures(page).first().waitFor(); } },
  { name: 'cual-wrong', state: 'scored', dashes: 6, steps: async (page) => {
    await start(page);
    await touchWrong(page);
    await page.locator('button[aria-label$="touch to correct"]').waitFor();
  } },
  { name: 'reveal', state: 'scored', dashes: 6, steps: async (page) => {
    await start(page);
    await answerRight(page);
    await page.getByRole('button', { name: 'Next' }).waitFor();
  } },
  { name: 'hear', state: 'hear', dashes: 6, steps: async (page) => {
    await toBonus(page, 'hear');
    await page.locator('.rv-tile:not([disabled])').first().waitFor();
  } },
  { name: 'meaning', state: 'meaning', dashes: 4, steps: async (page) => {
    await start(page);
    await page.locator('[data-testid="meaning-prompt"]').waitFor();
    await page.locator('.rv-tile:not([disabled])').first().waitFor();
  } },
  { name: 'build', state: 'build', dashes: 6, steps: async (page) => {
    await toBonus(page, 'build');
    const bank = page.locator('.rv-bank .rv-tile:not([disabled])');
    await bank.first().waitFor();
    const order = await page.locator('.rv-tray-measure .rv-tile').allInnerTexts();
    const texts = await bank.allInnerTexts();
    // One tile goes on the line, then a wrong one flashes: the mid-way look of the Flutter golden.
    await bank.nth(texts.findIndex((text) => text === order[0])).click();
    await pause(page);
    const rest = page.locator('.rv-bank .rv-tile:not([disabled])');
    const left = await rest.allInnerTexts();
    await rest.nth(left.findIndex((text) => text !== order[1])).click();
    await page.locator('.rv-bank .rv-tile[data-mark="wrong"]').waitFor();
  } },
  { name: 'match', state: 'match', dashes: 6, steps: async (page) => {
    await toBonus(page, 'match');
    await page.locator('.rv-match-row .rv-tile[data-variant="speaker"]:not([disabled])').first().waitFor();
    await page.locator('.rv-match-row .rv-tile[data-variant="speaker"]').first().click();
    await pause(page);
  } },
  { name: 'where', state: 'where', dashes: 6, steps: async (page) => {
    await toBonus(page, 'where');
    await enabledPictures(page).first().waitFor();
  } },
  { name: 'say', state: 'say', dashes: 6, steps: async (page) => {
    await toBonus(page, 'say');
    await page.getByTestId('review-skip-speaking').waitFor();
  } },
  { name: 'end', state: 'end', dashes: 1, steps: async (page) => {
    await start(page);
    await answerRight(page);
    await next(page);
    await page.getByTestId('review-end-action').waitFor();
    await pause(page);
  } },
  { name: 'empty', state: 'empty' },
  { name: 'empty-back', state: 'empty-back' },
  { name: 'unavailable', state: 'unavailable' },
];


interface Role {
  /** Flutter NocheType name, for the message. */
  readonly role: string;
  readonly selector: string;
  readonly size: number;
  readonly line: number;
  readonly weight: number;
}

/** The type each review text takes, from Flutter's `NocheType` (noche_tokens.dart) and its use in feature_review. */
const roleChecks: readonly { readonly name: string; readonly roles: readonly Role[] }[] = [
  { name: 'start', roles: [
    { role: 'pageTitle', selector: '.rv-text h1', size: 24, line: 24, weight: 700 },
    { role: 'bodyLarge', selector: '.rv-text p', size: 16, line: 24, weight: 500 },
  ] },
  { name: 'cual', roles: [
    { role: 'bodyLarge (instruction)', selector: '.rv-instruction-text p', size: 16, line: 24, weight: 500 },
  ] },
  { name: 'hear', roles: [
    { role: 'button (streak chip)', selector: '.rv-streak-chip', size: 14, line: 14, weight: 600 },
  ] },
  { name: 'reveal', roles: [
    { role: 'lessonPrompt', selector: '[data-testid="reveal"] .rv-lit', size: 18, line: 24, weight: 500 },
  ] },
  { name: 'meaning', roles: [
    { role: 'pageTitle (prompt)', selector: '.rv-prompt-word', size: 24, line: 24, weight: 700 },
    { role: 'row (tile)', selector: '.rv-tile-label', size: 18, line: 24, weight: 600 },
  ] },
  { name: 'say', roles: [
    { role: 'transcriptNow', selector: '.rv-say-card .rv-lit', size: 24, line: 32, weight: 700 },
    { role: 'rowTitle (pill)', selector: '.rv-say-pill', size: 16, line: 20, weight: 700 },
    { role: 'body (label)', selector: '.rv-say-label', size: 14, line: 20, weight: 500 },
  ] },
  { name: 'end', roles: [
    { role: 'pageTitle', selector: '.rv-text h1, h1', size: 24, line: 24, weight: 700 },
    { role: 'bodyLarge (summary)', selector: '.rv-end-summary', size: 16, line: 24, weight: 500 },
    { role: 'row (heading)', selector: 'h2', size: 18, line: 24, weight: 600 },
  ] },
];

suite('the review screen in headless Chrome', () => {
  let dir = '';
  let server: Server | undefined;
  let port = 0;
  let browser: Browser | undefined;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), 'review-probe-'));
    const served = await serveSite(await buildProbe(dir));
    server = served.server;
    port = served.port;
    browser = await chromium.launch({ executablePath: chrome ?? '', args: onCi ? ['--no-sandbox'] : [] });
    if (shots) mkdirSync(shotDir, { recursive: true });
  }, 180_000);

  afterAll(async () => {
    await browser?.close();
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  }, 60_000);

  for (const viewport of viewports) {
    describe(`${String(viewport.width)} by ${String(viewport.height)}`, () => {
      it('draws a divider below the last word only when the card has a more-words note', async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport });
        try {
          const page = await context.newPage();
          for (const [state, note] of [['short-start-card', false], ['start-card', true]] as const) {
            await page.goto(`http://127.0.0.1:${String(port)}/?state=${state}`);
            const card = page.getByTestId('review-start-card');
            const widths = await card.locator('li:last-child').evaluate((row) => ({
              last: getComputedStyle(row).borderBlockEndWidth,
              previous: row.previousElementSibling ? getComputedStyle(row.previousElementSibling).borderBlockEndWidth : null,
            }));
            expect(await card.locator('.rv-more').count()).toBe(note ? 1 : 0);
            expect(widths).toEqual({ last: note ? '1px' : '0px', previous: '1px' });
          }
        } finally {
          await context.close();
        }
      }, 60_000);

      it('keeps the slot that holds Next in the same place when a round is answered', async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
        try {
          const page = await context.newPage();
          await page.goto(`http://127.0.0.1:${String(port)}/?state=scored`);
          await start(page);
          await enabledPictures(page).first().waitFor();
          const slot = page.getByTestId('next-slot');
          const before = await slot.boundingBox();
          await answerRight(page);
          await page.getByRole('button', { name: 'Next' }).waitFor();
          const after = await slot.boundingBox();
          expect(before).not.toBeNull();
          expect(after?.y).toBe(before?.y);
          expect(after?.height).toBe(before?.height);
        } finally {
          await context.close();
        }
      }, 60_000);

      it('sets each text in the Noche style Flutter gives it', async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
        try {
          const page = await context.newPage();
          for (const { name, roles: wanted } of roleChecks) {
            const found = cases.find((item) => item.name === name);
            if (!found) throw new Error(`no case ${name}`);
            await page.goto(`http://127.0.0.1:${String(port)}/?state=${found.state}`);
            await page.locator('html[data-ready="true"]').waitFor({ state: 'attached' });
            await page.evaluate(() => document.fonts.ready);
            await found.steps?.(page);
            for (const role of wanted) {
              const style = await page.locator(role.selector).first().evaluate((element) => {
                const computed = getComputedStyle(element);
                return { size: computed.fontSize, line: computed.lineHeight, weight: computed.fontWeight };
              });
              expect({ where: `${name} ${role.role}`, ...style }).toEqual({
                where: `${name} ${role.role}`, size: `${String(role.size)}px`, line: `${String(role.line)}px`, weight: String(role.weight),
              });
            }
          }
        } finally {
          await context.close();
        }
      }, 120_000);

      it('keeps the app shell narrow: in the 480 px column nothing goes wide, whatever the window', async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
        try {
          const page = await context.newPage();
          await page.goto(`http://127.0.0.1:${String(port)}/?state=scored`);
          await page.locator('html[data-ready="true"]').waitFor({ state: 'attached' });
          await start(page);
          await enabledPictures(page).first().waitFor();
          const found = await page.evaluate(() => {
            const width = (selector: string) => document.querySelector(selector)?.getBoundingClientRect().width ?? 0;
            const tops = [...document.querySelectorAll('button[aria-label^="Picture"]')].map((button) => Math.round(button.getBoundingClientRect().top));
            return { screen: width('.review-screen'), instruction: width('.rv-instruction'), area: width('.rv-area'), tops };
          });
          expect(found.screen).toBeLessThanOrEqual(480);
          expect(found.instruction).toBeLessThanOrEqual(480);
          expect(found.area).toBeLessThanOrEqual(480);
          expect(new Set(found.tops).size).toBe(found.tops.length);
        } finally {
          await context.close();
        }
      }, 60_000);

      it('shows the whole "Heard:" prefix and gives way in the transcript, with nothing overflowing', async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
        try {
          const page = await context.newPage();
          await page.goto(`http://127.0.0.1:${String(port)}/?state=say-long`);
          await page.locator('html[data-ready="true"]').waitFor({ state: 'attached' });
          await toBonus(page, 'say');
          await page.locator('.noche-mic button').first().click();
          await page.locator('.rv-say-heard .rv-say-text').waitFor();
          await page.evaluate(() => document.fonts.ready);
          const found = await page.evaluate(() => {
            const heard = document.querySelector('.rv-say-heard');
            const prefix = document.querySelector('.rv-say-prefix');
            const text = document.querySelector('.rv-say-text');
            const box = heard?.getBoundingClientRect();
            const prefixBox = prefix?.getBoundingClientRect();
            return {
              prefix: prefix?.textContent ?? '', prefixClipped: prefix ? prefix.scrollWidth > prefix.clientWidth : true,
              prefixInside: Boolean(box && prefixBox && prefixBox.left >= box.left - 0.5 && prefixBox.right <= box.right + 0.5),
              textShrinks: text ? text.scrollWidth > text.clientWidth : false,
              scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth,
              heardOverflows: heard ? heard.scrollWidth > heard.clientWidth : true,
            };
          });
          expect(found).toMatchObject({ prefix: 'Heard:', prefixClipped: false, prefixInside: true, heardOverflows: false });
          expect(found.prefix).toBe('Heard:');
          expect(found.prefixClipped).toBe(false);
          expect(found.prefixInside).toBe(true);
          expect(found.heardOverflows).toBe(false);
          expect(found.scrollWidth).toBeLessThanOrEqual(found.innerWidth);
          if (viewport.width === 393) expect(found.textShrinks).toBe(true);
          if (shots) await page.screenshot({ path: path.join(shotDir, `say-long_${String(viewport.width)}x${String(viewport.height)}.png`) });
        } finally {
          await context.close();
        }
      }, 60_000);

      for (const { name, state, dashes, steps } of cases) {
        it(`${name}: fits, keeps its bottom area on screen, and has no self-report control`, async () => {
          if (!browser) throw new Error('no browser');
          const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
          try {
            const page = await context.newPage();
            const errors: string[] = [];
            page.on('pageerror', (error) => { errors.push(error.message); });
            await page.goto(`http://127.0.0.1:${String(port)}/?state=${state}`);
            await page.locator('html[data-ready="true"]').waitFor({ state: 'attached' });
            await page.evaluate(() => document.fonts.ready);
            await steps?.(page);
            await page.evaluate(() => document.fonts.ready);
            await pause(page);

            expect(errors).toEqual([]);
            const found = await page.evaluate(() => {
              const box = (element: Element) => { const { x, y, right, bottom } = element.getBoundingClientRect(); return { x, y, right, bottom }; };
              return {
                scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth, innerHeight: window.innerHeight,
                bodyWidth: document.body.scrollWidth,
                foot: [...document.querySelectorAll('.rv-foot button')].map(box),
                dashes: document.querySelectorAll('.rv-dashes li').length,
                text: document.body.innerText,
              };
            });
            expect(found.scrollWidth).toBeLessThanOrEqual(found.innerWidth);
            expect(found.bodyWidth).toBeLessThanOrEqual(found.innerWidth);
            for (const button of found.foot) {
              expect(button.x).toBeGreaterThanOrEqual(0);
              expect(button.y).toBeGreaterThanOrEqual(0);
              expect(button.right).toBeLessThanOrEqual(found.innerWidth);
              expect(button.bottom).toBeLessThanOrEqual(found.innerHeight);
            }
            expect(found.dashes).toBe(dashes ?? 0);
            expect(found.text).not.toMatch(/I said it|I knew|swipe/i);
            if (shots) await page.screenshot({ path: path.join(shotDir, `${name}_${String(viewport.width)}x${String(viewport.height)}.png`) });
          } finally {
            await context.close();
          }
        }, 60_000);
      }
    });
  }
  describe('a host that gives the screen the whole 1280 by 800 window', () => {
    const viewport = { width: 1280, height: 800 } as const;
    for (const state of ['scored', 'start'] as const) {
      it(`${state}: goes wide, the header at 760, the rest of the column at 480, the pictures side by side`, async () => {
        if (!browser) throw new Error('no browser');
        const context = await browser.newContext({ viewport, reducedMotion: 'reduce' });
        try {
          const page = await context.newPage();
          const errors: string[] = [];
          page.on('pageerror', (error) => { errors.push(error.message); });
          await page.goto(`http://127.0.0.1:${String(port)}/?state=${state}&host=wide`);
          await page.locator('html[data-ready="true"]').waitFor({ state: 'attached' });
          await page.evaluate(() => document.fonts.ready);
          if (state === 'scored') {
            await start(page);
            await enabledPictures(page).first().waitFor();
          }
          await page.evaluate(() => document.fonts.ready);
          await pause(page);
          expect(errors).toEqual([]);
          const found = await page.evaluate(() => {
            const width = (selector: string) => document.querySelector(selector)?.getBoundingClientRect().width ?? 0;
            const pictures = [...document.querySelectorAll('button[aria-label^="Picture"]')].map((button) => {
              const { top, width: w } = button.getBoundingClientRect();
              return { top: Math.round(top), width: w };
            });
            return {
              screen: width('.review-screen'), instruction: width('.rv-instruction'), area: width('.rv-area'),
              reveal: width('.rv-reveal'), text: width('.rv-text'), foot: width('.rv-foot > *'), pictures,
              scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth,
            };
          });
          expect(found.screen).toBe(1280);
          expect(found.scrollWidth).toBeLessThanOrEqual(found.innerWidth);
          if (state === 'scored') {
            expect(found.instruction).toBeGreaterThan(480);
            expect(found.instruction).toBeLessThanOrEqual(760);
            expect(found.area).toBeGreaterThan(480);
            expect(found.area).toBeLessThanOrEqual(760);
            expect(found.reveal).toBeLessThanOrEqual(480);
            expect(found.foot).toBeLessThanOrEqual(480);
            expect(found.pictures.length).toBeGreaterThanOrEqual(2);
            expect(new Set(found.pictures.map((picture) => picture.top)).size).toBe(1);
          } else {
            expect(found.text).toBeLessThanOrEqual(480);
            expect(found.foot).toBeLessThanOrEqual(480);
          }
          if (shots) await page.screenshot({ path: path.join(shotDir, `${state === 'scored' ? 'cual' : 'start'}_1280x800_wide.png`) });
        } finally {
          await context.close();
        }
      }, 60_000);
    }
  });
});
