import type { RelayConfig } from './config.ts';
import { UpstreamError } from './errors.ts';
import type { IdTokenVerifier, TesterCodeStore } from './ports.ts';

export const TESTER_CODE_RE = /^coqui_t_([A-Za-z0-9]{8})_([A-Za-z0-9]{24})$/;

const MAX_TOKEN_CHARS = 4096;

export function parseBearer(header: string | null): string | null {
  if (header === null || header.length > MAX_TOKEN_CHARS + 7) return null;
  if (header.slice(0, 7).toLowerCase() !== 'bearer ') return null;
  const token = header.slice(7);
  if (token === '' || token.length > MAX_TOKEN_CHARS || /\s/.test(token)) return null;
  return token;
}

export function toHex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function sha256Hex(text: string): Promise<string> {
  return toHex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
}

export function hashTesterCode(salt: string, code: string): Promise<string> {
  return sha256Hex(salt + code);
}

export interface CredentialDeps {
  readonly idTokens: IdTokenVerifier;
  readonly testerCodes: TesterCodeStore;
}

export type CallerResult = { readonly kind: 'ok'; readonly callerId: string } | { readonly kind: 'invalid' };

async function lookupTester(
  token: string,
  match: RegExpExecArray,
  deps: CredentialDeps,
  config: RelayConfig,
  nowMs: number,
): Promise<CallerResult> {
  if (!config.allowTesterCodes) return { kind: 'invalid' };
  const hash = await hashTesterCode(config.testerCodesSalt, token);
  let record;
  try {
    record = await deps.testerCodes.lookup(hash);
  } catch {
    throw new UpstreamError();
  }
  if (record === null || !record.active || record.expiresAtMs <= nowMs) return { kind: 'invalid' };
  if (record.id !== match[1]) return { kind: 'invalid' };
  return { kind: 'ok', callerId: `tester:${record.id}` };
}

export async function identifyCaller(
  token: string,
  deps: CredentialDeps,
  config: RelayConfig,
  nowMs: number,
): Promise<CallerResult> {
  const tester = TESTER_CODE_RE.exec(token);
  if (tester !== null) return lookupTester(token, tester, deps, config, nowMs);
  let result;
  try {
    result = await deps.idTokens.verifyIdToken(token, true);
  } catch {
    throw new UpstreamError();
  }
  if (result.kind !== 'ok' || result.uid === '') return { kind: 'invalid' };
  return { kind: 'ok', callerId: `user:${result.uid}` };
}
