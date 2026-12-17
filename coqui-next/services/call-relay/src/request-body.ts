import type { CallCatalog, CallSpec } from './catalog.ts';
import { REFUSED_FIELDS, type Limits } from './wire.ts';

export type BodyResult =
  | {
      readonly kind: 'ok';
      readonly spec: CallSpec;
      readonly wordsOpen: readonly string[];
      readonly wordsHeard: readonly string[];
    }
  | { readonly kind: 'invalid'; readonly message: string };

const MAX_ENTRY_UNITS = 64;
const INVALID: BodyResult = { kind: 'invalid', message: 'The request could not be accepted.' };
export const INVALID_BODY: BodyResult = INVALID;

function norm(value: string): string {
  return value.normalize('NFC').trim().toLocaleLowerCase('es');
}

function byteLength(value: string): number {
  return new TextEncoder().encode(value).length;
}

function capList(words: readonly string[], limits: Limits): string[] {
  const out: string[] = [];
  let bytes = 0;
  for (const word of words) {
    if (out.length >= limits.maxWordsPerList) break;
    const next = bytes + byteLength(word);
    if (next > limits.maxWordBytesPerList) break;
    out.push(word);
    bytes = next;
  }
  return out;
}

function sanitiseList(input: unknown[], spec: CallSpec, limits: Limits): string[] {
  const allowed = new Map<string, string>();
  for (const word of spec.words) {
    const key = norm(word);
    if (!allowed.has(key)) allowed.set(key, word);
  }
  const picked: string[] = [];
  const seen = new Set<string>();
  for (const entry of input) {
    if (typeof entry !== 'string' || entry.length > MAX_ENTRY_UNITS) continue;
    const key = norm(entry);
    const server = allowed.get(key);
    if (server === undefined || seen.has(key)) continue;
    seen.add(key);
    picked.push(server);
  }
  return capList(picked, limits);
}

function requiredString(record: Record<string, unknown>, key: string): string | null {
  const value = record[key];
  return typeof value === 'string' && value !== '' ? value : null;
}

export function parseCallTokenBody(text: string, catalog: CallCatalog, limits: Limits): BodyResult {
  if (byteLength(text) > limits.maxBodyBytes) return INVALID;
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return INVALID;
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return INVALID;
  const record = parsed as Record<string, unknown>;
  for (const field of REFUSED_FIELDS) {
    if (Object.hasOwn(record, field)) return INVALID;
  }
  const language = requiredString(record, 'language');
  const placeId = requiredString(record, 'placeId');
  const callId = requiredString(record, 'callId');
  if (language === null || placeId === null || callId === null) return INVALID;
  const spec = catalog.find(language, placeId, callId);
  if (spec === null) return INVALID;
  const open = record['wordsOpen'];
  const heard = record['wordsHeard'];
  if (open !== undefined && !Array.isArray(open)) return INVALID;
  if (heard !== undefined && !Array.isArray(heard)) return INVALID;
  let wordsOpen = open === undefined ? [] : sanitiseList(open as unknown[], spec, limits);
  if (wordsOpen.length === 0) wordsOpen = capList(spec.words, limits);
  const wordsHeard = heard === undefined ? [] : sanitiseList(heard as unknown[], spec, limits);
  return { kind: 'ok', spec, wordsOpen, wordsHeard };
}

// Reads the body as a stream and gives up as soon as it passes maxBytes.
export async function readBodyText(request: Request, maxBytes: number): Promise<string | null> {
  const declared = Number(request.headers.get('Content-Length') ?? '0');
  if (declared > maxBytes) return null;
  if (request.body === null) return '';
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const joined = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    joined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(joined);
}
