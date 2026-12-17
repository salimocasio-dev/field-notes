// Side-by-side composites: Flutter on the left, Next on the right, each under a caption bar.
//   node compose.mjs [--flutter <dir>] [--next <dir>] [--out <dir>] [--state <name>] [--viewport <v>]
// Reads <dir>/<viewport>/<state>.png from both captures and writes <out>/<viewport>/<state>.png
// (default out: ./parity). A side with no PNG gets a labelled placeholder panel with the error text.
import console from 'node:console';
import process from 'node:process';
import { existsSync, mkdirSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { VIEWPORTS, SCRATCH, here, launchBrowser, parseArgs } from './lib.mjs';
import { states } from './states.mjs';

const CAPTION = 34;
const escapeHtml = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function sideHtml(label, dir, viewportName, state, width, height) {
  const png = join(dir, viewportName, `${state}.png`);
  const err = join(dir, viewportName, `${state}.error.txt`);
  const body = existsSync(png)
    ? `<img src="data:image/png;base64,${readFileSync(png).toString('base64')}" style="width:${String(width)}px;height:${String(height)}px;display:block">`
    : `<div class="missing" style="width:${String(width)}px;height:${String(height)}px"><b>${escapeHtml(label)}: no capture</b>`
      + `<span>${escapeHtml(state)} @ ${escapeHtml(viewportName)}</span>`
      + `<pre>${escapeHtml(existsSync(err) ? readFileSync(err, 'utf8').trim() : 'This state was not captured (no PNG, no error recorded).')}</pre></div>`;
  return `<section style="width:${String(width)}px"><header>${escapeHtml(label)}</header>${body}</section>`;
}

export async function compose({ flutterDir, nextDir, outDir, only, viewport: onlyViewport }) {
  const browser = await launchBrowser();
  const written = [];
  try {
    for (const [viewportName, viewport] of Object.entries(VIEWPORTS)) {
      if (onlyViewport !== undefined && onlyViewport !== viewportName) continue;
      // Mobile keeps full size; desktop sides are halved to 640 wide so the composite is 1280 wide.
      const scale = viewport.width > 600 ? 640 / viewport.width : 1;
      const width = Math.round(viewport.width * scale);
      const height = Math.round(viewport.height * scale);
      mkdirSync(join(outDir, viewportName), { recursive: true });
      for (const state of states) {
        if (only !== undefined && only !== state) continue;
        const html = `<!doctype html><meta charset="utf-8"><style>
          html,body{margin:0;background:#05090e;font:600 14px/1 system-ui,sans-serif}
          main{display:flex;gap:0}
          section{box-sizing:border-box;border-right:2px solid #05090e}
          header{height:${String(CAPTION)}px;display:flex;align-items:center;padding-inline:12px;background:#142333;color:#e8eef5;letter-spacing:.04em}
          .missing{box-sizing:border-box;background:repeating-linear-gradient(45deg,#2a1216,#2a1216 12px,#331519 12px,#331519 24px);color:#ffb3b8;
            display:flex;flex-direction:column;gap:10px;padding:18px;font-weight:500;overflow:hidden}
          .missing b{font-size:16px} .missing span{color:#d9a0a5;font-size:12px}
          pre{margin:0;white-space:pre-wrap;word-break:break-word;font:11px/1.35 ui-monospace,monospace;color:#f3c9cc}
        </style><main>${sideHtml('Flutter', flutterDir, viewportName, state, width, height)}${sideHtml('Next', nextDir, viewportName, state, width, height)}</main>`;
        const page = await browser.newPage({ viewport: { width: width * 2, height: height + CAPTION }, deviceScaleFactor: 1 });
        await page.setContent(html, { waitUntil: 'load' });
        const file = join(outDir, viewportName, `${state}.png`);
        await page.screenshot({ path: file, type: 'png' });
        await page.close();
        written.push(file);
      }
    }
  } finally {
    await browser.close();
  }
  return written;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const args = parseArgs(process.argv.slice(2));
  compose({
    flutterDir: resolve(typeof args.flutter === 'string' ? args.flutter : join(SCRATCH, 'cap/flutter')),
    nextDir: resolve(typeof args.next === 'string' ? args.next : join(SCRATCH, 'cap/next')),
    outDir: resolve(typeof args.out === 'string' ? args.out : join(here, 'parity')),
    only: typeof args.state === 'string' ? args.state : undefined,
    viewport: typeof args.viewport === 'string' ? args.viewport : undefined,
  }).then((files) => { console.log(`composed ${String(files.length)} images`); },
    (error) => { console.error(error); process.exit(1); });
}
