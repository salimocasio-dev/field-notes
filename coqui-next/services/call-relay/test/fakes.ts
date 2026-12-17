import { hashTesterCode } from '../src/credentials.ts';
import { createRelayConfig, type RelayConfig } from '../src/config.ts';
import { parseCallCatalog } from '../src/catalog.ts';
import { createCallRelay, type CallRelay } from '../src/relay.ts';
import type { RandomSource, TesterCodeRecord } from '../src/ports.ts';
import type { Limits } from '../src/wire.ts';
import {
  APP_IDS,
  ANDROID_ORIGIN,
  CapturingLogger,
  FakeAppCheck,
  FakeClock,
  FakeIdTokens,
  FakePipeline,
  FakeScheduler,
  FakeSocket,
  FakeTesterStore,
  IOS_ORIGIN,
  MarkedRandom,
  MemoryStore,
  SALT,
  WEB_ORIGIN,
  must,
  socketActive,
  waitFor,
} from './fakes-core.ts';

export * from './fakes-core.ts';

export const CATALOG_JSON = {
  calls: [
    {
      language: 'es',
      placeId: 'casa',
      callId: 'casa_main',
      minutes: 5,
      job: 'Ask Danny for help at home',
      opening: 'Hola, soy Danny',
      words: ['Hola', 'casa', 'puerta', 'ventana', 'gracias', 'Está', 'niño'],
    },
    {
      language: 'es',
      placeId: 'casa',
      callId: 'casa_short',
      minutes: 3,
      job: 'Short call',
      opening: 'Hola',
      words: ['uno', 'dos'],
    },
    {
      language: 'es',
      placeId: 'casa',
      callId: 'casa_long',
      minutes: 30,
      job: 'Long call',
      opening: 'Hola',
      words: ['uno', 'dos'],
    },
    {
      language: 'es',
      placeId: 'mercado',
      callId: 'mercado_big',
      minutes: 5,
      job: 'Big list',
      opening: 'Hola',
      words: Array.from({ length: 80 }, (_, i) => `palabra${String(i).padStart(2, '0')}xxxxxxx`),
    },
  ],
};

export interface Rig {
  readonly relay: CallRelay;
  readonly clock: FakeClock;
  readonly scheduler: FakeScheduler;
  readonly store: MemoryStore;
  readonly logger: CapturingLogger;
  readonly pipeline: FakePipeline;
  readonly idTokens: FakeIdTokens;
  readonly appCheck: FakeAppCheck;
  readonly testers: FakeTesterStore;
  readonly config: RelayConfig;
}

export interface RigOptions {
  readonly store?: MemoryStore;
  readonly clock?: FakeClock;
  readonly scheduler?: FakeScheduler;
  readonly idTokens?: FakeIdTokens;
  readonly appCheck?: FakeAppCheck;
  readonly limits?: Limits;
  readonly allowTesterCodes?: boolean;
  readonly random?: RandomSource;
}

export function makeRig(options: RigOptions = {}): Rig {
  const clock = options.clock ?? new FakeClock();
  const scheduler = options.scheduler ?? new FakeScheduler(clock);
  const store = options.store ?? new MemoryStore();
  scheduler.watch(store);
  const logger = new CapturingLogger();
  const pipeline = new FakePipeline();
  const idTokens = options.idTokens ?? new FakeIdTokens();
  const appCheck = options.appCheck ?? new FakeAppCheck();
  const testers = new FakeTesterStore();
  const config = createRelayConfig({
    publicWsBase: 'wss://calls.example.test',
    origins: new Map([
      [WEB_ORIGIN, 'web'],
      [IOS_ORIGIN, 'ios'],
      [ANDROID_ORIGIN, 'android'],
    ]),
    appIds: APP_IDS,
    allowTesterCodes: options.allowTesterCodes ?? true,
    testerCodesSalt: SALT,
    ...(options.limits === undefined ? {} : { limitsForTests: options.limits }),
  });
  const relay = createCallRelay({
    config,
    catalog: parseCallCatalog(CATALOG_JSON),
    deps: {
      clock,
      scheduler,
      random: options.random ?? new MarkedRandom(),
      idTokens,
      appCheck,
      testerCodes: testers,
      store,
      logger,
      pipeline,
    },
  });
  return { relay, clock, scheduler, store, logger, pipeline, idTokens, appCheck, testers, config };
}

export async function addTester(rig: Rig, code: string, record: TesterCodeRecord): Promise<void> {
  rig.testers.records.set(await hashTesterCode(SALT, code), record);
}

export interface TokenCall {
  readonly origin?: string | null;
  readonly bearer?: string | null;
  readonly appCheck?: string | null;
  readonly body?: unknown;
  readonly rawBody?: string;
  readonly method?: string;
}

export const GOOD_BODY = { language: 'es', placeId: 'casa', callId: 'casa_main' };

export function callToken(rig: Rig, call: TokenCall = {}): Promise<Response> {
  const headers = new Headers({ 'Content-Type': 'application/json' });
  const origin = call.origin === undefined ? WEB_ORIGIN : call.origin;
  if (origin !== null) headers.set('Origin', origin);
  const bearer = call.bearer === undefined ? 'idtoken-alice' : call.bearer;
  if (bearer !== null) headers.set('Authorization', `Bearer ${bearer}`);
  const appCheck = call.appCheck === undefined ? rig.appCheck.mint(APP_IDS.web) : call.appCheck;
  if (appCheck !== null) headers.set('X-Firebase-AppCheck', appCheck);
  const method = call.method ?? 'POST';
  const init: RequestInit = { method, headers };
  if (method === 'POST') {
    init.body = call.rawBody ?? JSON.stringify(call.body ?? GOOD_BODY);
  }
  return rig.relay.handleHttp(new Request('https://calls.example.test/v1/call-token', init));
}

export function seedUsers(rig: Rig, ...names: string[]): void {
  for (const name of names) rig.idTokens.tokens.set(`idtoken-${name}`, name);
}

export function ticketOf(body: unknown): string {
  const record = body as { signedUrl: string };
  return must(new URL(record.signedUrl).searchParams.get('ticket'));
}

export async function mintTicketFor(
  rig: Rig,
  name = 'alice',
  body: unknown = GOOD_BODY,
): Promise<string> {
  const response = await callToken(rig, { bearer: `idtoken-${name}`, body });
  if (response.status !== 200) throw new Error(`token request failed with ${String(response.status)}`);
  return ticketOf(await response.json());
}

export function socketUrl(ticket: string): string {
  return `wss://calls.example.test/v1/call/ws?ticket=${ticket}`;
}

export function authMessage(rig: Rig, name = 'alice', appId: string = APP_IDS.web): string {
  return JSON.stringify({
    type: 'auth',
    credential: `idtoken-${name}`,
    appCheck: rig.appCheck.mint(appId),
  });
}

export async function startCall(
  rig: Rig,
  name = 'alice',
  body: unknown = GOOD_BODY,
): Promise<FakeSocket> {
  const ticket = await mintTicketFor(rig, name, body);
  const socket = new FakeSocket(rig.pipeline.events);
  rig.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(authMessage(rig, name));
  await waitFor(() => socketActive(socket), 'call start');
  await waitFor(() => rig.store.core.inFlight === 0, 'store idle');
  return socket;
}
