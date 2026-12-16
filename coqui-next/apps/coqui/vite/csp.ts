import type { Plugin } from 'vite';

// The dev server needs React's inline preamble, injected styles and the reload socket. The built
// page keeps the strict policy of index.html: this plugin runs only while serving source.
export const DEV_CSP = [
  "default-src 'none'",
  "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "font-src 'self' data:",
  "media-src 'self' blob:",
  "connect-src 'self' blob: data: ws: wss:",
  "worker-src 'self' blob:",
  "frame-src 'none'",
  "object-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
].join('; ');

const policy = /(http-equiv="Content-Security-Policy"\s+content=")[^"]*(")/;

export function devContentSecurityPolicy(): Plugin {
  return {
    name: 'coqui-dev-csp',
    apply: (_config, env) => env.command === 'serve' && env.isPreview !== true,
    transformIndexHtml: (html) => html.replace(policy, `$1${DEV_CSP}$2`),
  };
}
