import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createRelayConfig, relayConfigFromEnv } from '../src/config.ts';
import { DEFAULT_LIMITS } from '../src/wire.ts';

const ENV = {
  CALL_WS_BASE: 'wss://calls.example.test',
  ALLOWED_ORIGINS: 'https://app.example.test=web,capacitor://localhost=ios,https://localhost=android',
  APP_ID_IOS: 'ios-id',
  APP_ID_ANDROID: 'android-id',
  APP_ID_WEB: 'web-id',
  ALLOW_TESTER_CODES: 'true',
  TESTER_CODES_SALT: 'a-salt-of-sixteen-chars',
};

const INPUT = {
  publicWsBase: 'wss://calls.example.test',
  origins: new Map([['https://app.example.test', 'web' as const]]),
  appIds: { ios: 'a', android: 'b', web: 'c' },
  allowTesterCodes: false,
  testerCodesSalt: '',
};

void test('env config parses and ignores every limit-looking variable', () => {
  const config = relayConfigFromEnv({
    ...ENV,
    PER_CALLER_DAILY: '99',
    perCallerDaily: '99',
    LIMITS: '{"perCallerDaily":99}',
    GLOBAL_DAILY: '500',
    MAX_CALL_SECONDS: '9999',
    LIMIT_TOKEN_REQUESTS_DAILY: '1000',
  });
  assert.deepEqual(config.limits, DEFAULT_LIMITS);
  assert.equal(config.limits, DEFAULT_LIMITS);
  assert.equal(config.origins.get('capacitor://localhost'), 'ios');
  assert.equal(config.allowTesterCodes, true);
  assert.ok(Object.isFrozen(config));
});

void test('tester codes are enabled only by exactly "true"', () => {
  for (const value of ['TRUE', '1', 'yes', 'true ', undefined]) {
    assert.equal(relayConfigFromEnv({ ...ENV, ALLOW_TESTER_CODES: value }).allowTesterCodes, false);
  }
});

void test('rejects non-wss, wildcard origins, duplicate app ids and bad bases', () => {
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'ws://calls.example.test' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'https://calls.example.test' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'wss://u:p@calls.example.test' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'wss://calls.example.test/x' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'wss://calls.example.test/?a=1' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, publicWsBase: 'wss://calls.example.test/#f' }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, origins: new Map([['*', 'web' as const]]) }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, origins: new Map([['https://*.example.test', 'web' as const]]) }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, appIds: { ios: 'a', android: 'a', web: 'c' } }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, appIds: { ios: '', android: 'b', web: 'c' } }), TypeError);
  assert.throws(() => createRelayConfig({ ...INPUT, allowTesterCodes: true, testerCodesSalt: 'short' }), TypeError);
  assert.throws(() => relayConfigFromEnv({ ...ENV, ALLOWED_ORIGINS: 'https://app.example.test=desktop' }), TypeError);
  assert.throws(() => relayConfigFromEnv({ ...ENV, ALLOWED_ORIGINS: '*=web' }), TypeError);
  assert.doesNotThrow(() => createRelayConfig(INPUT));
});

void test('limits can only be overridden through limitsForTests', () => {
  const limits = { ...DEFAULT_LIMITS, perCallerDaily: 7 };
  assert.equal(createRelayConfig({ ...INPUT, limitsForTests: limits }).limits.perCallerDaily, 7);
  assert.equal(createRelayConfig(INPUT).limits.perCallerDaily, 3);
});
