import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  APP_IDS,
  FakeSocket,
  MarkedRandom,
  WEB_ORIGIN,
  addTester,
  callToken,
  makeRig,
  seedUsers,
  socketActive,
  waitFor,
  socketUrl,
  START_MS,
} from './fakes.ts';

const TESTER = `coqui_t_ABCDEFGH_MARKERTESTERCODE${'x'.repeat(8)}`;
const MARKERS = ['MARKERTICKET', 'MARKERTESTERCODE', 'MARKERAPPCHECK', 'MARKERIDTOKEN', 'ticket=', '?'];

void test('markers never reach logs, error bodies or close reasons', async () => {
  assert.equal(TESTER.length, 'coqui_t_ABCDEFGH_'.length + 24);
  const rig = makeRig({ random: new MarkedRandom('MARKERTICKET') });
  seedUsers(rig, 'alice');
  rig.idTokens.tokens.set('MARKERIDTOKEN', 'zed');
  rig.appCheck.tokens.set('MARKERAPPCHECK', APP_IDS.web);
  for (const token of ['MARKERAPPCHECK2', 'MARKERAPPCHECK3', 'MARKERAPPCHECK4']) {
    rig.appCheck.tokens.set(token, APP_IDS.web);
  }
  await addTester(rig, TESTER, { id: 'ABCDEFGH', active: true, expiresAtMs: START_MS + 1_000_000 });
  const seen: string[] = [];
  const watch = async (response: Response): Promise<Response> => {
    if (response.status !== 200) seen.push(await response.clone().text());
    return response;
  };
  const watchSocket = (socket: FakeSocket): void => {
    seen.push(JSON.stringify(socket.closeInfo), ...socket.sent);
  };

  const ok = await watch(await callToken(rig, { bearer: 'MARKERIDTOKEN', appCheck: 'MARKERAPPCHECK' }));
  assert.equal(ok.status, 200);
  const ticket = new URL(((await ok.clone().json()) as { signedUrl: string }).signedUrl).searchParams.get('ticket') ?? '';
  assert.ok(ticket.startsWith('MARKERTICKET'));
  await watch(await callToken(rig, { bearer: TESTER, appCheck: 'MARKERAPPCHECK' }));
  await watch(await callToken(rig, { bearer: 'MARKERIDTOKEN', appCheck: 'MARKERAPPCHECK' }));
  await watch(await callToken(rig, { bearer: 'MARKERIDTOKEN', origin: 'https://evil.example.test/?MARKERTICKET' }));
  rig.idTokens.throwing = true;
  await watch(await callToken(rig, { bearer: 'MARKERIDTOKEN' }));
  rig.idTokens.throwing = false;

  const marked = (credential: string, appCheck: string): string =>
    JSON.stringify({ type: 'auth', credential, appCheck });
  const open = async (url: string, message: string | null): Promise<FakeSocket> => {
    const socket = new FakeSocket();
    rig.relay.openCallSocket(url, socket);
    if (message !== null) socket.deliver(message);
    await waitFor(() => socketActive(socket), 'socket outcome');
    await waitFor(() => rig.store.core.inFlight === 0, 'store idle');
    watchSocket(socket);
    return socket;
  };
  await open('wss://calls.example.test/v1/call/ws?ticket=MARKERTICKETshort', null);
  const unknown = await open(socketUrl(`MARKERTICKET${'u'.repeat(31)}`), marked('MARKERIDTOKEN', 'MARKERAPPCHECK3'));
  assert.equal(unknown.closeInfo?.code, 4403);
  const good = await open(socketUrl(ticket), marked('MARKERIDTOKEN', 'MARKERAPPCHECK2'));
  await waitFor(() => good.sent.some((m) => m.includes('"type":"ready"')), 'ready');
  good.clientClose();
  await waitFor(() => rig.logger.lines.some((l) => l.includes('call_ended')), 'call ended');
  const replayed = await open(socketUrl(ticket), marked('MARKERIDTOKEN', 'MARKERAPPCHECK4'));
  assert.equal(replayed.closeInfo?.code, 4403);
  const timeout = new FakeSocket();
  rig.relay.openCallSocket(socketUrl(ticket), timeout);
  await rig.scheduler.advance(5_000);
  watchSocket(timeout);
  const upgrade = await watch(
    await rig.relay.handleHttp(
      new Request(`https://calls.example.test/v1/call/ws?ticket=${ticket}`, { headers: { Origin: WEB_ORIGIN } }),
    ),
  );
  assert.equal(upgrade.status, 426);

  seen.push(...rig.logger.lines);
  assert.ok(rig.logger.lines.length > 5);
  assert.ok(rig.logger.lines.some((l) => l.includes('call_started')));
  assert.ok(rig.logger.lines.some((l) => l.includes('call_ended')));
  for (const text of seen) {
    for (const marker of MARKERS) assert.ok(!text.includes(marker), `${marker} leaked in ${text}`);
    assert.ok(!text.includes(ticket));
  }
  assert.ok(rig.logger.lines.some((l) => l.includes('/v1/call/ws')));
});

void test('expired tickets and failed upgrades leave no marker in logs', async () => {
  const rig = makeRig({ random: new MarkedRandom('MARKERTICKET') });
  seedUsers(rig, 'alice');
  const response = await callToken(rig);
  const ticket = new URL(((await response.json()) as { signedUrl: string }).signedUrl).searchParams.get('ticket') ?? '';
  await rig.scheduler.advance(61_000);
  const socket = new FakeSocket();
  rig.relay.openCallSocket(socketUrl(ticket), socket);
  socket.deliver(JSON.stringify({ type: 'auth', credential: 'idtoken-alice', appCheck: rig.appCheck.mint(APP_IDS.web) }));
  await waitFor(() => socket.closeInfo !== null, 'ticket refused');
  assert.equal(socket.closeInfo === null ? 0 : socket.closeInfo.code, 4403);
  for (const line of rig.logger.lines) {
    assert.ok(!line.includes('MARKERTICKET'));
    assert.ok(!line.includes(ticket));
  }
});
