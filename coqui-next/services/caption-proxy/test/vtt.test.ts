import assert from 'node:assert/strict';
import { test } from 'node:test';
import { cleanCueText, formatTs, json3ToWebVtt } from '../src/worker/vtt.ts';
import { expectedVtt, json3Fixture, stageOnlyJson3 } from './fixtures/fixtures.ts';

void test('fixture converts to the exact expected VTT', () => {
  assert.equal(json3ToWebVtt(json3Fixture), expectedVtt);
});

void test('empty and invalid input yields an empty string', () => {
  for (const input of [null, undefined, 5, 'x', {}, { events: 'no' }, { events: [] }, stageOnlyJson3]) {
    assert.equal(json3ToWebVtt(input), '');
  }
});

void test('formatTs edge cases', () => {
  assert.equal(formatTs(0), '00:00:00.000');
  assert.equal(formatTs(-5), '00:00:00.000');
  assert.equal(formatTs(3_723_456), '01:02:03.456');
  assert.equal(formatTs(36_000_000), '10:00:00.000');
  assert.equal(formatTs(1.6), '00:00:00.002');
});

void test('cleanCueText collapses whitespace and neutralises arrows', () => {
  assert.equal(cleanCueText('  a\r\nb\t\tc --> d &nbsp;e '), 'a b c -> d e');
});

void test('min cue length applies when end is not after start', () => {
  const out = json3ToWebVtt({
    events: [{ tStartMs: 1000, dDurationMs: 0.4, segs: [{ utf8: 'x' }] }],
  });
  assert.match(out, /00:00:01\.000 --> 00:00:01\.250\n/);
});
