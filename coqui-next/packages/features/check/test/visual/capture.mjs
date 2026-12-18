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
    case 'scrollPassage': return driver.scrollPassage?.(a);
    case 'scrollDock': return driver.scrollDock?.(a);
    case 'whenShown': {
      // Only when `a` shows within a moment (a confirm sheet that some tasks raise), run the actions in `b`.
      const shown = await driver.waitFor(a, { timeout: 2500 }).then(() => true, () => false);
      if (shown) for (const inner of b) await runAction(driver, inner);
      return undefined;
    }
    case 'wait': return driver.waitFor(a, b ?? {});
    case 'gone': return driver.waitGone(a, b ?? {});
    case 'pause': return new Promise((ok) => { setTimeout(ok, a); });
    case 'advance': return driver.advance(a);
    case 'type': return driver.type(a);
    case 'focus': return driver.focusField(a, b);
    default: throw new Error(`unknown action ${String(kind)}`);
  }
}

/** What is wrong with a screen on this viewport: controls under 44 x 44 CSS px (the Noche touch size), and
 *  anything wider than the screen (the page itself, or a control outside a scroller that is meant to scroll). */
async function auditScreen(page) {
  return page.evaluate(() => {
    const view = globalThis.document.documentElement;
    const picked = globalThis.document.querySelectorAll('button, a[href], [role="button"], [role="tab"], [role="radio"], input:not([type="hidden"]), select, textarea, .check-dock');
    const scrolls = (el) => {
      for (let node = el.parentElement; node !== null; node = node.parentElement) {
        const style = globalThis.getComputedStyle(node);
        if (/(auto|scroll)/u.test(style.overflowX) && node.scrollWidth > node.clientWidth + 1) return true;
      }
      return false;
    };
    const small = [];
    const wide = [];
    if (view.scrollWidth > view.clientWidth + 1) wide.push(`page ${String(view.scrollWidth)} > ${String(view.clientWidth)}`);
    for (const el of picked) {
      const box = el.getBoundingClientRect();
      const style = globalThis.getComputedStyle(el);
      if (box.width === 0 || box.height === 0 || style.visibility === 'hidden') continue;
      const name = (el.getAttribute('aria-label') ?? el.textContent ?? el.className).trim().slice(0, 40);
      const control = !el.classList.contains('check-dock');
      if (control && (box.width < 43.5 || box.height < 43.5)) small.push(`${name} ${box.width.toFixed(1)}x${box.height.toFixed(1)}`);
      if ((box.right > view.clientWidth + 1 || box.left < -1) && !scrolls(el)) wide.push(`${name} spans ${box.left.toFixed(0)}..${box.right.toFixed(0)} of ${String(view.clientWidth)}`);
    }
    // In a runner the navigation controls of the footer (Back / Next / Finish, the pinned primary and its link) are
    // never out of view: fully inside the viewport, without scrolling anything.
    if (globalThis.document.querySelector('.check-topbar') !== null) {
      const nav = globalThis.document.querySelectorAll('.check-pill-pair button, .check-dock__footer button, .check-dock__actions button, .check-footer button');
      for (const el of nav) {
        const box = el.getBoundingClientRect();
        if (box.width === 0 && box.height === 0) continue;
        if (box.top < -0.5 || box.left < -0.5 || box.bottom > view.clientHeight + 0.5 || box.right > view.clientWidth + 0.5) {
          const name = (el.getAttribute('aria-label') ?? el.textContent ?? '').trim().slice(0, 30);
          wide.push(`footer control "${name}" not fully in the viewport (${box.left.toFixed(0)},${box.top.toFixed(0)} to ${box.right.toFixed(0)},${box.bottom.toFixed(0)} of ${String(view.clientWidth)}x${String(view.clientHeight)})`);
        }
      }
    }
    // The selected gap of a fill-gap passage stays inside the passage scroller after a tap or Back.
    const gap = globalThis.document.querySelector('.check-scroll .check-gap[aria-pressed="true"]');
    const scroller = globalThis.document.querySelector('.check-scroll');
    if (gap !== null && scroller !== null) {
      const at = gap.getBoundingClientRect();
      const box = scroller.getBoundingClientRect();
      if (at.top < box.top - 1 || at.bottom > box.bottom + 1) {
        wide.push(`selected gap outside the passage scroller (gap ${at.top.toFixed(0)}..${at.bottom.toFixed(0)}, scroller ${box.top.toFixed(0)}..${box.bottom.toFixed(0)})`);
      }
    }
    // A new question must be readable: its prompt inside the viewport, and the dock at the top.
    const question = globalThis.document.querySelector('.check-question');
    const dock = globalThis.document.querySelector('.check-dock__scroll');
    if (question !== null) {
      const box = question.getBoundingClientRect();
      if (box.top < 0 || box.bottom > view.clientHeight) wide.push(`question prompt outside the viewport (${box.top.toFixed(0)}..${box.bottom.toFixed(0)} of ${String(view.clientHeight)})`);
      if (dock !== null && dock.scrollTop > 1) wide.push(`dock scrolled to ${String(dock.scrollTop)}, not 0`);
    }
    return { small, wide };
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
          const { small, wide } = await auditScreen(page);
          const problems = [...small.map((entry) => `tap size: ${entry}`), ...wide.map((entry) => `overflow: ${entry}`)];
          // The picture is kept; the state is marked failed, so test:visual exits non-zero.
          results[step.state] = problems.length === 0 ? 'ok' : `audit failed (${problems.join('; ')})`;
          continue;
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
  if (failed > 0) process.exitCode = 1;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch((error) => { console.error(error); process.exit(1); });
}
