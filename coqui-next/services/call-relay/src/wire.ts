export const TOKEN_PATH = '/v1/call-token';
export const SOCKET_PATH = '/v1/call/ws';

export const HEADER_AUTHORIZATION = 'Authorization';
export const HEADER_APP_CHECK = 'X-Firebase-AppCheck';
export const HEADER_ORIGIN = 'Origin';

export type ErrorCode =
  | 'invalid_request'
  | 'auth_required'
  | 'auth_invalid'
  | 'app_check_failed'
  | 'origin_not_allowed'
  | 'daily_limit_reached'
  | 'concurrent_call_active'
  | 'too_many_requests'
  | 'service_busy'
  | 'upstream_unavailable'
  | 'not_found'
  | 'method_not_allowed'
  | 'upgrade_required'
  | 'internal';

export interface Limits {
  readonly perCallerConcurrent: number;
  readonly perCallerDaily: number;
  readonly globalDaily: number;
  readonly globalConcurrent: number;
  readonly tokenRequestsDaily: number;
  readonly maxTurns: number;
  readonly maxCallSeconds: number;
  readonly goodbyeSeconds: number;
  readonly ticketTtlMs: number;
  readonly authTimeoutMs: number;
  readonly leaseTtlMs: number;
  readonly leaseRenewMs: number;
  readonly leaseSafetyMs: number;
  readonly maxWordsPerList: number;
  readonly maxWordBytesPerList: number;
  readonly maxBodyBytes: number;
  readonly maxAuthMessageChars: number;
  readonly stopConfirmMs: number;
  readonly confirmTimeoutMs: number;
}

export const DEFAULT_LIMITS: Limits = Object.freeze({
  perCallerConcurrent: 1,
  perCallerDaily: 3,
  globalDaily: 12,
  globalConcurrent: 2,
  tokenRequestsDaily: 10,
  maxTurns: 100,
  maxCallSeconds: 420,
  goodbyeSeconds: 15,
  ticketTtlMs: 60_000,
  authTimeoutMs: 5_000,
  leaseTtlMs: 60_000,
  leaseRenewMs: 20_000,
  leaseSafetyMs: 5_000,
  maxWordsPerList: 80,
  maxWordBytesPerList: 1200,
  maxBodyBytes: 16_384,
  maxAuthMessageChars: 8192,
  stopConfirmMs: 3_000,
  confirmTimeoutMs: 10_000,
});

export const REFUSED_FIELDS: readonly string[] = Object.freeze([
  'agentId',
  'place',
  'job',
  'opening',
  'minutes',
  'prompt',
  'overrides',
  'dynamicVariables',
  'conversation_config_override',
  'custom_llm_extra_body',
]);

export function json(
  status: number,
  body: unknown,
  extraHeaders: Readonly<Record<string, string>> = {},
): Response {
  const headers = new Headers(extraHeaders);
  headers.set('Content-Type', 'application/json');
  headers.set('Cache-Control', 'no-store');
  return new Response(JSON.stringify(body), { status, headers });
}

export function errorResponse(
  status: number,
  code: ErrorCode,
  message: string,
  extra: Readonly<Record<string, unknown>> = {},
  extraHeaders: Readonly<Record<string, string>> = {},
): Response {
  return json(status, { error: { code, message, ...extra } }, extraHeaders);
}

const DAY_MS = 86_400_000;

export function nextUtcMidnightMs(nowMs: number): number {
  return (Math.floor(nowMs / DAY_MS) + 1) * DAY_MS;
}

export function utcDay(nowMs: number): string {
  return new Date(nowMs).toISOString().slice(0, 10);
}
