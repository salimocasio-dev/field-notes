import assert from 'node:assert/strict';
import { access } from 'node:fs/promises';
import { chromium, type Browser, type Locator, type Page } from 'playwright';

export async function launchBrowser(): Promise<Browser> {
  const args = ['--mute-audio', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--enable-webgl'];
  const executablePath = process.env['COQUI_QA_CHROME'];
  if (executablePath) return chromium.launch({ args, executablePath });
  if (!process.env['CI'] && await access(chromium.executablePath()).then(() => true, () => false)) {
    return chromium.launch({ args });
  }
  return chromium.launch({ args, channel: 'chrome' });
}

// Spanish probes dialect overrides before using its shipped default audio indexes.
const dialectProbes = ['/historia/audio/es/ready.json', '/historia/audio/es/marcas.json'];
const thumbnails = ['LtCorVH5ukU', 'vAqMBNWYvW0'].map((id) => `https://i.ytimg.com/vi/${id}/mqdefault.jpg`);
const youtubeThumbnail = /^https:\/\/i\.ytimg\.com\/vi\/[A-Za-z0-9_-]{11}\/mqdefault\.jpg$/u;
const thumbnailImage = '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="9"><rect width="16" height="9" fill="#ddd"/></svg>';
const resource404 = 'Failed to load resource: the server responded with a status of 404 (Not Found)';

export async function withPage<T>(
  browser: Browser,
  origin: string,
  run: (page: Page, localRequests: ReadonlySet<string>, knownDefects: string[]) => Promise<T>,
  legacy?: { name: string; value: string },
): Promise<T> {
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true,
    serviceWorkers: 'block',
    reducedMotion: 'reduce',
    timezoneId: 'UTC',
    ...(legacy ? { storageState: { cookies: [], origins: [{ origin, localStorage: [legacy] }] } } : {}),
  });
  context.setDefaultTimeout(25_000);
  const errors: string[] = [];
  const knownDefects: string[] = [];
  const localRequests = new Set<string>();
  function knownThumbnail(page: Page, url: string): boolean {
    return thumbnails.includes(url) && [origin + '/#/tab/library', origin + '/#/videos'].includes(page.url());
  }
  function watch(page: Page): void {
    page.on('console', (message) => {
      const line = message.text();
      const location = message.location().url;
      if (line === resource404 && dialectProbes.some((path) => location === origin + path)) return;
      const blockedImage = /^Loading the image '([^']+)' violates the following Content Security Policy directive: "img-src 'self' data: blob:"\. The action has been blocked\.$/u.exec(line)?.[1];
      if (blockedImage && knownThumbnail(page, blockedImage)) {
        knownDefects.push(`CSP thumbnail ${new URL(page.url()).hash} ${blockedImage}`);
        return;
      }
      if (message.type() === 'error' || /WebGL.*(?:INVALID_|OUT_OF_MEMORY|failed)/iu.test(line)) {
        errors.push(`Console: ${line} ${location}`);
      }
    });
    page.on('pageerror', (error) => { errors.push(`Page error: ${error.message}`); });
    page.on('crash', () => { errors.push('Page crash'); });
    page.on('requestfailed', (request) => {
      if (request.failure()?.errorText === 'csp' && knownThumbnail(page, request.url())) return;
      errors.push(`Request failed: ${request.url()} ${request.failure()?.errorText ?? ''}`);
    });
  }
  try {
    context.on('page', watch);
    context.on('response', (response) => {
      const url = new URL(response.url());
      const { pathname, search } = url;
      if (response.ok() && url.origin === origin) localRequests.add(pathname);
      if (response.status() === 404 && search === '' && dialectProbes.includes(pathname)) return;
      if (response.status() >= 400) errors.push(`HTTP ${String(response.status())}: ${pathname}${search}`);
    });
    await context.route('**/*', (route) => {
      const request = route.request();
      const url = new URL(request.url());
      if (url.origin === origin || url.protocol === 'blob:' || url.protocol === 'data:') return route.continue();
      if (request.method() === 'GET' && request.resourceType() === 'image' && youtubeThumbnail.test(request.url())) {
        return route.fulfill({ contentType: 'image/svg+xml', body: thumbnailImage });
      }
      errors.push(`Blocked external request: ${url.href}`);
      return route.abort();
    });
    await context.routeWebSocket('**/*', (socket) => {
      errors.push(`Blocked WebSocket: ${socket.url()}`);
      void socket.close();
    });
    const page = await context.newPage();
    await page.clock.setFixedTime(new Date('2026-11-20T12:00:00Z'));
    assert((await page.goto(origin))?.ok(), 'Production index');
    const result = await run(page, localRequests, knownDefects);
    assert.deepEqual(errors, [], 'Unexpected browser or network errors');
    return result;
  } catch (error) {
    if (errors.length) throw new Error([String(error), ...errors].join('\n'), { cause: error });
    throw error;
  } finally {
    await context.close();
  }
}

export const button = (page: Page, name: string | RegExp): Locator =>
  page.getByRole('button', { name, exact: typeof name === 'string' });
export const heading = (page: Page, name: string): Locator => page.getByRole('heading', { name, exact: true });
export const tab = (page: Page, id: string): Locator => page.locator(`[role=tab][data-tab="${id}"]`);

export async function tap(page: Page, name: string | RegExp): Promise<void> {
  await button(page, name).tap();
}

export function hash(page: Page): string {
  return new URL(page.url()).hash;
}

export async function paint(page: Page): Promise<void> {
  await page.evaluate(() => new Promise<void>((done) => {
    requestAnimationFrame(() => { requestAnimationFrame(() => { done(); }); });
  }));
}
