import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pickTrack } from '../src/worker/tracks.ts';

const t = (languageCode: string, kind?: string, id = languageCode) => ({
  languageCode,
  baseUrl: id,
  ...(kind ? { kind } : {}),
});

test('exact manual beats everything', () => {
  const tracks = [t('es', 'asr', 'a'), t('es-MX', undefined, 'b'), t('es', undefined, 'c')];
  assert.equal(pickTrack(tracks, 'es')?.baseUrl, 'c');
});

test('es-MX request matches base es manual', () => {
  const tracks = [t('en'), t('es', undefined, 'es-manual')];
  assert.equal(pickTrack(tracks, 'es-MX')?.baseUrl, 'es-manual');
});

test('base-language manual beats exact asr', () => {
  const tracks = [t('es-MX', 'asr', 'asr'), t('es-ES', undefined, 'manual')];
  assert.equal(pickTrack(tracks, 'es-MX')?.baseUrl, 'manual');
});

test('asr fallback when only asr matches', () => {
  const tracks = [t('en', undefined, 'en'), t('es', 'asr', 'asr')];
  assert.equal(pickTrack(tracks, 'es')?.baseUrl, 'asr');
});

test('first non-asr then first track fallbacks', () => {
  assert.equal(pickTrack([t('fr', 'asr', 'x'), t('en', undefined, 'y')], 'es')?.baseUrl, 'y');
  assert.equal(pickTrack([t('fr', 'asr', 'x'), t('de', 'asr', 'z')], 'es')?.baseUrl, 'x');
});

test('empty or missing yields null', () => {
  assert.equal(pickTrack([], 'es'), null);
  assert.equal(pickTrack(null, 'es'), null);
  assert.equal(pickTrack(undefined, 'es'), null);
});
