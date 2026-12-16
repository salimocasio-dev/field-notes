import { existsSync, mkdirSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { buildPlan, pathIsSafe } from '../src/audio/plan.ts';
import { describePlan } from '../src/audio/report.ts';
import { cli, digest, tempDir } from './helpers.ts';

function put(root: string, file: string, data: unknown): void {
  const path = join(root, file);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, JSON.stringify(data));
}

function fixture() {
  const root = tempDir();
  const clip = (speakerId: string, wave = 1, path = 'audio/es-PR/a.mp3') => ({
    speakerId, voiceId: `${speakerId}__es-PR`, text: 'Hola', path, style: 'Slow.',
    metadata: { wave, dur: 1.25, tok: 12.75 },
  });
  const manifest = {
    model: 'gemini-3.8-flash-tts', dialect: 'es-PR',
    costEstimate: {
      retakeBufferMultiplier: 1,
      waves: { wave1_a1: { pacingStandard: 'Slow', pacingBaselineStyle: 'Patient and clear.' } },
    },
    clips: { tap: clip('clerk'), line: clip('mama'), future: clip('mama', 2) },
  };
  const items = { items: [
    { id: 'a', forms: { clipId: 'tap' } }, { id: 'b', forms: { clipId: 'future' } },
  ] };
  const criteria = { speaker: 'mama', level: 'a1', event: 'greet' };
  put(root, 'audio_manifest.json', manifest);
  put(root, 'items.json', items);
  put(root, 'rooms/family_house_front.json', { touchAreas: [{ itemId: 'a' }, { itemId: 'a' }, { itemId: 'b' }] });
  put(root, 'rooms/family_house_living.json', { touchAreas: [{ itemId: 'a' }] });
  put(root, 'npcs.json', { npcs: [{ id: 'mama', name: 'Mami' }] });
  put(root, 'dialogue_rules.json', { rules: [
    { id: 'one', criteria, clipId: 'tap' },
    { id: 'two', criteria, clipId: 'line' },
    { id: 'three', criteria },
    { id: 'four', criteria: { ...criteria, timeBlock: 'night' }, clipId: 'never' },
    { id: 'five', criteria: { ...criteria, room: null }, clipId: 'never' },
    { id: 'six', criteria: { ...criteria, event: 'need_cue' }, clipId: 'never' },
  ] });
  const registry = {
    schemaVersion: 1, packCode: 'es', model: manifest.model, provider: 'google_gemini_tts',
    speedPresets: { beginner: { multiplier: 1.15, styleGuidance: 'Warm and clear.' } },
    voices: ['mama', 'clerk'].map((speaker) => ({
      characterId: speaker, slotId: `${speaker}__es-PR`, dialect: 'es-PR', speed: 'beginner',
      speedMultiplier: 1.15, status: 'active', voiceKind: 'prebuilt', voiceId: speaker === 'mama' ? 'Leda' : 'Aoede',
    })),
  };
  return { root, manifest, items, registry };
}

describe('Town audio dry-run', () => {
  it('matches every line of the canonical Dart day1 plan', () => {
    const run = cli('audio-plan', '--slice', 'day1', '--dry-run', '--pack', 'content/town/es');
    expect(run.status).toBe(0);
    expect(run.stderr).toBe('');
    expect(run.stdout).toContain('clips: 552 (22 word taps, 530 lines from Mami (Elena))\nseconds: 1666.63');
    expect(run.stdout).toContain('6 of Mami (Elena)\'s matching lines have no clip yet');
    expect(run.stdout).toContain('2026: $0.3832  with retake buffer $0.4790');
    expect(run.stdout).toContain('2027: $0.7663  with retake buffer $0.9579');
    expect(digest(run.stdout)).toBe('642e0931ece3a57f68b339ab0b5677215ed138a86a850b8f3500d818a524c5e4');
  });

  it.each([
    ['--record'], ['--help', '--record'], ['--slice', 'day1', '--dry-run', '--record'],
    ['--slice', 'day1', '--voices', '--record'], ['--pack', '--record'], ['--record=true'],
    ['--help', '--cap'], ['--slice', 'day1', '--pack'], ['--slice', 'day2'],
  ])('refuses unsafe or invalid arguments (%j)', (...args) => {
    const run = cli('audio-plan', ...args);
    expect(run.status).toBe(2);
    expect(run.stdout).toBe('');
  });

  it('orders touches before rules, deduplicates, skips other waves and reports silent rules', () => {
    const { root } = fixture();
    const plan = buildPlan(root);
    expect(plan.clips.map((clip) => [clip.id, clip.source, clip.inputTokens, clip.style])).toEqual([
      ['tap', 'wordTap', 12, 'Patient and clear.'],
      ['line', 'line', 12, 'Patient and clear.'],
    ]);
    expect(plan.silentRuleIds).toEqual(['three']);
    expect(describePlan(plan, root)).toContain('voices:\n  clerk__es-PR: 1\n  mama__es-PR: 1');
    const run = cli('audio-plan', '--slice', 'day1', '--pack', root);
    expect(run.status).toBe(0);
    expect(run.stdout).toContain('Dry run: nothing was recorded and no call was made.');
    expect(existsSync(join(root, 'audio'))).toBe(false);
  });

  it('applies registered per-slot overrides and omits pending voices from the cost bound', () => {
    const { root, registry } = fixture();
    const voices = join(root, 'voices.json');
    put(root, 'cast_voices.json', registry);
    put(root, 'voices.json', { 'mama__es-PR': 'voice_demo01' });
    const plan = buildPlan(root, voices);
    expect(plan.clips.map(({ style, voice }) => ({ style, voice }))).toEqual([
      { style: 'Warm and clear.', voice: 'Aoede' }, { style: 'Warm and clear.', voice: 'voice_demo01' },
    ]);
    put(root, 'cast_voices.json', {
      ...registry, voices: registry.voices.map((entry) => ({ ...entry, status: 'pending', voiceKind: 'unassigned', voiceId: null })),
    });
    expect(describePlan(buildPlan(root), root)).not.toContain('largest request');
    expect(describePlan(buildPlan(root, voices), root)).toContain('largest request');
  });

  it('rejects duplicate voices across characters in registered and legacy mode', () => {
    const { root, registry } = fixture();
    const voices = join(root, 'voices.json');
    put(root, 'voices.json', { 'mama__es-PR': 'voice_demo01', 'clerk__es-PR': 'voice_demo01' });
    expect(() => buildPlan(root, voices)).toThrow('duplicate Gemini voice');
    put(root, 'cast_voices.json', registry);
    put(root, 'voices.json', { 'mama__es-PR': 'aoede' });
    expect(() => buildPlan(root, voices)).toThrow('duplicate Gemini voice');
    put(root, 'voices.json', { 'unknown__es-PR': 'voice_demo01' });
    expect(() => buildPlan(root, voices)).toThrow('unknown voice slot override');
  });

  it('validates all registry clip links, including unselected waves', () => {
    const { root, registry, manifest } = fixture();
    put(root, 'cast_voices.json', registry);
    manifest.clips.future.voiceId = 'unknown__es-PR';
    put(root, 'audio_manifest.json', manifest);
    expect(() => buildPlan(root)).toThrow('clip future has no matching cast slot');
  });

  it('rejects links as cast registries', () => {
    const { root, registry } = fixture();
    put(root, 'other.json', registry);
    symlinkSync(join(root, 'other.json'), join(root, 'cast_voices.json'));
    expect(() => buildPlan(root)).toThrow('expected a regular cast_voices.json file');
  });

  it('fails on missing selected clips and unsafe paths', () => {
    const { root, manifest, items } = fixture();
    manifest.clips.tap.path = 'audio/../escape.mp3';
    put(root, 'audio_manifest.json', manifest);
    const run = cli('audio-plan', '--slice', 'day1', '--pack', root);
    expect(run.status).toBe(1);
    expect(run.stderr).toContain('unsafe path');
    expect(run.stdout).toBe('');
    const item = items.items[0];
    if (item === undefined) throw new Error('Missing fixture item');
    item.forms.clipId = 'missing';
    put(root, 'items.json', items);
    expect(() => buildPlan(root)).toThrow('selected but missing from audio_manifest.json');
  });

  it.each(['', '/tmp/a.mp3', '\\tmp\\a.mp3', 'C:track.mp3', 'audio/../track.mp3', 'audio\\..\\track.mp3'])(
    'rejects path %j', (path) => { expect(pathIsSafe(path)).toBe(false); },
  );
});
