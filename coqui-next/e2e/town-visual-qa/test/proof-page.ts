import assert from 'node:assert/strict';
import type { Browser, Page } from 'playwright';
import { monitorPage, settle, type Viewport } from './browser.ts';
import { PROOF_DEVICE_SCALE, proofUrl } from './proof-cases.ts';

export type Proof = NonNullable<Window['__HOUSE_PROOF__']>;
export type ProofCommand = Parameters<NonNullable<Window['__HOUSE_PROOF_CMD__']>>[0];

export async function openProof(browser: Browser, base: string, scope: string, params: Parameters<typeof proofUrl>[1],
  viewport: Viewport, { reducedMotion = 'no-preference', scale = PROOF_DEVICE_SCALE }: {
    reducedMotion?: 'reduce' | 'no-preference'; scale?: number } = {}) {
  const page = await browser.newPage({ viewport, deviceScaleFactor: scale, reducedMotion });
  const errors = await monitorPage(page, base);
  const response = await page.goto(proofUrl(base, params), { waitUntil: 'load' });
  assert(response?.ok(), `${scope}: proof page failed to load`);
  // With reduced motion the stage stops its frame loop once settled, so it draws few frames.
  await waitProof(page, scope, viewport, errors, reducedMotion === 'reduce' ? 0 : 2);
  return { page, errors };
}

export async function waitProof(page: Page, scope: string, viewport: Viewport, errors: readonly string[], minFrames = 2) {
  try {
    await page.waitForFunction(({ width, height, frames }) => {
      const qa = window.__HOUSE_PROOF__;
      if (qa?.errors.length) throw new Error(qa.errors.join('\n'));
      if (document.querySelector('.town-stage-fallback')) throw new Error('Stage failed to mount');
      return qa?.ready === true && qa.canvas?.width === width && qa.canvas.height === height && qa.frames > frames;
    }, { ...viewport, frames: minFrames }, { timeout: 90_000, polling: 100 });
  } catch (error) {
    throw new Error(`${scope}: ${String(error)}\n${errors.join('\n')}`, { cause: error });
  }
  await page.evaluate(async () => { await document.fonts.ready; });
  await settle(page, 3);
}

export function read(page: Page) {
  return page.evaluate(() => {
    const value = window.__HOUSE_PROOF__;
    if (!value) throw new Error('Missing house proof state');
    return JSON.parse(JSON.stringify(value)) as Proof;
  });
}

export function command<T>(page: Page, cmd: ProofCommand): Promise<T> {
  return page.evaluate(async (input) => {
    const run = window.__HOUSE_PROOF_CMD__;
    if (!run) throw new Error('Missing house proof command hook');
    return await run(input);
  }, cmd) as Promise<T>;
}

