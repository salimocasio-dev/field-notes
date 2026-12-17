// Asks our call server (page 25, section 8) for a single-use call ticket. The phone never talks to
// ElevenLabs: the answer must be a wss: address on the same host as the token URL. Every error
// has a fixed text; nothing the server or the user's credentials said is ever put in one.
import {
  CallStartError,
  makeSignedUrlCallToken,
  type CallBrief,
  type CallToken,
  type CallTokenRequestOptions,
  type CallTokenSource,
} from '@coqui/contracts';
import { deferred, startTimeout, type StartTimer } from '../audio/timers';
import type { AppCheckTokenProvider, CallCredentialProvider } from './call-ports';
import { checkedTokenUrl, checkSignedUrl } from './call-url';

export interface CallTokenSourceOptions {
  /** `https://<call server>/v1/call-token`. */
  tokenUrl: string;
  language: string;
  credentials: CallCredentialProvider;
  appCheck: AppCheckTokenProvider;
  fetch?: typeof fetch;
  /** Default 10000. */
  timeoutMs?: number;
  nowMs?: () => number;
  startTimer?: StartTimer;
}

const MAX_WORDS = 80;
const MAX_CALL_SECONDS = 3600;

/** The fixed text of each kind of refusal; nothing a server said is ever used instead. */
export const CALL_START_MESSAGES = {
  authRequired: 'Sign-in is needed for calls.',
  dailyLimit: 'No calls left today.',
  serviceBusy: 'Calls are busy right now.',
  failed: 'The call could not start.',
} as const;
const UNUSABLE = 'The call server sent an unusable answer.';
const UNREACHABLE = 'The call server could not be reached.';
const NO_APP_CHECK = 'The app check did not pass.';

const words = (list: readonly string[] | undefined): string[] =>
  (list ?? [])
    .filter((word): word is string => typeof word === 'string' && word !== '')
    .slice(0, MAX_WORDS);

const unusable = (): CallStartError => new CallStartError('failed', UNUSABLE);

function isCount(value: unknown): value is number | null {
  return value === null || (typeof value === 'number' && Number.isInteger(value) && value >= 0);
}

function readRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function tokenFrom(body: unknown, tokenUrl: string, now: number): CallToken {
  const record = readRecord(body);
  if (record === null) throw unusable();
  const conversationToken = record['conversationToken'];
  if (conversationToken !== null && conversationToken !== undefined) throw unusable();
  if (record['connectionType'] !== 'websocket') throw unusable();
  const signedUrl = checkSignedUrl(record['signedUrl'], tokenUrl);
  if (signedUrl === null) throw unusable();
  const expires = record['expiresAt'];
  if (typeof expires !== 'string') throw unusable();
  const expiresAtMs = Date.parse(expires);
  if (!Number.isFinite(expiresAtMs) || expiresAtMs <= now) throw unusable();
  const seconds = record['maxDurationSeconds'] ?? null;
  if (
    seconds !== null &&
    (typeof seconds !== 'number' || !Number.isFinite(seconds) || seconds <= 0 || seconds > MAX_CALL_SECONDS)
  ) {
    throw unusable();
  }
  const dailyLimit = record['dailyLimit'] ?? null;
  const remainingToday = record['remainingToday'] ?? null;
  if (!isCount(dailyLimit) || !isCount(remainingToday)) throw unusable();
  return makeSignedUrlCallToken(signedUrl, {
    expiresAtMs,
    maxDurationSeconds: seconds,
    dailyLimit,
    remainingToday,
  });
}

function refusal(status: number, body: unknown): CallStartError {
  const error = readRecord(readRecord(body)?.['error']);
  const code = typeof error?.['code'] === 'string' ? error['code'] : '';
  if (status === 401 && (code === 'auth_required' || code === 'auth_invalid')) {
    return new CallStartError('authRequired', CALL_START_MESSAGES.authRequired);
  }
  if (status === 429 && code === 'daily_limit_reached') {
    return new CallStartError('dailyLimit', CALL_START_MESSAGES.dailyLimit);
  }
  if (status === 503 && code === 'service_busy') {
    return new CallStartError('serviceBusy', CALL_START_MESSAGES.serviceBusy);
  }
  return new CallStartError('failed', CALL_START_MESSAGES.failed);
}

/** A token source whose request can be cancelled; still a `CallTokenSource`. */
export interface CancellableCallTokenSource extends CallTokenSource {
  fetchToken(
    brief: CallBrief,
    options?: CallTokenRequestOptions & { signal?: AbortSignal | undefined },
  ): Promise<CallToken>;
}

export function createCallTokenSource(options: CallTokenSourceOptions): CancellableCallTokenSource {
  const url = checkedTokenUrl(options.tokenUrl);
  if (options.language.trim() === '') throw new TypeError('language must not be empty.');
  const timeoutMs = options.timeoutMs ?? 10_000;
  const startTimer = options.startTimer ?? startTimeout;
  const nowMs = options.nowMs ?? Date.now;

  async function credentialOrThrow(): Promise<string> {
    let credential: string | null;
    try {
      credential = await options.credentials.credential();
    } catch {
      credential = null;
    }
    if (typeof credential !== 'string' || credential === '') {
      throw new CallStartError('authRequired', CALL_START_MESSAGES.authRequired);
    }
    return credential;
  }

  async function appCheckOrThrow(): Promise<string> {
    let token: string | null;
    try {
      token = await options.appCheck.limitedUseToken();
    } catch {
      token = null;
    }
    if (typeof token !== 'string' || token === '') {
      throw new CallStartError('failed', NO_APP_CHECK);
    }
    return token;
  }

  return {
    async fetchToken(
      brief: CallBrief,
      request?: CallTokenRequestOptions & { signal?: AbortSignal | undefined },
    ): Promise<CallToken> {
      const outer = request?.signal;
      // One abort for the whole request: the caller's signal or the time limit ends the waits for
      // the providers as well as the fetch.
      const controller = new AbortController();
      const wasAborted = (): boolean => controller.signal.aborted;
      const aborted = deferred<'aborted'>();
      const cancel = (): void => {
        controller.abort();
        aborted.resolve('aborted');
      };
      if (outer?.aborted === true) throw new CallStartError('failed', CALL_START_MESSAGES.failed);
      outer?.addEventListener('abort', cancel, { once: true });
      const cancelTimer = startTimer(timeoutMs, cancel);
      const waitFor = async <T>(work: Promise<T>): Promise<T> => {
        const first = await Promise.race([work, aborted.promise]);
        if (first === 'aborted') throw new CallStartError('failed', CALL_START_MESSAGES.failed);
        return first;
      };
      let status: number;
      let text: string;
      try {
        const credential = await waitFor(credentialOrThrow());
        // an abort that landed with the answer stops the second provider from being asked
        if (wasAborted()) throw new CallStartError('failed', CALL_START_MESSAGES.failed);
        const appCheck = await waitFor(appCheckOrThrow());
        // an abort that landed together with the answer still wins: nothing is sent
        if (wasAborted()) throw new CallStartError('failed', CALL_START_MESSAGES.failed);
        const body = JSON.stringify({
          language: options.language,
          placeId: brief.placeId,
          callId: brief.id,
          wordsOpen: words(request?.wordsOpen),
          wordsHeard: words(request?.wordsHeard),
        });
        try {
          const response = await (options.fetch ?? globalThis.fetch)(url.toString(), {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Authorization: `Bearer ${credential}`,
              'X-Firebase-AppCheck': appCheck,
            },
            body,
            credentials: 'omit',
            cache: 'no-store',
            redirect: 'error',
            signal: controller.signal,
          });
          status = response.status;
          text = await response.text();
        } catch {
          throw new CallStartError('failed', UNREACHABLE);
        }
      } finally {
        cancelTimer();
        outer?.removeEventListener('abort', cancel);
      }
      let parsed: unknown;
      try {
        parsed = JSON.parse(text);
      } catch {
        parsed = null;
      }
      if (status !== 200) throw refusal(status, parsed);
      return tokenFrom(parsed, url.toString(), nowMs());
    },
  };
}
