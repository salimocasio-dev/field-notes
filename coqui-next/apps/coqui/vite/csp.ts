import { checkedTokenUrl } from '@coqui/platform';
import type { Plugin } from 'vite';

// The dev server needs React's inline preamble, injected styles and the reload socket. The built
// page keeps the strict policy of index.html: this plugin runs only while serving source.
export const DEV_CSP = [
  "default-src 'none'",
  "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https://i.ytimg.com",
  "font-src 'self' data:",
  "media-src 'self' blob:",
  "connect-src 'self' blob: data: ws: wss:",
  "worker-src 'self' blob:",
  "frame-src https://www.youtube-nocookie.com",
  "object-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
].join('; ');

const policy = /(http-equiv="Content-Security-Policy"\s+content=")([^"]*)(")/;
const CONNECT_SRC = /(connect-src [^;"]*)/;

/**
 * The call server's token address from the build setting `COQUI_CALL_TOKEN_URL`, checked as
 * strictly as the app checks it (https, `…/v1/call-token`, no query, no sign-in part, not the voice
 * provider). Unset or empty is no call server: null. A setting that is wrong stops the build.
 */
export function callTokenUrlSetting(value: string | undefined): string | null {
  if (value === undefined || value === '') return null;
  try {
    return checkedTokenUrl(value).href;
  } catch (error) {
    const reason = error instanceof Error ? error.message : 'it is not an https address';
    throw new Error(`COQUI_CALL_TOKEN_URL is not usable: ${reason}`, { cause: error });
  }
}

/** The one https origin of the call server and its `wss:` equivalent: all a call may reach. */
export function callServerOrigins(tokenUrl: string): readonly [string, string] {
  const { host } = new URL(tokenUrl);
  return [`https://${host}`, `wss://${host}`];
}

/** `html` with the call server added to its policy's `connect-src`; throws when there is none to add to. */
export function allowCallServer(html: string, tokenUrl: string): string {
  const found = policy.exec(html);
  const connect = found?.[2] === undefined ? null : CONNECT_SRC.exec(found[2]);
  if (found === null || connect === null) {
    throw new Error('index.html has no connect-src in its policy to add the call server to.');
  }
  const origins = callServerOrigins(tokenUrl).join(' ');
  return html.replace(policy, (_all, head: string, content: string, tail: string) =>
    `${head}${content.replace(CONNECT_SRC, `$1 ${origins}`)}${tail}`,
  );
}

/** The dev policy, with the call server when the build names one. */
export function devPolicy(tokenUrl: string | null): string {
  if (tokenUrl === null) return DEV_CSP;
  return DEV_CSP.replace(CONNECT_SRC, `$1 ${callServerOrigins(tokenUrl).join(' ')}`);
}

export function devContentSecurityPolicy(tokenUrl: string | null = null): Plugin {
  return {
    name: 'coqui-dev-csp',
    apply: (_config, env) => env.command === 'serve' && env.isPreview !== true,
    transformIndexHtml: (html) => html.replace(policy, `$1${devPolicy(tokenUrl)}$3`),
  };
}

/** The built page's policy with the call server added. With no call server this is not used at all. */
export function callServerPolicy(tokenUrl: string): Plugin {
  return {
    name: 'coqui-call-csp',
    apply: 'build',
    transformIndexHtml: (html) => allowCallServer(html, tokenUrl),
  };
}
