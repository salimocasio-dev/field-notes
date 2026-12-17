import {
  CallStartError,
  makeCallBrief,
  type CallBrief,
  type CallTokenSource,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  checkSignedUrl,
  createCallTokenSource,
  isProviderHost,
  normalizedHost,
  type CallTokenSourceOptions,
} from '../src/index';

const TOKEN_URL = 'https://calls.example.test/v1/call-token';
const CREDENTIAL = 'coqui_t_abcd1234_SECRETCREDENTIAL0000000';
const APP_CHECK = 'APPCHECKTOKEN-SECRET';
const TICKET = 'TICKET-SECRET-123';
const NOW = Date.parse('2026-12-17T18:00:00Z');
const GOOD = {
  signedUrl: `wss://calls.example.test/v1/call/ws?ticket=${TICKET}`,
  conversationToken: null,
  connectionType: 'websocket',
  expiresAt: '2026-12-17T18:01:00Z',
  maxDurationSeconds: 420,
  dailyLimit: 3,
  remainingToday: 2,
};

const brief: CallBrief = makeCallBrief({
  placeId: 'casa',
  id: 'casa_main',
  minutes: 5,
  job: 'secret job',
  opening: 'secret opening',
  title: 'T',
  agentId: 'agent_SECRET',
});

interface Seen {
  url: string;
  init: RequestInit;
}

function setup(
  respond: (seen: Seen) => Response | Promise<Response>,
  overrides: Partial<CallTokenSourceOptions> = {},
) {
  const seen: Seen[] = [];
  const options: CallTokenSourceOptions = {
    tokenUrl: TOKEN_URL,
    language: 'es',
    credentials: { credential: () => Promise.resolve(CREDENTIAL) },
    appCheck: { limitedUseToken: () => Promise.resolve(APP_CHECK) },
    fetch: ((url: string, init: RequestInit) => {
      const entry = { url, init };
      seen.push(entry);
      return Promise.resolve(respond(entry));
    }) as unknown as typeof fetch,
    nowMs: () => NOW,
    ...overrides,
  };
  return { source: createCallTokenSource(options), seen };
}

const json = (status: number, body: unknown): Response =>
  new Response(typeof body === 'string' ? body : JSON.stringify(body), { status });

async function failure(work: Promise<unknown>): Promise<CallStartError> {
  try {
    await work;
  } catch (error) {
    if (error instanceof CallStartError) return error;
    throw error;
  }
  throw new Error('did not reject');
}

function noSecrets(error: Error): void {
  for (const text of [String(error), error.message]) {
    for (const secret of [CREDENTIAL, APP_CHECK, TICKET]) expect(text).not.toContain(secret);
  }
}

describe('the constructor', () => {
  const make = (tokenUrl: string, language = 'es') =>
    createCallTokenSource({
      tokenUrl,
      language,
      credentials: { credential: () => Promise.resolve(null) },
      appCheck: { limitedUseToken: () => Promise.resolve('x') },
    });
  it.each([
    'not a url',
    'http://calls.example.test/v1/call-token',
    'https://u:p@calls.example.test/v1/call-token',
    'https://calls.example.test/v1/call-token?x=1',
    'https://calls.example.test/v1/call-token#x',
    'https://calls.example.test/v1/other',
  ])('refuses %s', (url) => {
    expect(() => make(url)).toThrow(TypeError);
  });
  it.each([
    'https://api.elevenlabs.io/v1/call-token',
    'https://elevenlabs.io/v1/call-token',
    'https://x.elevenlabs.com/v1/call-token',
    'https://API.ElevenLabs.IO./v1/call-token',
  ])('refuses the provider at %s', (url) => {
    expect(() => make(url)).toThrow(TypeError);
  });
  it('is a CallTokenSource', () => {
    const source: CallTokenSource = make(TOKEN_URL);
    expect(typeof source.fetchToken).toBe('function');
  });
  it('refuses an empty language and accepts a prefixed path', () => {
    expect(() => make(TOKEN_URL, '')).toThrow(TypeError);
    expect(() => make('https://calls.example.test/api/v1/call-token')).not.toThrow();
  });
});

describe('the request', () => {
  it('sends exactly the five body keys, the headers and the fetch options', async () => {
    const { source, seen } = setup(() => json(200, GOOD));
    const token = await source.fetchToken(brief, {
      wordsOpen: ['hola', '', 'casa'],
      wordsHeard: ['puerta'],
    });
    expect(seen).toHaveLength(1);
    const [{ url, init }] = seen as [Seen];
    expect(url).toBe(TOKEN_URL);
    expect(init.method).toBe('POST');
    expect(init.headers).toEqual({
      'Content-Type': 'application/json',
      Authorization: `Bearer ${CREDENTIAL}`,
      'X-Firebase-AppCheck': APP_CHECK,
    });
    expect(init.credentials).toBe('omit');
    expect(init.cache).toBe('no-store');
    expect(init.redirect).toBe('error');
    expect(init.signal).toBeInstanceOf(AbortSignal);
    const body = JSON.parse(init.body as string) as Record<string, unknown>;
    expect(Object.keys(body).sort()).toEqual([
      'callId',
      'language',
      'placeId',
      'wordsHeard',
      'wordsOpen',
    ]);
    expect(body).toEqual({
      language: 'es',
      placeId: 'casa',
      callId: 'casa_main',
      wordsOpen: ['hola', 'casa'],
      wordsHeard: ['puerta'],
    });
    expect(init.body).not.toContain('agent');
    expect(init.body).not.toContain('secret');
    expect(token).toMatchObject({
      signedUrl: GOOD.signedUrl,
      conversationToken: null,
      connectionType: 'websocket',
      expiresAtMs: Date.parse(GOOD.expiresAt),
      maxDurationSeconds: 420,
      dailyLimit: 3,
      remainingToday: 2,
    });
  });

  it('keeps at most 80 words and defaults to empty lists', async () => {
    const { source, seen } = setup(() => json(200, GOOD));
    await source.fetchToken(brief, {
      wordsOpen: Array.from({ length: 120 }, (_v, i) => `w${String(i)}`),
    });
    const body = JSON.parse((seen[0] as Seen).init.body as string) as {
      wordsOpen: string[];
      wordsHeard: string[];
    };
    expect(body.wordsOpen).toHaveLength(80);
    expect(body.wordsHeard).toEqual([]);
  });

  it('accepts nulls for the optional numbers', async () => {
    const { source } = setup(() =>
      json(200, { ...GOOD, maxDurationSeconds: null, dailyLimit: null, remainingToday: null }),
    );
    expect(await source.fetchToken(brief)).toMatchObject({
      maxDurationSeconds: null,
      dailyLimit: null,
      remainingToday: null,
    });
  });
});

describe('no credential or App Check', () => {
  const nulls = [null, '', 'throws'] as const;
  it.each(nulls)('a credential of %s is authRequired and nothing is fetched', async (kind) => {
    const { source, seen } = setup(() => json(200, GOOD), {
      credentials: {
        credential: () => (kind === 'throws' ? Promise.reject(new Error(CREDENTIAL)) : Promise.resolve(kind)),
      },
    });
    const error = await failure(source.fetchToken(brief));
    expect([error.kind, error.message]).toEqual(['authRequired', 'Sign-in is needed for calls.']);
    expect(seen).toHaveLength(0);
    noSecrets(error);
  });

  it.each(['', 'throws'])('an App Check of %j is failed and nothing is fetched', async (kind) => {
    const { source, seen } = setup(() => json(200, GOOD), {
      appCheck: {
        limitedUseToken: () => (kind === 'throws' ? Promise.reject(new Error(APP_CHECK)) : Promise.resolve(kind)),
      },
    });
    const error = await failure(source.fetchToken(brief));
    expect([error.kind, error.message]).toEqual(['failed', 'The app check did not pass.']);
    expect(seen).toHaveLength(0);
    noSecrets(error);
  });
});

describe('what the server said', () => {
  const rows: [number, string | null, string, string][] = [
    [401, 'auth_required', 'authRequired', 'Sign-in is needed for calls.'],
    [401, 'auth_invalid', 'authRequired', 'Sign-in is needed for calls.'],
    [429, 'daily_limit_reached', 'dailyLimit', 'No calls left today.'],
    [503, 'service_busy', 'serviceBusy', 'Calls are busy right now.'],
    [401, 'app_check_failed', 'failed', 'The call could not start.'],
    [403, 'origin_not_allowed', 'failed', 'The call could not start.'],
    [429, 'concurrent_call_active', 'failed', 'The call could not start.'],
    [429, 'too_many_requests', 'failed', 'The call could not start.'],
    [503, 'upstream_unavailable', 'failed', 'The call could not start.'],
    [502, 'upstream_unavailable', 'failed', 'The call could not start.'],
    [400, 'invalid_request', 'failed', 'The call could not start.'],
    [500, 'something_new', 'failed', 'The call could not start.'],
    [403, 'daily_limit_reached', 'failed', 'The call could not start.'],
    [429, null, 'failed', 'The call could not start.'],
  ];
  it.each(rows)('%i %s is %s', async (status, code, kind, message) => {
    const body =
      code === null ? 'not json' : { error: { code, message: `server text ${TICKET} ${CREDENTIAL}` } };
    const { source } = setup(() => json(status, body));
    const error = await failure(source.fetchToken(brief));
    expect([error.kind, error.message]).toEqual([kind, message]);
    noSecrets(error);
    expect(error.message).not.toContain('server text');
  });
});

describe('a signed address that is not ours', () => {
  const bad: [string, Record<string, unknown>][] = [
    ['ws:', { signedUrl: `ws://calls.example.test/v1/call/ws?ticket=${TICKET}` }],
    ['https:', { signedUrl: `https://calls.example.test/v1/call/ws?ticket=${TICKET}` }],
    ['another host', { signedUrl: `wss://other.example.test/v1/call/ws?ticket=${TICKET}` }],
    ['another port', { signedUrl: `wss://calls.example.test:8443/v1/call/ws?ticket=${TICKET}` }],
    ['elevenlabs', { signedUrl: `wss://api.elevenlabs.io/v1/call/ws?ticket=${TICKET}` }],
    ['wrong path', { signedUrl: `wss://calls.example.test/v1/other?ticket=${TICKET}` }],
    ['no ticket', { signedUrl: 'wss://calls.example.test/v1/call/ws' }],
    ['empty ticket', { signedUrl: 'wss://calls.example.test/v1/call/ws?ticket=' }],
    ['not a url', { signedUrl: 'nope' }],
    ['not text', { signedUrl: 5 }],
    ['a conversation token', { conversationToken: 'CT' }],
    ['webrtc', { connectionType: 'webrtc' }],
    ['expired', { expiresAt: '2026-12-17T17:59:59Z' }],
    ['expiring now', { expiresAt: '2026-12-17T18:00:00Z' }],
    ['unparsable expiresAt', { expiresAt: 'tomorrow-ish' }],
    ['numeric expiresAt', { expiresAt: 1_800_000_000_000 }],
    ['long call', { maxDurationSeconds: 3601 }],
    ['zero call', { maxDurationSeconds: 0 }],
    ['fractional limit', { dailyLimit: 2.5 }],
    ['negative remaining', { remainingToday: -1 }],
  ];
  it.each(bad)('refuses %s', async (_name, change) => {
    const { source } = setup(() => json(200, { ...GOOD, ...change }));
    const error = await failure(source.fetchToken(brief));
    expect([error.kind, error.message]).toEqual([
      'failed',
      'The call server sent an unusable answer.',
    ]);
    noSecrets(error);
  });

  it('compares hosts with a trailing dot and case folded', async () => {
    const dotted = setup(() => json(200, GOOD), {
      tokenUrl: 'https://Calls.Example.Test./v1/call-token',
    });
    expect((await dotted.source.fetchToken(brief)).signedUrl).toBe(GOOD.signedUrl);
    const other = setup(() =>
      json(200, {
        ...GOOD,
        signedUrl: `wss://calls.example.test./v1/call/ws?ticket=${TICKET}`,
      }),
    );
    expect((await other.source.fetchToken(brief)).connectionType).toBe('websocket');
    const elevenlabs = setup(() =>
      json(200, { ...GOOD, signedUrl: `wss://api.elevenlabs.io./v1/call/ws?ticket=${TICKET}` }),
    );
    expect((await failure(elevenlabs.source.fetchToken(brief))).kind).toBe('failed');
  });

  it('refuses a body that is not an object', async () => {
    const { source } = setup(() => json(200, '[1]'));
    expect((await failure(source.fetchToken(brief))).kind).toBe('failed');
  });

  it('refuses an unreadable 200', async () => {
    const { source } = setup(() => json(200, 'not json'));
    expect((await failure(source.fetchToken(brief))).message).toBe(
      'The call server sent an unusable answer.',
    );
  });
});

describe('cancellation', () => {
  it('an App Check token that arrives after the call was ended sends no request', async () => {
    const abort = new AbortController();
    let release: (token: string) => void = () => undefined;
    const { source, seen } = setup(() => json(200, GOOD), {
      appCheck: {
        limitedUseToken: () =>
          new Promise<string>((resolve) => {
            release = resolve;
          }),
      },
    });
    const work = failure(source.fetchToken(brief, { signal: abort.signal }));
    await Promise.resolve();
    abort.abort();
    release(APP_CHECK);
    const error = await work;
    expect(error.kind).toBe('failed');
    expect(seen).toHaveLength(0);
    noSecrets(error);
  });

  it('a signal aborted already asks for nothing', async () => {
    const abort = new AbortController();
    abort.abort();
    const { source, seen } = setup(() => json(200, GOOD));
    await failure(source.fetchToken(brief, { signal: abort.signal }));
    expect(seen).toHaveLength(0);
  });

  it('an abort during the request aborts the fetch', async () => {
    const abort = new AbortController();
    const { source } = setup(
      ({ init }) =>
        new Promise<Response>((_resolve, reject) => {
          init.signal?.addEventListener('abort', () => {
            reject(new Error('aborted'));
          });
        }),
    );
    const work = failure(source.fetchToken(brief, { signal: abort.signal }));
    for (let i = 0; i < 20; i++) await Promise.resolve();
    abort.abort();
    expect((await work).kind).toBe('failed');
  });
});

describe('cancellation while a provider is stalled', () => {
  it('an abort while App Check stalls rejects at once and leaves nothing pending', async () => {
    const listeners = { added: 0, removed: 0 };
    const abortFn: { run: () => void } = { run: () => undefined };
    const signal = {
      aborted: false,
      addEventListener: (_type: string, fn: () => void) => {
        listeners.added++;
        abortFn.run = fn;
      },
      removeEventListener: () => {
        listeners.removed++;
      },
    } as unknown as AbortSignal;
    const timers = { started: 0, cancelled: 0 };
    const { source, seen } = setup(() => json(200, GOOD), {
      appCheck: { limitedUseToken: () => new Promise<string>(() => undefined) },
      startTimer: () => {
        timers.started++;
        return () => {
          timers.cancelled++;
        };
      },
    });
    const work = failure(source.fetchToken(brief, { signal }));
    for (let i = 0; i < 10; i++) await Promise.resolve();
    expect(listeners.added).toBe(1);
    abortFn.run();
    const error = await work;
    expect([error.kind, error.message]).toEqual(['failed', 'The call could not start.']);
    expect(seen).toHaveLength(0);
    expect(listeners.removed).toBe(1);
    expect([timers.started, timers.cancelled]).toEqual([1, 1]);
    noSecrets(error);
  });

  it('a stalled credential is ended by the time limit', async () => {
    let fire: () => void = () => undefined;
    const { source } = setup(() => json(200, GOOD), {
      credentials: { credential: () => new Promise<string | null>(() => undefined) },
      startTimer: (_ms, run) => {
        fire = run;
        return () => undefined;
      },
    });
    const work = failure(source.fetchToken(brief));
    for (let i = 0; i < 10; i++) await Promise.resolve();
    fire();
    expect((await work).kind).toBe('failed');
  });

  it('listener and timer are cleaned up after a success too', async () => {
    const abort = new AbortController();
    const timers = { started: 0, cancelled: 0 };
    const { source } = setup(() => json(200, GOOD), {
      startTimer: () => {
        timers.started++;
        return () => {
          timers.cancelled++;
        };
      },
    });
    await source.fetchToken(brief, { signal: abort.signal });
    expect([timers.started, timers.cancelled]).toEqual([1, 1]);
  });
});

describe('an abort that lands between the two providers', () => {
  it.each([1, 2, 3])('after %i microtasks the App Check provider is not asked', async (ticks) => {
    const abort = new AbortController();
    let appCheckCalls = 0;
    const { source, seen } = setup(() => json(200, GOOD), {
      appCheck: {
        limitedUseToken: () => {
          appCheckCalls++;
          return Promise.resolve(APP_CHECK);
        },
      },
    });
    const work = failure(source.fetchToken(brief, { signal: abort.signal }));
    for (let i = 0; i < ticks; i++) await Promise.resolve();
    abort.abort();
    const error = await work;
    expect([error.kind, error.message]).toEqual(['failed', 'The call could not start.']);
    expect(appCheckCalls).toBe(0);
    expect(seen).toHaveLength(0);
    noSecrets(error);
  });
});

describe('the host rules', () => {
  it('normalizes hosts', () => {
    expect(normalizedHost(new URL('wss://Calls.Test./x'))).toBe('calls.test');
    expect(normalizedHost(new URL('wss://calls.test:8443/x'))).toBe('calls.test:8443');
    expect(normalizedHost(new URL('wss://calls.test:443/x'))).toBe('calls.test');
  });
  it('knows the provider', () => {
    for (const host of ['elevenlabs.io', 'a.b.elevenlabs.io.', 'ElevenLabs.com', 'x.elevenlabs.com']) {
      expect(isProviderHost(host)).toBe(true);
    }
    for (const host of ['notelevenlabs.io', 'elevenlabs.io.evil.test', 'calls.test']) {
      expect(isProviderHost(host)).toBe(false);
    }
  });
  it('checks a signed address against the token address', () => {
    const good = `wss://calls.example.test/v1/call/ws?ticket=${TICKET}`;
    expect(checkSignedUrl(good, TOKEN_URL)).toBe(good);
    expect(checkSignedUrl(good, 'https://other.test/v1/call-token')).toBeNull();
    expect(checkSignedUrl(5, TOKEN_URL)).toBeNull();
  });
});

describe('the network', () => {
  it('a rejected fetch is "could not be reached"', async () => {
    const { source } = setup(() => Promise.reject(new Error(`boom ${CREDENTIAL}`)));
    const error = await failure(source.fetchToken(brief));
    expect([error.kind, error.message]).toEqual(['failed', 'The call server could not be reached.']);
    noSecrets(error);
  });

  it('a request that takes too long is aborted and fails', async () => {
    let fire: () => void = () => undefined;
    let waited = 0;
    const { source } = setup(
      ({ init }) =>
        new Promise<Response>((_resolve, reject) => {
          init.signal?.addEventListener('abort', () => {
            reject(new Error('aborted'));
          });
        }),
      {
        timeoutMs: 4000,
        startTimer: (ms, run) => {
          waited = ms;
          fire = run;
          return () => undefined;
        },
      },
    );
    const work = source.fetchToken(brief);
    for (let i = 0; i < 20; i++) await Promise.resolve();
    expect(waited).toBe(4000);
    fire();
    const error = await failure(work);
    expect([error.kind, error.message]).toEqual(['failed', 'The call server could not be reached.']);
  });
});
