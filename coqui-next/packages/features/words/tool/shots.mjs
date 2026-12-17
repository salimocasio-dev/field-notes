// Screenshots of the Words tab: the Flutter dev entry (feature_words) and this package, side by side.
//
//   pnpm shots [--out <dir>] [--flutter-dir <built web dir>] [--no-flutter]
//
// Run it from coqui-next/packages/features/words (it moves there itself). It renders the real `WordsTab` on the
// fakes in a small Vite harness page (dev/shots/): the course is the real course read from historia/, the clock
// is `devNowMs` of coqui/packages/features/feature_words/tool/dev_services.dart, and the progress is the seeds
// `vacio` (empty) and `curso` (populated) of coqui/ref/pantallas/seeds/. The Flutter side is
// `flutter build web -t tool/dev_main.dart --no-web-resources-cdn` of feature_words (built into a scratch
// folder outside the repository unless --flutter-dir names a finished build), served locally.
//
// Writes into <out> (default test/screenshots):
//   {flutter,next}-{empty,populated}-{393x852,1280x800}.png      the two pictures
//   {flutter,next}-populated-<size>-bottom.png                   the same, the list scrolled to its end
//   sbs-<state>-<size>[-bottom].png                              Flutter at the left, next at the right
// Nothing here runs in CI: it is not part of test, test:visual, build or typecheck.
//
// Needs the Chromium of Playwright (npx playwright install chromium) and Flutter 3.50 for the Flutter side.

import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import process from 'node:process';
import { dirname, extname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { chromium } from 'playwright';
import { createServer as createViteServer } from 'vite';

const here = dirname(fileURLToPath(import.meta.url));
const pkg = resolve(here, '..');
const repo = resolve(pkg, '..', '..', '..', '..');
const flutterPkg = join(repo, 'coqui', 'packages', 'features', 'feature_words');
const seedsDir = join(repo, 'coqui', 'ref', 'pantallas', 'seeds');
const historiaDir = join(repo, 'historia');

const args = process.argv.slice(2);
const opt = (name, fallback) => {
  const index = args.indexOf(name);
  return index >= 0 && args[index + 1] ? args[index + 1] : fallback;
};
const out = resolve(opt('--out', join(pkg, 'test', 'screenshots')));
const withFlutter = !args.includes('--no-flutter');
const flutterBin = process.env['FLUTTER'] ?? '/Users/salimocasio/development/flutter/bin/flutter';

const VIEWPORTS = [
  { name: '393x852', width: 393, height: 852, ratio: 2 },
  { name: '1280x800', width: 1280, height: 800, ratio: 1 },
];
const STATES = [
  { name: 'empty', seed: 'vacio' },
  { name: 'populated', seed: 'curso' },
];
// The Flutter dev entry runs at 12:00 in Puerto Rico; the same zone makes "today" the same day.
const TIMEZONE = 'America/Puerto_Rico';

mkdirSync(out, { recursive: true });

// ---------- the pages ----------

/**
 * The course files of the Flutter dev entry (tool/dev_data/course.g.dart), by path under historia/. They are a
 * snapshot that is older than historia/ (no "A comer"), so the same files must feed this side to make the same list.
 */
function flutterDevCourseFiles() {
  const source = readFileSync(join(flutterPkg, 'tool', 'dev_data', 'course.g.dart'), 'utf8');
  const files = new Map();
  for (const [, path, body] of source.matchAll(/^ {2}'([^']+)':\s*'((?:[^'\\]|\\.)*)',$/gm)) {
    files.set(
      path,
      body
        .replace(/\\u\{([0-9a-f]+)\}/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
        .replace(/\\(['\\$])/g, '$1'),
    );
  }
  return files;
}
const devCourse = flutterDevCourseFiles();

/** Serves the course (the Flutter dev files first, then historia/) and the progress seeds to the harness page. */
function readOnlyFiles() {
  return {
    name: 'words-shots-files',
    configureServer(server) {
      server.middlewares.use((request, response, next) => {
        const url = decodeURIComponent((request.url ?? '').split('?')[0]);
        const mapped = url.startsWith('/__repo/')
          ? join(repo, url.slice('/__repo/'.length))
          : url.startsWith('/__seed/')
            ? join(seedsDir, url.slice('/__seed/'.length))
            : null;
        if (mapped === null) return next();
        const devFile = url.startsWith('/__repo/historia/') ? devCourse.get(url.slice('/__repo/historia/'.length)) : undefined;
        if (devFile !== undefined) {
          response.setHeader('content-type', 'application/json');
          response.end(devFile);
          return undefined;
        }
        const inside = mapped.startsWith(historiaDir) || mapped.startsWith(seedsDir);
        if (!inside || !existsSync(mapped) || !statSync(mapped).isFile()) {
          response.statusCode = 404;
          response.end('not found');
          return undefined;
        }
        response.setHeader('content-type', extname(mapped) === '.json' ? 'application/json' : 'application/octet-stream');
        response.end(readFileSync(mapped));
        return undefined;
      });
    },
  };
}

const vite = await createViteServer({
  configFile: false,
  root: join(pkg, 'dev', 'shots'),
  logLevel: 'warn',
  plugins: [react(), readOnlyFiles()],
  server: { host: '127.0.0.1', port: 0, fs: { strict: false } },
});
await vite.listen();
const nextUrl = vite.resolvedUrls.local[0].replace(/\/$/, '');

let flutterServer = null;
let flutterUrl = null;
if (withFlutter) {
  let buildDir = opt('--flutter-dir', null);
  if (buildDir === null) {
    buildDir = join(tmpdir(), 'coqui-words-flutter-web');
    process.stdout.write('building the Flutter dev entry for the web ...\n');
    const built = spawnSync(
      flutterBin,
      ['build', 'web', '-t', 'tool/dev_main.dart', '--no-web-resources-cdn', '-o', buildDir],
      { cwd: flutterPkg, stdio: 'inherit' },
    );
    if (built.status !== 0) throw new Error('the Flutter web build failed');
  }
  const types = {
    '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
    '.wasm': 'application/wasm', '.png': 'image/png', '.otf': 'font/otf', '.ttf': 'font/ttf', '.css': 'text/css',
  };
  flutterServer = createServer((request, response) => {
    const path = decodeURIComponent((request.url ?? '/').split('?')[0]);
    let file = join(buildDir, path === '/' ? 'index.html' : path);
    if (!file.startsWith(buildDir) || !existsSync(file) || !statSync(file).isFile()) {
      response.statusCode = 404;
      response.end('not found');
      return;
    }
    response.setHeader('content-type', types[extname(file)] ?? 'application/octet-stream');
    response.end(readFileSync(file));
  });
  await new Promise((done) => flutterServer.listen(0, '127.0.0.1', done));
  flutterUrl = `http://127.0.0.1:${flutterServer.address().port}`;
}

// ---------- the pictures ----------

// CHROMIUM names a browser binary when the one Playwright expects is not installed.
const browser = await chromium.launch(
  process.env['CHROMIUM'] === undefined ? {} : { executablePath: process.env['CHROMIUM'] },
);
const written = [];

async function open(viewport, url, ready) {
  const context = await browser.newContext({
    viewport: { width: viewport.width, height: viewport.height },
    deviceScaleFactor: viewport.ratio,
    timezoneId: TIMEZONE,
    reducedMotion: 'no-preference',
  });
  const page = await context.newPage();
  page.on('pageerror', (error) => process.stderr.write(`page error: ${error.message}\n`));
  page.on('console', (message) => {
    if (message.type() === 'error') process.stderr.write(`console error: ${message.text()}\n`);
  });
  await page.goto(url);
  await ready(page);
  return { page, context };
}

async function shootNext(viewport, state) {
  const { page, context } = await open(viewport, `${nextUrl}/index.html?state=${state.seed}`, async (p) => {
    await p.waitForSelector('[data-testid="words-tab"] .words-header', { timeout: 30000 });
    await p.evaluate(() => globalThis.document.fonts.ready);
    await p.waitForTimeout(1500); // the bars and the notice arrive
  });
  const base = `next-${state.name}-${viewport.name}`;
  await page.screenshot({ path: join(out, `${base}.png`) });
  written.push(`${base}.png`);
  const overflows = await page.evaluate(() => {
    const scroll = globalThis.document.querySelector('.words-scroll');
    return scroll !== null && scroll.scrollHeight > scroll.clientHeight + 1;
  });
  if (overflows) {
    await page.evaluate(() => {
      const scroll = globalThis.document.querySelector('.words-scroll');
      scroll.scrollTop = scroll.scrollHeight;
    });
    await page.waitForTimeout(300);
    await page.screenshot({ path: join(out, `${base}-bottom.png`) });
    written.push(`${base}-bottom.png`);
  }
  await context.close();
  return overflows;
}

async function shootFlutter(viewport, state, bottom) {
  const { page, context } = await open(viewport, `${flutterUrl}/?state=${state.seed}`, async (p) => {
    await p.waitForSelector('flutter-view, flt-glass-pane', { timeout: 60000 });
    await p.waitForTimeout(5000); // the first frame, the fonts and the bars
  });
  const base = `flutter-${state.name}-${viewport.name}`;
  await page.screenshot({ path: join(out, `${base}.png`) });
  written.push(`${base}.png`);
  if (bottom) {
    await page.mouse.move(viewport.width / 2, viewport.height / 3);
    for (let i = 0; i < 6; i += 1) await page.mouse.wheel(0, 2000);
    await page.waitForTimeout(1200);
    await page.screenshot({ path: join(out, `${base}-bottom.png`) });
    written.push(`${base}-bottom.png`);
  }
  await context.close();
}

/** Flutter at the left, next at the right, each labelled. */
async function sideBySide(viewport, file) {
  const flutter = readFileSync(join(out, `flutter-${file}.png`)).toString('base64');
  const next = readFileSync(join(out, `next-${file}.png`)).toString('base64');
  const context = await browser.newContext({
    viewport: { width: viewport.width * 2 + 72, height: viewport.height + 90 },
    deviceScaleFactor: viewport.ratio,
  });
  const page = await context.newPage();
  const cell = (label, data) =>
    `<figure><figcaption>${label}</figcaption><img width="${viewport.width}" height="${viewport.height}" src="data:image/png;base64,${data}"></figure>`;
  await page.setContent(
    `<style>
      :root { color-scheme: dark; }
      body { margin: 0; padding: 24px; display: flex; gap: 24px; font: 600 16px system-ui, sans-serif; background: Canvas; color: CanvasText; }
      figure { margin: 0; } figcaption { margin-block-end: 8px; } img { display: block; }
    </style>${cell('Flutter (feature_words dev entry)', flutter)}${cell('next (@coqui/feature-words)', next)}`,
  );
  await page.waitForTimeout(200);
  await page.screenshot({ path: join(out, `sbs-${file}.png`), fullPage: true });
  written.push(`sbs-${file}.png`);
  await context.close();
}

try {
  for (const viewport of VIEWPORTS) {
    for (const state of STATES) {
      const overflows = await shootNext(viewport, state);
      if (withFlutter) await shootFlutter(viewport, state, overflows);
      if (withFlutter) {
        await sideBySide(viewport, `${state.name}-${viewport.name}`);
        if (overflows) await sideBySide(viewport, `${state.name}-${viewport.name}-bottom`);
      }
    }
  }
} finally {
  await browser.close();
  await vite.close();
  flutterServer?.close();
}
process.stdout.write(`${written.join('\n')}\n`);
