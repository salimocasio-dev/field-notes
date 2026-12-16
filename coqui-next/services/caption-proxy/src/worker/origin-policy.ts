/** Restricted browser-origin policy: fail closed, https only, never loopback. */

import { isLoopbackHost } from '../loopback.ts';

export type OriginDecision =
  | { readonly kind: 'native' }
  | { readonly kind: 'allowed'; readonly origin: string }
  | { readonly kind: 'blocked' };

function normalizeEntry(entry: string): string | null {
  let url: URL;
  try {
    url = new URL(entry);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:') return null;
  if (url.username !== '' || url.password !== '') return null;
  if (url.pathname !== '' && url.pathname !== '/') return null;
  if (url.search !== '' || url.hash !== '') return null;
  if (isLoopbackHost(url.hostname)) return null;
  return url.origin;
}

export function parseAllowedOrigins(raw: string | undefined): ReadonlySet<string> {
  const out = new Set<string>();
  if (!raw) return out;
  for (const part of raw.split(',')) {
    const trimmed = part.trim();
    if (trimmed === '') continue;
    const origin = normalizeEntry(trimmed);
    if (origin !== null) out.add(origin);
  }
  return out;
}

export function decideOrigin(
  originHeader: string | null,
  allowed: ReadonlySet<string>,
): OriginDecision {
  if (originHeader === null) return { kind: 'native' };
  return allowed.has(originHeader)
    ? { kind: 'allowed', origin: originHeader }
    : { kind: 'blocked' };
}

export function corsHeaders(decision: OriginDecision): Record<string, string> {
  if (decision.kind === 'allowed') {
    return {
      'Access-Control-Allow-Origin': decision.origin,
      'Access-Control-Allow-Methods': 'GET, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type',
      Vary: 'Origin',
    };
  }
  return { Vary: 'Origin' };
}
