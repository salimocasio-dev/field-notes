import { checkAppCheck } from './app-check.ts';
import { identifyCaller, parseBearer } from './credentials.ts';
import type { RelayContext } from './context.ts';
import { UpstreamError } from './errors.ts';
import { checkOrigin } from './origin.ts';
import { maxDurationSeconds } from './catalog.ts';
import type { ReserveResult } from './quota.ts';
import { INVALID_BODY, parseCallTokenBody, readBodyText } from './request-body.ts';
import { hashTicket, mintTicket, signedUrl } from './tickets.ts';
import {
  HEADER_APP_CHECK,
  HEADER_AUTHORIZATION,
  HEADER_ORIGIN,
  TOKEN_PATH,
  errorResponse,
  json,
  nextUtcMidnightMs,
  type ErrorCode,
} from './wire.ts';

interface Outcome {
  readonly response: Response;
  readonly code?: ErrorCode;
  readonly callerId?: string;
}

const CORS_HEADERS = 'Authorization, Content-Type, X-Firebase-AppCheck';

function fail(
  status: number,
  code: ErrorCode,
  message: string,
  extra: Readonly<Record<string, unknown>> = {},
  headers: Readonly<Record<string, string>> = {},
): Outcome {
  return { response: errorResponse(status, code, message, extra, headers), code };
}

function withCors(response: Response, origin: string | null, allowed: boolean): Response {
  const headers = new Headers(response.headers);
  headers.append('Vary', 'Origin');
  if (allowed && origin !== null) headers.set('Access-Control-Allow-Origin', origin);
  return new Response(response.body, { status: response.status, headers });
}

function untilMidnight(now: number): { retryAfter: string; resetsAt: string } {
  const reset = nextUtcMidnightMs(now);
  return {
    retryAfter: String(Math.max(1, Math.ceil((reset - now) / 1000))),
    resetsAt: new Date(reset).toISOString(),
  };
}

async function processToken(request: Request, ctx: RelayContext, origin: string | null): Promise<Outcome> {
  const { config, deps, quota, catalog } = ctx;
  const limits = config.limits;
  const originCheck = checkOrigin(origin, config);
  if (originCheck.kind === 'refused') {
    return fail(403, 'origin_not_allowed', 'This origin is not allowed.');
  }
  const bearer = parseBearer(request.headers.get(HEADER_AUTHORIZATION));
  if (bearer === null) return fail(401, 'auth_required', 'Sign-in is required.');
  const caller = await identifyCaller(bearer, deps, config, deps.clock.now());
  if (caller.kind === 'invalid') return fail(401, 'auth_invalid', 'Sign-in was not accepted.');
  const counted = await quota.countTokenRequest(caller.callerId);
  if (counted.kind === 'invalid_caller') return fail(401, 'auth_invalid', 'Sign-in was not accepted.');
  const base = { callerId: caller.callerId };
  if (counted.kind === 'too_many_requests') {
    const now = deps.clock.now();
    const { retryAfter, resetsAt } = untilMidnight(now);
    const out = fail(429, 'too_many_requests', 'Too many requests today.', { resetsAt }, { 'Retry-After': retryAfter });
    return { ...out, ...base };
  }
  const appCheck = await checkAppCheck(
    request.headers.get(HEADER_APP_CHECK),
    originCheck.app,
    deps,
    config,
  );
  if (appCheck.kind === 'missing' || appCheck.kind === 'failed') {
    return { ...fail(401, 'app_check_failed', 'App check was not accepted.'), ...base };
  }
  if (appCheck.kind === 'origin_mismatch') {
    return { ...fail(403, 'origin_not_allowed', 'This origin is not allowed.'), ...base };
  }
  const text = await readBodyText(request, limits.maxBodyBytes);
  const body = text === null ? INVALID_BODY : parseCallTokenBody(text, catalog, limits);
  if (body.kind === 'invalid') return { ...fail(400, 'invalid_request', body.message), ...base };
  const ticket = mintTicket(deps.random);
  const reserved = await quota.reserve(
    caller.callerId,
    appCheck.appId,
    {
      language: body.spec.language,
      placeId: body.spec.placeId,
      callId: body.spec.callId,
      wordsOpen: body.wordsOpen,
      wordsHeard: body.wordsHeard,
    },
    await hashTicket(ticket),
  );
  const now = deps.clock.now();
  const out = reservationOutcome(reserved, now, limits.perCallerDaily);
  if (out !== null) return { ...out, ...base };
  if (reserved.kind !== 'ok') return { ...fail(401, 'auth_invalid', 'Sign-in was not accepted.'), ...base };
  const duration = maxDurationSeconds(body.spec, limits);
  const response = json(200, {
    signedUrl: signedUrl(config, ticket),
    conversationToken: null,
    connectionType: 'websocket',
    expiresAt: new Date(now + limits.ticketTtlMs).toISOString(),
    maxDurationSeconds: duration,
    dailyLimit: limits.perCallerDaily,
    remainingToday: reserved.remainingToday,
  });
  return { response, ...base };
}

function reservationOutcome(
  reserved: ReserveResult,
  now: number,
  dailyLimit: number,
): Outcome | null {
  const midnight = untilMidnight(now);
  switch (reserved.kind) {
    case 'concurrent_call_active':
      return fail(429, 'concurrent_call_active', 'A call is already open or starting.');
    case 'daily_limit_reached':
      return fail(
        429,
        'daily_limit_reached',
        'Danny is done for today.',
        { resetsAt: midnight.resetsAt, dailyLimit, remainingToday: 0 },
        { 'Retry-After': midnight.retryAfter },
      );
    case 'service_busy_daily':
      return fail(503, 'service_busy', 'Danny is busy.', { resetsAt: midnight.resetsAt }, { 'Retry-After': midnight.retryAfter });
    case 'service_busy_concurrent':
      return fail(
        503,
        'service_busy',
        'Danny is busy.',
        { resetsAt: new Date(now + 60_000).toISOString() },
        { 'Retry-After': '60' },
      );
    default:
      return null;
  }
}

export async function handleCallTokenRequest(request: Request, ctx: RelayContext): Promise<Response> {
  const origin = request.headers.get(HEADER_ORIGIN);
  const allowed = checkOrigin(origin, ctx.config).kind === 'ok';
  let outcome: Outcome;
  if (request.method === 'OPTIONS') {
    outcome = allowed
      ? {
          response: new Response(null, {
            status: 204,
            headers: {
              'Access-Control-Allow-Methods': 'POST',
              'Access-Control-Allow-Headers': CORS_HEADERS,
              'Access-Control-Max-Age': '600',
            },
          }),
        }
      : fail(403, 'origin_not_allowed', 'This origin is not allowed.');
  } else if (request.method !== 'POST') {
    outcome = fail(405, 'method_not_allowed', 'Use POST.');
  } else {
    try {
      outcome = await processToken(request, ctx, origin);
    } catch (error: unknown) {
      outcome =
        error instanceof UpstreamError
          ? fail(503, 'upstream_unavailable', 'Calls are not available right now.')
          : fail(500, 'internal', 'Something went wrong.');
    }
  }
  const response = withCors(outcome.response, origin, allowed);
  ctx.deps.logger.event({
    event: 'call_token',
    path: TOKEN_PATH,
    status: response.status,
    ...(outcome.code === undefined ? {} : { code: outcome.code }),
    ...(outcome.callerId === undefined ? {} : { callerId: outcome.callerId }),
  });
  return response;
}
