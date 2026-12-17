// Shared by the review browser test: builds the probe page and serves it to a real Chrome.
import { existsSync, readFileSync, statSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import path from 'node:path';
import { build } from 'vite';

const here = import.meta.dirname;

export const onCi = process.env['CI'] !== undefined && process.env['CI'] !== '';

export function findChrome(): string | undefined {
  const candidates = [process.env['CHROME_PATH'], '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser'];
  return candidates.find((candidate): candidate is string => candidate !== undefined && candidate !== '' && existsSync(candidate));
}

/** Builds the probe page into `<dir>/site` and returns that folder. */
export async function buildProbe(dir: string): Promise<string> {
  const site = path.join(dir, 'site');
  await build({
    root: path.join(here, 'probe'),
    base: './',
    logLevel: 'silent',
    configFile: false,
    // `@coqui/testing` is a test-only package: its development condition names its source.
    resolve: { conditions: ['development'] },
    build: { outDir: site, emptyOutDir: true },
  });
  return site;
}

const types: Readonly<Record<string, string>> = {
  '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.ttf': 'font/ttf', '.woff2': 'font/woff2',
};

/** Serves the built site on a free local port. */
export async function serveSite(site: string): Promise<{ server: Server; port: number }> {
  const server = createServer((request, response) => {
    const name = decodeURIComponent((request.url ?? '/').split('?')[0] ?? '/');
    const file = path.join(site, name === '/' ? 'index.html' : name);
    if (!file.startsWith(site) || !existsSync(file) || !statSync(file).isFile()) {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, { 'content-type': types[path.extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file));
  });
  await new Promise<void>((done) => server.listen(0, '127.0.0.1', done));
  const address = server.address();
  return { server, port: typeof address === 'object' && address ? address.port : 0 };
}
