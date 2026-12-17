import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createReadStream } from 'node:fs';
import { mkdtemp, realpath, rm, stat } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, isAbsolute, join, relative, resolve, sep } from 'node:path';

export const workspace = resolve(import.meta.dirname, '../../..');
export const repo = resolve(workspace, '..');
export const app = join(workspace, 'apps/coqui');

export async function withScratch<T>(work: (directory: string) => Promise<T>): Promise<T> {
  const directory = await mkdtemp(join(tmpdir(), 'coqui-acceptance-'));
  try {
    return await work(directory);
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
}

export function build(dist: string, starter?: string): void {
  execFileSync(process.execPath, [join(import.meta.dirname, 'build-app.ts'), dist], {
    cwd: app,
    env: {
      ...process.env,
      NODE_ENV: 'production',
      COQUI_BUILD: 'acceptance',
      COQUI_STARTER_PACK_DIR: starter ?? '',
      COQUI_CALL_TOKEN_URL: '',
      COQUI_OPTIONAL_MEDIA: '',
    },
    stdio: 'inherit',
  });
}

const mime = new Map([
  ['.html', 'text/html'],
  ['.js', 'text/javascript'],
  ['.css', 'text/css'],
  ['.json', 'application/json'],
  ['.woff2', 'font/woff2'],
  ['.mp3', 'audio/mpeg'],
  ['.wav', 'audio/wav'],
  ['.png', 'image/png'],
  ['.webp', 'image/webp'],
  ['.svg', 'image/svg+xml'],
  ['.glb', 'model/gltf-binary'],
]);

function inside(root: string, file: string): boolean {
  const path = relative(root, file);
  return path !== '..' && !path.startsWith('..' + sep) && !isAbsolute(path);
}

export async function serve(directory: string) {
  const root = await realpath(directory);
  const server = createServer((request, response) => {
    async function send(): Promise<void> {
      if (request.method !== 'GET' && request.method !== 'HEAD') {
        response.writeHead(405).end();
        return;
      }
      const pathname = decodeURIComponent(new URL(request.url ?? '/', 'http://127.0.0.1').pathname);
      const file = resolve(root, '.' + (pathname === '/' ? '/index.html' : pathname));
      if (!inside(root, file)) {
        response.writeHead(403).end();
        return;
      }
      const resolved = await realpath(file);
      if (!inside(root, resolved)) {
        response.writeHead(403).end();
        return;
      }
      const info = await stat(resolved);
      if (!info.isFile()) {
        response.writeHead(404).end();
        return;
      }
      response.writeHead(200, {
        'Content-Type': mime.get(extname(resolved)) ?? 'application/octet-stream',
        'Content-Length': info.size,
        'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff',
      });
      if (request.method === 'HEAD') response.end();
      else createReadStream(resolved).on('error', () => { response.destroy(); }).pipe(response);
    }
    send().catch(() => {
      if (!response.headersSent) response.writeHead(404).end();
      else response.destroy();
    });
  });
  await new Promise<void>((ready, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', ready);
  });
  const address = server.address();
  assert(address && typeof address === 'object');
  return {
    origin: `http://127.0.0.1:${String(address.port)}`,
    close: () => new Promise<void>((done, reject) => {
      server.close((error) => { if (error) reject(error); else done(); });
      server.closeAllConnections();
    }),
  };
}
