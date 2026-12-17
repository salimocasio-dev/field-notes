import assert from 'node:assert/strict';
import { test } from 'node:test';
import { parseCallCatalog } from '../src/catalog.ts';
import { parseCallTokenBody } from '../src/request-body.ts';
import { DEFAULT_LIMITS } from '../src/wire.ts';
import { CATALOG_JSON } from './fakes.ts';

const catalog = parseCallCatalog(CATALOG_JSON);
const base = { language: 'es', placeId: 'casa', callId: 'casa_main' };
const ALL = ['Hola', 'casa', 'puerta', 'ventana', 'gracias', 'Está', 'niño'];

function parse(extra: Record<string, unknown>, limits = DEFAULT_LIMITS) {
  const result = parseCallTokenBody(JSON.stringify({ ...base, ...extra }), catalog, limits);
  if (result.kind !== 'ok') throw new Error('expected ok');
  return result;
}

void test('words use the server spelling, drop unknowns and dedupe in input order', () => {
  const result = parse({ wordsOpen: ['  HOLA ', 'puerta', 'hola', 'está', 'NIÑO', 'bogus', 7, 'casa!'] });
  assert.deepEqual(result.wordsOpen, ['Hola', 'puerta', 'Está', 'niño']);
});

void test('composed and decomposed forms both match', () => {
  assert.deepEqual(parse({ wordsHeard: ['niño', 'Está'] }).wordsHeard, ['niño', 'Está']);
});

void test('empty wordsOpen falls back to the full list; empty wordsHeard stays empty', () => {
  const result = parse({ wordsOpen: ['nope'], wordsHeard: ['nope'] });
  assert.deepEqual(result.wordsOpen, ALL);
  assert.deepEqual(result.wordsHeard, []);
  assert.deepEqual(parse({}).wordsOpen, ALL);
});

void test('overlong entries are dropped before matching', () => {
  const result = parse({ wordsOpen: ['hola'.padEnd(65, ' '), 'casa'] });
  assert.deepEqual(result.wordsOpen, ['casa']);
});

void test('word count cap', () => {
  const limits = { ...DEFAULT_LIMITS, maxWordsPerList: 3 };
  assert.deepEqual(parse({ wordsOpen: ['hola', 'casa', 'puerta', 'ventana'] }, limits).wordsOpen, [
    'Hola',
    'casa',
    'puerta',
  ]);
});

void test('byte cap of 1,200 per list (80 words of 16 bytes keeps 75)', () => {
  const big = { language: 'es', placeId: 'mercado', callId: 'mercado_big' };
  const words = Array.from({ length: 80 }, (_, i) => `palabra${String(i).padStart(2, '0')}xxxxxxx`);
  const result = parseCallTokenBody(JSON.stringify({ ...big, wordsOpen: words }), catalog, DEFAULT_LIMITS);
  if (result.kind !== 'ok') throw new Error('expected ok');
  assert.equal(result.wordsOpen.length, 75);
  const bytes = result.wordsOpen.reduce((sum, w) => sum + new TextEncoder().encode(w).length, 0);
  assert.ok(bytes <= 1200);
  const full = parseCallTokenBody(JSON.stringify(big), catalog, DEFAULT_LIMITS);
  if (full.kind !== 'ok') throw new Error('expected ok');
  assert.equal(full.wordsOpen.length, 75);
});

void test('invalid messages never echo the input', () => {
  const result = parseCallTokenBody('{"language":"SECRETMARK"}', catalog, DEFAULT_LIMITS);
  assert.equal(result.kind, 'invalid');
  assert.ok(!JSON.stringify(result).includes('SECRETMARK'));
});

void test('catalog validation', () => {
  const call = CATALOG_JSON.calls[0];
  assert.throws(() => parseCallCatalog({ calls: [call, call] }), TypeError);
  assert.throws(() => parseCallCatalog({ calls: [{ ...call, minutes: 0 }] }), TypeError);
  assert.throws(() => parseCallCatalog({ calls: [{ ...call, minutes: 31 }] }), TypeError);
  assert.throws(() => parseCallCatalog({ calls: [{ ...call, words: [] }] }), TypeError);
  assert.throws(() => parseCallCatalog({ calls: [{ ...call, words: [''] }] }), TypeError);
  assert.throws(() => parseCallCatalog({ calls: [{ ...call, job: '' }] }), TypeError);
  assert.throws(() => parseCallCatalog({}), TypeError);
  assert.equal(catalog.find('es', 'casa', 'Casa_main'), null);
});
