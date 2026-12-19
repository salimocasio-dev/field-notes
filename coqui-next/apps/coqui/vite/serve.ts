import { createReadStream, statSync } from 'node:fs';
import { extname } from 'node:path';
import type { IncomingMessage, ServerResponse } from 'node:http';

const TYPES: Readonly<Record<string, string>> = {
  '.glb': 'model/gltf-binary',
  '.ink': 'text/plain; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.md': 'text/markdown; charset=utf-8',
  '.mp3': 'audio/mpeg',
  '.png': 'image/png',
  '.tsv': 'text/tab-separated-values; charset=utf-8',
  '.ttf': 'font/ttf',
};

/** The request's path below the server's root, decoded; null when it could leave a folder. */
export function requestPath(url: string | undefined): string | null {
  const raw = (url ?? '').split(/[?#]/u)[0] ?? '';
  let decoded: string;
  try {
    decoded = decodeURIComponent(raw);
  } catch {
    return null;
  }
  const path = decoded.replace(/^\/+/u, '');
  if (path === '' || path.includes('\\') || path.includes('\0')) return null;
  return path.split('/').some((part) => part === '' || part.startsWith('.')) ? null : path;
}

export function isFile(file: string): boolean {
  try {
    return statSync(file).isFile();
  } catch {
    return false;
  }
}

/** Sends `file`, or a plain 404: never the app's HTML page in place of a missing file. */
export function sendFile(response: ServerResponse, file: string | null): void {
  if (file === null || !isFile(file)) {
    response.statusCode = 404;
    response.setHeader('Content-Type', 'text/plain; charset=utf-8');
    response.end('Not found');
    return;
  }
  response.statusCode = 200;
  response.setHeader('Content-Type', TYPES[extname(file)] ?? 'application/octet-stream');
  createReadStream(file).pipe(response);
}

export type Middleware = (request: IncomingMessage, response: ServerResponse, next: () => void) => void;
