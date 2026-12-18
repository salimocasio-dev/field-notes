// Captures the named states of one app into <out>/<viewport>/<state>.png.
//   node capture.mjs --target flutter|next --out <dir> [--state <name>] [--viewport 393x852|1280x800]
// A state that cannot be reached gets <state>.error.txt (and <state>.fail.png, the screen it got stuck on)
// instead of a PNG; the run goes on, and compose.mjs draws a labelled placeholder for it.
import console from 'node:console';
import process from 'node:process';
import { setTimeout } from 'node:timers';
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { createServer } from 'vite';
import { FlutterDriver } from './flutter-driver.mjs';
import { FLUTTER_DIRS } from './flutter-build.mjs';
import { VIEWPORTS, launchBrowser, parseArgs, serveStatic, here } from './lib.mjs';
import { NextDriver } from './next-driver.mjs';
import { journeys } from './states.mjs';

async function runAction(driver, action) {
  const [kind, a, b] = action;
  switch (kind) {
    case 'tap': return driver.tap(a, b ?? {});
    case 'wait': return driver.waitFor(a, b ?? {});
    case 'gone': return driver.waitGone(a, b ?? {});
    case 'pause': return new Promise((ok) => { setTimeout(ok, a); });
    case 'advance': return driver.advance(a);
    case 'type': return driver.type(a);
    case 'focus': return driver.focusField(a, b);
    default: throw new Error(`unknown action ${String(kind)}`);
  }
}

/** Visible controls under 44 x 44 CSS px (the Noche touch size), as "name WxH". */
async function smallControls(page) {
  return page.evaluate(() => {
    const picked = globalThis.document.querySelectorAll('button, a[href], [role="button"], [role="tab"], [role="radio"], input:not([type="hidden"]), select');
    return [...picked].flatMap((el) => {
      const box = el.getBoundingClientRect();
      const style = globalThis.getComputedStyle(el);
      if (box.width === 0 || box.height === 0 || style.visibility === 'hidden') return [];
      if (box.width >= 43.5 && box.height >= 43.5) return [];
      const name = (el.getAttribute('aria-label') ?? el.textContent ?? '').trim().slice(0, 40);
      return [`${name} ${box.width.toFixed(1)}x${box.height.toFixed(1)}`];
    });
  });
}

/** Runs one journey on a fresh page; shoots every wanted state it reaches. Returns { state: 'ok' | message }. */
export async function runJourney({ browser, journey, target, baseUrl, viewport, outDir, only }) {
  const results = {};
  const wanted = (step) => step.state !== undefined && (only === undefined || step.state === only);
  const last = only === undefined ? journey.steps.length - 1 : journey.steps.findIndex((step) => step.state === only);
  const context = await browser.newContext({
    viewport, deviceScaleFactor: 1, reducedMotion: 'reduce', locale: 'en-US', timezoneId: 'UTC', hasTouch: false,
  });
  const page = await context.newPage();
  page.on('pageerror', (error) => { console.warn(`  [pageerror] ${error.message.slice(0, 160)}`); });
  const driver = target === 'flutter' ? new FlutterDriver(page, baseUrl) : new NextDriver(page, baseUrl);
  const names = journey.steps.filter((step) => step.state !== undefined).map((step) => step.state);
  let blocked = null;
  try {
    await driver.open(journey.scenario);
  } catch (error) {
    blocked = `could not open the app: ${String(error.message).split('\n')[0]}`;
  }
  for (const [index, step] of journey.steps.entries()) {
    if (index > last) break;
    if (blocked !== null) {
      if (wanted(step)) results[step.state] = blocked;
      continue;
    }
    try {
      for (const action of step.do) await runAction(driver, action);
      if (wanted(step)) {
        await driver.shot(join(outDir, `${step.state}.png`));
        if (target === 'next') {
          const small = await smallControls(page);
          if (small.length > 0) console.warn(`  [tap-size] ${step.state} @${String(viewport.width)}: ${small.join('; ')}`);
          writeFileSync(join(outDir, `${step.state}.taps.txt`), small.join('\n'));
        }
        results[step.state] = 'ok';
      }
    } catch (error) {
      const message = String(error.message).split('\n')[0].slice(0, 600);
      const name = step.state ?? names.find((candidate) => journey.steps.findIndex((s) => s.state === candidate) > index) ?? 'journey';
      await page.screenshot({ path: join(outDir, `${name}.fail.png`) }).catch(() => undefined);
      blocked = `blocked by a failed step (${message})`;
      for (const later of journey.steps.slice(index)) {
        if (wanted(later)) results[later.state] = later === step || later.state === name ? message : blocked;
      }
      if (!wanted(step) && step.state === undefined) {
        // The failing step carries no name of its own: report it on the next named state.
        results[name] = message;
      }
    }
  }
  await context.close();
  return results;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const target = args.target;
  if (target !== 'flutter' && target !== 'next') throw new Error('--target flutter|next is required');
  if (typeof args.out !== 'string') throw new Error('--out <dir> is required');
  const out = resolve(args.out);
  const viewports = args.viewport === undefined ? Object.keys(VIEWPORTS) : [String(args.viewport)];
  for (const name of viewports) if (!(name in VIEWPORTS)) throw new Error(`unknown viewport ${name}`);
  const only = typeof args.state === 'string' ? args.state : undefined;
  const chosen = journeys.filter((journey) => only === undefined || journey.steps.some((step) => step.state === only));
  if (chosen.length === 0) throw new Error(`no state named ${String(only)}`);

  const servers = {};
  let closeAll;
  if (target === 'flutter') {
    for (const scenario of new Set(chosen.map((journey) => journey.scenario))) {
      servers[scenario] = await serveStatic(FLUTTER_DIRS[scenario]);
    }
    closeAll = async () => { await Promise.all(Object.values(servers).map((server) => server.close())); };
  } else {
    const vite = await createServer({ configFile: join(here, 'vite.config.mjs') });
    await vite.listen();
    const url = vite.resolvedUrls?.local[0] ?? `http://127.0.0.1:${String(vite.config.server.port)}/`;
    for (const scenario of new Set(chosen.map((journey) => journey.scenario))) servers[scenario] = { url };
    closeAll = async () => { await vite.close(); };
  }

  const browser = await launchBrowser();
  const summary = [];
  const started = Date.now();
  try {
    for (const viewportName of viewports) {
      const outDir = join(out, viewportName);
      mkdirSync(outDir, { recursive: true });
      for (const journey of chosen) {
        const names = journey.steps.filter((step) => step.state !== undefined && (only === undefined || step.state === only))
          .map((step) => step.state);
        for (const name of names) {
          for (const suffix of ['png', 'fail.png', 'error.txt']) rmSync(join(outDir, `${name}.${suffix}`), { force: true });
        }
        const t0 = Date.now();
        const results = await runJourney({
          browser, journey, target, baseUrl: servers[journey.scenario].url, viewport: VIEWPORTS[viewportName], outDir, only,
        });
        for (const name of names) {
          const result = results[name] ?? 'not reached';
          if (result !== 'ok') writeFileSync(join(outDir, `${name}.error.txt`), `${result}\n`);
          summary.push({ viewport: viewportName, state: name, result });
          console.log(`${result === 'ok' ? 'ok  ' : 'FAIL'} ${target} ${viewportName} ${name}${result === 'ok' ? '' : `  -- ${result.slice(0, 200)}`}`);
        }
        console.log(`     (${String(Math.round((Date.now() - t0) / 100) / 10)}s for ${names.join(', ')})`);
      }
    }
  } finally {
    await browser.close();
    await closeAll();
  }
  const failed = summary.filter((entry) => entry.result !== 'ok').length;
  console.log(`${target}: ${String(summary.length - failed)} captured, ${String(failed)} failed, ${String(Math.round((Date.now() - started) / 1000))}s`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch((error) => { console.error(error); process.exit(1); });
}
