import assert from 'node:assert/strict';
import { access } from 'node:fs/promises';
import { chromium, type Browser, type Page } from 'playwright';
import type { Fault } from './cases.ts';
import type { Control, Observation } from './host.ts';

export type Viewport = { width: number; height: number };
export const VIEWPORTS: readonly Viewport[] = [
  { width: 360, height: 800 }, { width: 390, height: 844 },
];

export async function launch() {
  const args = ['--mute-audio', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--enable-webgl'];
  const executablePath = process.env['COQUI_QA_CHROME'];
  if (executablePath) {
    return { browser: await chromium.launch({ args, executablePath }), browserChannel: 'custom Chrome' };
  }
  if (!process.env['CI']) {
    const found = await access(chromium.executablePath()).then(() => true, () => false);
    if (found) {
      try {
        return { browser: await chromium.launch({ args }), browserChannel: 'Playwright Chromium' };
      } catch (error) {
        console.warn(`Playwright Chromium unavailable, trying installed Chrome. ${String(error)}`);
      }
    }
  }
  return { browser: await chromium.launch({ args, channel: 'chrome' }), browserChannel: 'installed Chrome' };
}

export async function openPage(browser: Browser, url: string, viewport: Viewport, room: string, fault: Fault, sweep = false) {
  const page = await browser.newPage({ viewport, deviceScaleFactor: 1, reducedMotion: 'no-preference' });
  const errors: string[] = [];
  // Adapted from verify-e2e: capture console, page and network failures from boot.
  page.on('console', (message) => {
    if (message.type() === 'error' || /WebGL.*(?:INVALID_|OUT_OF_MEMORY|failed)/i.test(message.text())) {
      const { url: filename, lineNumber } = message.location();
      errors.push(`console: ${message.text()} ${filename}:${String(lineNumber + 1)}`);
    }
  });
  page.on('pageerror', (error) => { errors.push(`pageerror: ${error.stack ?? error.message}`); });
  page.on('crash', () => { errors.push('browser page crashed'); });
  page.on('response', (response) => {
    if (response.status() >= 400) errors.push(`HTTP ${String(response.status())}: ${response.url()}`);
  });
  page.on('requestfailed', (request) => {
    errors.push(`requestfailed: ${request.url()} ${request.failure()?.errorText ?? ''}`);
  });
  await page.route('**/*', (route) => {
    const protocol = new URL(route.request().url()).protocol;
    if (route.request().url().startsWith(`${url}/`) || protocol === 'blob:' || protocol === 'data:') {
      return route.continue();
    }
    errors.push(`blocked remote request: ${route.request().url()}`);
    return route.abort();
  });
  const link = new URL(url);
  link.searchParams.set('room', room);
  link.searchParams.set('fault', fault);
  if (sweep) link.searchParams.set('camera', 'sweep');
  try {
    const response = await page.goto(link.href);
    assert(response?.ok(), 'QA page failed to boot');
    await waitReady(page, room);
    const hook = await page.evaluate(() => {
      const descriptor = Object.getOwnPropertyDescriptor(window, '__COQUI_QA__');
      const value = window.__COQUI_QA__;
      return descriptor?.get instanceof Function && descriptor.set === undefined &&
        !descriptor.configurable && Object.isFrozen(value) &&
        Object.isFrozen(value?.events) && Object.isFrozen(value?.events[0]) &&
        value !== window.__COQUI_QA__;
    });
    assert(hook, 'Development QA getter is absent or mutable');
    return { page, errors };
  } catch (error) {
    await page.close();
    throw new Error(String(error) + '\n' + errors.join('\n'), { cause: error });
  }
}

export function snapshot(page: Page): Promise<Observation> {
  return page.evaluate(() => {
    if (!window.__COQUI_QA__) throw new Error('Missing QA observation');
    return window.__COQUI_QA__;
  });
}

export async function send(page: Page, command: Control) {
  await page.evaluate((detail) => {
    document.querySelector('#stage')?.dispatchEvent(new CustomEvent('coqui-qa-command', { detail }));
  }, command);
}

export async function settle(page: Page, frames = 6) {
  // From verify-e2e/world-taste-check: wait for actual browser paint ticks.
  await page.evaluate((count) => new Promise<void>((resolve) => {
    let remaining = count;
    function frame() {
      remaining -= 1;
      if (remaining === 0) resolve();
      else requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }), frames);
}

export async function waitReady(page: Page, room: string) {
  await page.waitForFunction((id) => {
    const qa = window.__COQUI_QA__;
    if (qa?.errors.length) throw new Error(qa.errors.join('\n'));
    return qa?.ready === id && qa.stats.currentSceneId === id && qa.stats.draws > 0 &&
      qa.stats.triangles > 0 && qa.stats.activeConcurrentGlbs === 0 && qa.frames > 0 &&
      qa.canvas.attached && qa.canvas.width === innerWidth && qa.canvas.height === innerHeight;
  }, room, { timeout: 20_000, polling: 50 });
  await settle(page);
}

export async function pickCorner(page: Page, corner: Extract<Control, { kind: 'corner' }>['corner']) {
  await send(page, { kind: 'corner', corner });
  const yaw = { se: Math.PI / 4, sw: -Math.PI / 4, nw: -3 * Math.PI / 4, ne: 3 * Math.PI / 4 };
  await page.waitForFunction(({ angle, radians }) => {
    const qa = window.__COQUI_QA__;
    if (qa?.errors.length) throw new Error(qa.errors.join('\n'));
    return qa?.focusedCorner === angle && qa.camera.corner === angle && qa.camera.fadeOpacity === 1 &&
      Math.abs(qa.camera.yawRadians - radians) < 1e-6;
  }, { angle: corner, radians: yaw[corner] }, { timeout: 12_000, polling: 50 });
  await settle(page);
}

export async function switchRoom(page: Page, id: string) {
  await send(page, { kind: 'room', id });
  await waitReady(page, id);
}
