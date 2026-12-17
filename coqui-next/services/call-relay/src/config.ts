import { DEFAULT_LIMITS, type Limits } from './wire.ts';

export type AppKind = 'ios' | 'android' | 'web';

const APP_KINDS: readonly AppKind[] = ['ios', 'android', 'web'];

export interface RelayConfig {
  readonly publicWsBase: string;
  readonly origins: ReadonlyMap<string, AppKind>;
  readonly appIds: Readonly<Record<AppKind, string>>;
  readonly allowTesterCodes: boolean;
  readonly testerCodesSalt: string;
  readonly limits: Limits;
}

export interface RelayConfigInput {
  readonly publicWsBase: string;
  readonly origins: ReadonlyMap<string, AppKind> | Readonly<Record<string, AppKind>>;
  readonly appIds: Readonly<Record<AppKind, string>>;
  readonly allowTesterCodes: boolean;
  readonly testerCodesSalt: string;
  readonly limitsForTests?: Limits;
}

function isAppKind(value: string): value is AppKind {
  return APP_KINDS.some((kind) => kind === value);
}

function validateBase(base: string): string {
  let url: URL;
  try {
    url = new URL(base);
  } catch {
    throw new TypeError('publicWsBase must be a valid URL');
  }
  if (url.protocol !== 'wss:') throw new TypeError('publicWsBase must use wss:');
  if (url.username !== '' || url.password !== '') {
    throw new TypeError('publicWsBase must not carry credentials');
  }
  if (url.search !== '' || url.hash !== '' || base.includes('?') || base.includes('#')) {
    throw new TypeError('publicWsBase must not have a query or fragment');
  }
  if (url.pathname !== '/' && url.pathname !== '') {
    throw new TypeError('publicWsBase must not have a path');
  }
  return `wss://${url.host}`;
}

function toOriginMap(
  origins: ReadonlyMap<string, AppKind> | Readonly<Record<string, AppKind>>,
): ReadonlyMap<string, AppKind> {
  const entries: Array<readonly [string, AppKind]> = [];
  if (origins instanceof Map) entries.push(...origins.entries());
  else entries.push(...Object.entries<AppKind>(origins as Readonly<Record<string, AppKind>>));
  if (entries.length === 0) throw new TypeError('at least one origin is required');
  const out = new Map<string, AppKind>();
  for (const [origin, kind] of entries) {
    if (origin === '' || origin.includes('*')) throw new TypeError('origins must be exact');
    if (!isAppKind(kind)) throw new TypeError('origin must map to a known app kind');
    out.set(origin, kind);
  }
  return out;
}

export function createRelayConfig(input: RelayConfigInput): RelayConfig {
  const publicWsBase = validateBase(input.publicWsBase);
  const origins = toOriginMap(input.origins);
  const ids = APP_KINDS.map((kind) => input.appIds[kind]);
  if (ids.some((id) => typeof id !== 'string' || id === '')) {
    throw new TypeError('all three app ids are required');
  }
  if (new Set(ids).size !== ids.length) throw new TypeError('app ids must be distinct');
  if (input.allowTesterCodes && input.testerCodesSalt.length < 16) {
    throw new TypeError('testerCodesSalt must be at least 16 characters');
  }
  return Object.freeze({
    publicWsBase,
    origins,
    appIds: Object.freeze({
      ios: input.appIds.ios,
      android: input.appIds.android,
      web: input.appIds.web,
    }),
    allowTesterCodes: input.allowTesterCodes,
    testerCodesSalt: input.testerCodesSalt,
    limits: input.limitsForTests ?? DEFAULT_LIMITS,
  });
}

function parseOrigins(raw: string | undefined): Map<string, AppKind> {
  const out = new Map<string, AppKind>();
  for (const part of (raw ?? '').split(',')) {
    const trimmed = part.trim();
    if (trimmed === '') continue;
    const at = trimmed.lastIndexOf('=');
    if (at <= 0) throw new TypeError('ALLOWED_ORIGINS entries must be origin=kind');
    const kind = trimmed.slice(at + 1);
    if (!isAppKind(kind)) throw new TypeError('ALLOWED_ORIGINS has an unknown app kind');
    out.set(trimmed.slice(0, at), kind);
  }
  return out;
}

export function relayConfigFromEnv(env: Readonly<Record<string, string | undefined>>): RelayConfig {
  return createRelayConfig({
    publicWsBase: env['CALL_WS_BASE'] ?? '',
    origins: parseOrigins(env['ALLOWED_ORIGINS']),
    appIds: {
      ios: env['APP_ID_IOS'] ?? '',
      android: env['APP_ID_ANDROID'] ?? '',
      web: env['APP_ID_WEB'] ?? '',
    },
    allowTesterCodes: env['ALLOW_TESTER_CODES'] === 'true',
    testerCodesSalt: env['TESTER_CODES_SALT'] ?? '',
  });
}
