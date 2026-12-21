import assert from 'node:assert/strict';
import type { Browser, Page } from 'playwright';
import { monitorPage, settle, type Viewport } from './browser.ts';
import { PROOF_DEVICE_SCALE, proofUrl, type AssetMode } from './proof-cases.ts';
import { judgeCoverage, type Coverage } from './proof-coverage.ts';
import { judgeStream } from './proof-stream.ts';
import { cameraSettled, sameView, type CameraReading } from './proof-settle.ts';

export type Proof = NonNullable<Window['__HOUSE_PROOF__']>;
export type ProofCommand = Parameters<NonNullable<Window['__HOUSE_PROOF_CMD__']>>[0];

/** What a page's models looked like when it was closed (starter and enhanced only; procedural is the explicit fallback). */
export interface PageAudit { readonly scope: string; readonly mode: AssetMode; readonly coverage: Coverage | null; readonly unreadable: string | null }
const audits: PageAudit[] = [];
/** The audits of every page closed since the last call. A scenario's runner drains them into its failures. */
export function drainAudits(): PageAudit[] { return audits.splice(0); }

/**
 * What every proof page owes, whichever scenario opened it and in every mode (procedural included): no stage error, no page error,
 * a readable final state, and an action stream with the shape judgeStream requires. The failures are kept here, keyed by exact
 * text, and drained by whoever runs the scenarios.
 */
const closeFailures = new Set<string>();
export function drainCloseFailures(): string[] { const found = [...closeFailures]; closeFailures.clear(); return found; }
const watched = new WeakMap<Page, { scope: string; errors: readonly string[] }>();

/** The universal check, on the page as it is now. Called when a page closes, and before a reload wipes its logs. */
export async function checkPage(page: Page, scope: string, errors: readonly string[]): Promise<void> {
  let state: Proof;
  try { state = await read(page); } catch (error) {
    closeFailures.add(`E_PAGE_UNREADABLE ${scope}: the final stage state could not be read: ${String(error).split('\n')[0] ?? ''}`);
    for (const message of errors) closeFailures.add(`E_PAGE_ERROR ${scope}: ${message}`);
    return;
  }
  for (const message of state.errors) closeFailures.add(`E_STAGE_ERROR ${scope}: ${message}`);
  for (const message of errors) closeFailures.add(`E_PAGE_ERROR ${scope}: ${message}`);
  for (const problem of judgeStream(state.requests, state.actions.map(({ event }) => event))) closeFailures.add(`E_ACTION_STREAM ${scope}: ${problem}`);
}

/** The same check, before a page is reloaded (a reload empties the host's logs). */
export async function checkBeforeReload(page: Page): Promise<void> {
  const entry = watched.get(page);
  if (!entry) throw new Error('checkBeforeReload: this page was not opened by openProof');
  await checkPage(page, entry.scope, entry.errors);
}

export async function openProof(browser: Browser, base: string, scope: string, params: Parameters<typeof proofUrl>[1],
  viewport: Viewport, { reducedMotion = 'no-preference', scale = PROOF_DEVICE_SCALE }: {
    reducedMotion?: 'reduce' | 'no-preference'; scale?: number } = {}) {
  const page = await browser.newPage({ viewport, deviceScaleFactor: scale, reducedMotion });
  const close = page.close.bind(page);
  try {
    const errors = await monitorPage(page, base);
    const response = await page.goto(proofUrl(base, params), { waitUntil: 'load' });
    assert(response?.ok(), `${scope}: proof page failed to load`);
    // With reduced motion the stage stops its frame loop once settled, so it draws few frames.
    await waitProof(page, scope, viewport, errors, reducedMotion === 'reduce' ? 0 : 2);
    // Every page that is closed is audited for silent fallback (the coverage of its models), whichever scenario opened it.
    watched.set(page, { scope, errors });
    page.close = async (options) => {
      await checkPage(page, scope, errors);
      if (params.assets !== 'procedural') {
        try {
          audits.push({ scope, mode: params.assets, coverage: judgeCoverage((await read(page)).assets, params.assets), unreadable: null });
        } catch (error) {
          audits.push({ scope, mode: params.assets, coverage: null, unreadable: String(error).split('\n')[0] ?? '' });
        }
      }
      await close(options);
    };
    return { page, errors };
  } catch (error) {
    // A page that never became ready must not stay open for the rest of the run.
    await close().catch(() => undefined);
    throw error;
  }
}

/**
 * Waits until the camera has stopped moving: position, target, fov, zoom step and corner agree over
 * several consecutive frames and no fade is running. With `zoomStep`, the requested step must be the one reached.
 */
export async function settleCamera(page: Page, scope: string, zoomStep?: 1 | 2, frames = 6): Promise<CameraReading> {
  const readings: CameraReading[] = [];
  const deadline = Date.now() + 20_000;
  for (;;) {
    readings.push(await command<CameraReading>(page, { kind: 'camera' }));
    if (cameraSettled(readings, frames)) break;
    if (Date.now() > deadline) throw new Error(`${scope}: the camera never settled (last ${JSON.stringify(readings.at(-1))})`);
    if (readings.length > 40) readings.splice(0, readings.length - 20);
    await settle(page, 1);
  }
  const last = readings.at(-1);
  if (!last) throw new Error(`${scope}: no camera reading`);
  if (zoomStep !== undefined && last.zoomStep !== zoomStep) throw new Error(`${scope}: asked for zoom step ${String(zoomStep)}, the camera settled at ${String(last.zoomStep)}`);
  return last;
}

/** True when two settled readings are the same view (used to show a measurement and its picture came from one frame of one view). */
export const sameSettledView = (a: CameraReading, b: CameraReading) => sameView(a, b);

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
  // The camera eases after a mount, a resize or a room change; nothing is measured or photographed before it stops.
  await settleCamera(page, scope);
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
