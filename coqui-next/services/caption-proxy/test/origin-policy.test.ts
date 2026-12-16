import assert from 'node:assert/strict';
import { test } from 'node:test';
import { corsHeaders, decideOrigin, parseAllowedOrigins } from '../src/worker/origin-policy.ts';

void test('parse drops unsafe and malformed entries', () => {
  const raw = [
    'http://localhost:8080',
    'http://127.0.0.1:5173',
    'https://localhost',
    'https://foo.localhost',
    'https://[::1]',
    'https://127.0.0.2',
    'https://0.0.0.0',
    'capacitor://localhost',
    'ionic://localhost',
    'http://example.com',
    'https://user:pw@example.com',
    'https://example.com/path',
    'https://example.com/?q=1',
    'https://example.com/#h',
    'https://localhost.',
    'https://foo.localhost.',
    'https://[::ffff:127.0.0.1]',
    'https://[::ffff:7f00:1]',
    'https://[::]',
    'https://2130706433',
    'garbage',
    '',
  ].join(',');
  assert.equal(parseAllowedOrigins(raw).size, 0);
});

void test('parse keeps https origins, normalised', () => {
  const set = parseAllowedOrigins(' https://app.example.com , https://example.com/ ');
  assert.deepEqual([...set].sort(), ['https://app.example.com', 'https://example.com']);
  assert.equal(parseAllowedOrigins(undefined).size, 0);
});

void test('decideOrigin', () => {
  const allowed = parseAllowedOrigins('https://example.com');
  assert.deepEqual(decideOrigin(null, allowed), { kind: 'native' });
  assert.deepEqual(decideOrigin('https://example.com', allowed), {
    kind: 'allowed',
    origin: 'https://example.com',
  });
  assert.deepEqual(decideOrigin('https://other.com', allowed), { kind: 'blocked' });
  assert.deepEqual(decideOrigin('null', allowed), { kind: 'blocked' });
  assert.deepEqual(decideOrigin('https://example.com', new Set()), { kind: 'blocked' });
  assert.deepEqual(decideOrigin(null, new Set()), { kind: 'native' });
});

void test('corsHeaders', () => {
  const native = corsHeaders({ kind: 'native' });
  assert.deepEqual(native, { Vary: 'Origin' });
  const allowed = corsHeaders({ kind: 'allowed', origin: 'https://example.com' });
  assert.equal(allowed['Access-Control-Allow-Origin'], 'https://example.com');
  assert.notEqual(allowed['Access-Control-Allow-Origin'], '*');
  assert.equal(allowed['Access-Control-Allow-Methods'], 'GET, OPTIONS');
  assert.equal(allowed['Access-Control-Allow-Headers'], 'Content-Type');
  assert.equal(allowed['Vary'], 'Origin');
});
