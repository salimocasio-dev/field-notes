import { existsSync, mkdirSync, readFileSync, symlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { parseSessions, parseSuite } from '../src/speech/models.ts';
import { score } from '../src/speech/scorer.ts';
import type { Thresholds } from '../src/speech/models.ts';
import { cli, digest, tempDir } from './helpers.ts';

const fixtures = 'coqui/tool/test/fixtures/speech_eval';
const goldens = [
  {
    file: 'pass_android_ios.json', status: 0, verdict: 'go_platform_speech',
    json: 'aede84ed8faaa2b331eec814580bb735de801d8e4212f209bb522b33565183f4',
    markdown: '60b63752428d104ceb2002f2b363b63b33c7f018216f991ff399127845837d89',
  },
  {
    file: 'fail_high_false_accept.json', status: 1, verdict: 'no_go_switch_to_on_device',
    json: 'd2fc1b44a2bbb7f4520c6c75f0a0ed7fb50fb39e323a20e49e002fccefd1c91a',
    markdown: 'ce00a627d56eb6351720db8a67c86c43fc6c3fadaa905bb9cea0664b3def75bb',
  },
];

describe('speech CLI parity with the Dart offline scorer', () => {
  it.each(goldens)('matches the complete scorecard for $file', (fixture) => {
    const path = `${fixtures}/${fixture.file}`;
    const json = cli('score', '--format', 'json', '--exit-on-fail', path);
    expect(json.status).toBe(fixture.status);
    expect(json.stderr).toBe('');
    const parsed: unknown = JSON.parse(json.stdout);
    expect(parsed).toMatchObject({ recommendation: fixture.verdict });
    // Dart prints integral doubles with .0. Compare the complete JSON data.
    expect(digest(JSON.stringify(parsed))).toBe(fixture.json);
    const markdown = cli('score', path);
    expect(markdown.status).toBe(0);
    expect(digest(markdown.stdout)).toBe(fixture.markdown);
  });

  it('matches the Dart checklist with the migrated scoring command', () => {
    const run = cli('score', '--print-checklist');
    expect(run.status).toBe(0);
    expect(run.stdout.match(/^- \[ \]/gm)).toHaveLength(32);
    expect(run.stdout).toContain('pnpm --dir coqui-next --filter @coqui/content-verification score');
    const referenceCommand = run.stdout.replace(
      'pnpm --dir coqui-next --filter @coqui/content-verification score',
      'dart run tool/speech_eval/score.dart',
    );
    expect(digest(referenceCommand)).toBe('9b63e18f2b2312785896a8ec5b95ccf6f35fc83c4e69e3b17f27a268d926eb68');
  });

  it('writes both reports and preserves their stdout ordering', () => {
    const dir = tempDir();
    const md = join(dir, 'nested', 'score.md');
    const json = join(dir, 'nested', 'score.json');
    const run = cli('score', '--format', 'both', '--out-md', md, '--out-json', json, `${fixtures}/pass_android_ios.json`);
    expect(run.status).toBe(0);
    expect(run.stdout).toBe(`${readFileSync(md, 'utf8')}\n${readFileSync(json, 'utf8')}`);
  });

  it('loads a custom suite and rejects a decimal schema version', () => {
    const path = join(tempDir(), 'suite.json');
    const suite = readFileSync(new URL('../suites/es_pr_gate3.json', import.meta.url), 'utf8');
    writeFileSync(path, suite.replace('"es_pr_gate3_v1"', '"custom_suite"'));
    const custom = cli('score', '--suite', path, '--print-checklist');
    expect(custom.status).toBe(0);
    expect(custom.stdout).toContain('custom_suite');

    writeFileSync(path, suite.replace('"schemaVersion": 1', '"schemaVersion": 1.0'));
    const invalid = cli('score', '--suite', path, '--print-checklist');
    expect(invalid.status).toBe(2);
    expect(invalid.stderr).toContain('schemaVersion must be an integer');
  });

  it('refuses report output through a symlink to historia/cuentos before writing either report', () => {
    const dir = tempDir();
    const protectedDir = join(dir, 'historia', 'cuentos');
    mkdirSync(protectedDir, { recursive: true });
    const symlink = join(dir, 'alias');
    symlinkSync(protectedDir, symlink, 'dir');
    const safe = join(dir, 'would-be-safe.md');
    const run = cli('score', '--out-md', safe, '--out-json', join(symlink, 'nested', 'score.json'), `${fixtures}/pass_android_ios.json`);
    expect(run.status).toBe(2);
    expect(run.stderr).toContain('cannot be written under historia/cuentos');
    expect(existsSync(safe)).toBe(false);
    expect(existsSync(join(protectedDir, 'nested'))).toBe(false);
  });

  it.each([
    [[], 'At least one'],
    [['--format', 'txt'], '--format must be one of'],
    [['--required-platforms'], 'Missing value'],
    [['--max-false-accept', '0x1'], 'finite number'],
    [['--min-confidence', 'NaN'], 'finite number'],
    [['--bogus'], 'Unknown flag'],
  ] as const)('rejects invalid arguments %j', (args, message) => {
    const run = cli('score', ...args);
    expect(run.status).toBe(2);
    expect(run.stderr).toContain(message);
  });
});

const prompt = {
  id: 'target', category: 'spoken_number', intent: 'target', targetId: 'apple',
  promptDisplay: 'Say the number', acceptedForms: ['dos plátanos'],
  distractors: { short: ['pan'], long: ['pan con leche'], a_tied: ['pan con leche'], duplicate: ['dos platanos'] },
};
const suite = parseSuite({
  schemaVersion: 1, id: 'test', languageCode: 'es', locale: 'es-PR', digitWords: { 2: 'dos' },
  prompts: [prompt, { ...prompt, id: 'wrong', intent: 'wrong_item' }, {
    ...prompt, id: 'noise', intent: 'unintelligible', category: 'unintelligible',
  }],
});
const thresholds: Thresholds = {
  maxFalseAcceptRate: 0.05, minTrueAcceptRate: 0.85, minConfidence: 0.35,
  requiredPlatforms: ['android', 'ios'], requireFullSuiteCoverage: true,
};

describe('speech scoring edge cases', () => {
  it('grades top one, expands whole digit tokens and resolves ambiguous or tied terms', () => {
    const sessions = parseSessions({ schemaVersion: 1, sessionId: 's1', platform: ' ANDROID ', trials: [
      { promptId: 'target', alternatives: ['pan con leche', 'dos plátanos'], confidence: 0.9 },
      { promptId: 'target', topGuess: '¡2 PLÁTANOS!', rawConfidence: 3 },
      { promptId: 'target', topGuess: '12 plátanos' },
      { promptId: 'target', topGuess: 'dos plátanos y pan', hasConfidenceRating: false, confidence: 0.1 },
      { promptId: 'target', topGuess: 'dos plátanos', confidence: 0.2 },
    ] });
    const card = score(suite, sessions, thresholds);
    expect(card.evaluations.map(({ outcome, matchedItemId, unrecognizedReason, confidence }) =>
      [outcome, matchedItemId, unrecognizedReason, confidence])).toEqual([
      ['wrong_valid_item', 'a_tied', null, 0.9],
      ['accepted', 'apple', null, 1],
      ['unrecognized', null, 'no_match', null],
      ['unrecognized', null, 'ambiguous_match', null],
      ['unrecognized', null, 'low_confidence', 0.2],
    ]);
  });

  it('excludes infrastructure errors and keeps missing coverage distinct from failure', () => {
    const sessions = parseSessions([{ schemaVersion: 1, sessionId: 's1', platform: 'android', trials: [
      { promptId: 'target', topGuess: 'dos plátanos', confidence: -1 },
      { promptId: 'wrong', topGuess: 'pan' },
      { promptId: 'noise', error: ' Network ' },
    ] }, { schemaVersion: 1, sessionId: 'browser', platform: 'safari', captureMode: 'Web | demo', trials: [
      { promptId: 'target', error: 'no-speech' },
    ] }]);
    const card = score(suite, sessions, thresholds);
    expect(card.recommendation).toBe('incomplete');
    expect(card.byPlatform[0]).toMatchObject({ missingPromptIds: ['noise'], verdict: 'incomplete' });
    expect(card.overall).toMatchObject({ totalTrials: 3, infrastructureErrorTrials: 1, falseRejects: 1 });
    expect(card.advisoryWarnings).toEqual([
      'Excluded 1 infrastructure-error trial from scoring on android.',
      expect.stringContaining('Advisory (safari): failed thresholds'),
    ]);
    expect(score(suite, sessions, { ...thresholds, requiredPlatforms: ['android'], requireFullSuiteCoverage: false }).recommendation)
      .toBe('go_platform_speech');
    expect(score(suite, sessions, { ...thresholds, requiredPlatforms: [] }).recommendation).toBe('no_go_switch_to_on_device');
  });

  it('scores a distractor in noise as a false miss and rejects unknown prompt IDs', () => {
    const [session] = parseSessions({ schemaVersion: 1, sessionId: 's', platform: 'ios', trials: [
      { promptId: 'noise', topGuess: 'pan' },
    ] });
    expect(session).toBeDefined();
    if (session === undefined) throw new Error('missing parsed session');
    expect(score(suite, [session], thresholds).overall).toMatchObject({ unintelligibleFalseMissCount: 1, falseAccepts: 0 });
    const bad = parseSessions({ ...session, trials: [{ promptId: 'missing' }] });
    expect(() => score(suite, bad, thresholds)).toThrow('Unknown promptId "missing"');
  });

  it('rejects duplicate prompt IDs and malformed trial metadata', () => {
    expect(() => parseSuite({
      schemaVersion: 1, id: 's', languageCode: 'es', locale: 'es-PR', prompts: [prompt, prompt],
    })).toThrow('Duplicate EvalPrompt');
    expect(() => parseSessions({ schemaVersion: 1, sessionId: 's', platform: 'ios', trials: [
      { promptId: 'target', msToSound: 10.5 },
    ] })).toThrow('msToSound must be an integer');
  });
});
