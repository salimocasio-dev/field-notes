// Shared helpers for the visual proof harness (browser launch, static server, paths).
import process from 'node:process';
import { setTimeout } from 'node:timers';
import { existsSync, readdirSync, createReadStream, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { homedir } from 'node:os';
import { dirname, extname, join, normalize, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

export const here = dirname(fileURLToPath(import.meta.url));
export const SCRATCH = process.env.COQUI_VISUAL_SCRATCH
  ?? '/private/tmp/claude-502/-Users-salimocasio-coqui-qwen-repo/2ec26e00-3c66-4db3-8433-136aa9acc876/scratchpad';
export const FLUTTER_BIN = process.env.FLUTTER_BIN ?? '/Users/salimocasio/development/flutter/bin/flutter';
export const VIEWPORTS = { '393x852': { width: 393, height: 852 }, '1280x800': { width: 1280, height: 800 } };

export function parseArgs(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (!arg.startsWith('--')) continue;
    const next = argv[i + 1];
    if (next === undefined || next.startsWith('--')) out[arg.slice(2)] = true;
    else { out[arg.slice(2)] = next; i += 1; }
  }
  return out;
}

/** Playwright's pinned Chromium may be missing; fall back to any cached headless shell, then Chrome. */
export async function launchBrowser() {
  const args = ['--mute-audio', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--enable-webgl',
    '--font-render-hinting=none', '--disable-lcd-text'];
  const custom = process.env.COQUI_QA_CHROME;
  if (custom) return chromium.launch({ args, executablePath: custom });
  if (existsSync(chromium.executablePath())) return chromium.launch({ args });
  const cache = join(homedir(), 'Library/Caches/ms-playwright');
  if (existsSync(cache)) {
    for (const dir of readdirSync(cache).filter((d) => d.startsWith('chromium_headless_shell-')).sort().reverse()) {
      for (const arch of ['chrome-headless-shell-mac-arm64', 'chrome-headless-shell-mac-x64', 'chrome-headless-shell-linux']) {
        const exe = join(cache, dir, arch, 'chrome-headless-shell');
        if (existsSync(exe)) return chromium.launch({ args, executablePath: exe });
      }
    }
  }
  return chromium.launch({ args, channel: 'chrome' });
}

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.otf': 'font/otf', '.ttf': 'font/ttf', '.woff2': 'font/woff2', '.png': 'image/png',
  '.css': 'text/css', '.svg': 'image/svg+xml', '.map': 'application/json', '.ico': 'image/x-icon',
};

/** Tiny static server for a built Flutter web dir. Resolves { url, close }. */
export async function serveStatic(root) {
  const base = resolve(root);
  const server = createServer((req, res) => {
    let path = decodeURIComponent((req.url ?? '/').split('?')[0]);
    if (path.endsWith('/')) path += 'index.html';
    const file = normalize(join(base, path));
    if (!file.startsWith(base) || !existsSync(file) || !statSync(file).isFile()) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream', 'cache-control': 'no-store' });
    createReadStream(file).pipe(res);
  });
  await new Promise((ok) => { server.listen(0, '127.0.0.1', ok); });
  const { port } = server.address();
  return { url: `http://127.0.0.1:${String(port)}/`, close: () => new Promise((ok) => { server.close(ok); }) };
}

export const sleep = (ms) => new Promise((ok) => { setTimeout(ok, ms); });
