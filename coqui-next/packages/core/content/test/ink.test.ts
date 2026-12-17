import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, test, vi } from 'vitest';
import {
  compileAndCheckInk, createInkStory, generateInkWorldExternals, type InkCheckInput, type InkWorldHost,
} from '../src/index';

const manifest = {
  rooms: ['mercado'],
  npcs: ['ana'],
  props: ['key', 'a_b', 'a-b'],
  doors: ['front-door'],
  audioClips: ['greeting'],
  vocab: ['llave', '🐸', 'café', 'cafe\u0301'],
};

function fixture(filename: string): string {
  const directory = fileURLToPath(new URL('./fixtures/ink/', import.meta.url));
  return readFileSync(join(directory, filename), 'utf8');
}

const market = fixture('market.ink');
const check = (source: string, input: Partial<Omit<InkCheckInput, 'source'>> = {}) => (
  compileAndCheckInk({ source, manifest, filename: 'market.ink', ...input })
);

async function rejected(source: string, input?: Partial<Omit<InkCheckInput, 'source'>>) {
  const result = await check(source, input);
  if (result.ok) throw new Error('Expected the gate to reject the story.');
  return result;
}

async function compiled(source = market) {
  const result = await check(source);
  if (!result.ok) throw new Error(JSON.stringify(result.diagnostics, null, 2));
  return result;
}

function host(): InkWorldHost {
  return {
    holdingProp: vi.fn(() => false),
    doorUnlocked: vi.fn(() => false),
    giveProp: vi.fn(),
    takeProp: vi.fn(),
    unlockDoor: vi.fn(),
    lockDoor: vi.fn(),
    teachVocab: vi.fn(),
  };
}

describe('Ink world header', () => {
  test('matches the golden bytes, including astral and non-normalized ID spellings', () => {
    expect(generateInkWorldExternals(manifest)).toBe(fixture('_world_externals.ink'));
    expect(generateInkWorldExternals({
      ...manifest, props: [...manifest.props].reverse(), vocab: [...manifest.vocab].reverse(),
    })).toBe(fixture('_world_externals.ink'));
  });

  test('omits empty lists but preserves fixed external signatures', () => {
    const header = generateInkWorldExternals({ ...manifest, props: [] });
    expect(header).not.toContain('LIST world_props');
    expect(header).toContain('EXTERNAL giveProp(prop)\n');
  });
});

describe('Ink compiler and gate', () => {
  test('visits later choice siblings, later turns and query-dependent knots deterministically', async () => {
    const result = await compiled();
    expect(result.coverage).toEqual({
      dialogueLines: 13,
      statesExplored: 16,
      endings: 8,
      visitedKnots: ['market', 'box', 'hall', 'keyHall', 'noKeyHall'],
      unvisitedKnots: [],
      truncated: false,
    });
    expect(await compiled()).toEqual(result);
  });

  test('rejects bad speaker and audio IDs in an untaken branch at their authored lines', async () => {
    const filename = 'dialogue/mercado.ink';
    const result = await rejected(fixture('bad-tag.ink'), { filename });
    expect(result.diagnostics).toEqual([
      { file: filename, line: 5, code: 'ink-tag', symbol: 'tag.speaker', message: 'Expected an NPC ID, got "ann".' },
      { file: filename, line: 6, code: 'ink-tag', symbol: 'tag.audio', message: 'Expected an audio clip ID, got "greetng".' },
    ]);
  });

  test('reports the inkjs symbol and original line for an undeclared variable', async () => {
    const { diagnostics } = await rejected(fixture('undeclared.ink'), { filename: "quest's draft.ink" });
    expect(diagnostics).toEqual([
      expect.objectContaining({
        file: "quest's draft.ink", line: 5, code: 'ink-compile', symbol: 'typo',
        message: "Variable could not be found to assign to: 'typo'",
      }),
    ]);
  });

  test('reports the authored line of an unvisited knot and ignores functions', async () => {
    const { diagnostics, coverage } = await rejected(`${market}=== lost ===\nNadie llega.\n-> END\n`);
    expect(diagnostics).toEqual([
      { file: 'market.ink', line: 48, code: 'ink-unvisited-knot', symbol: 'lost', message: 'Ink knot "lost" was never visited.' },
    ]);
    expect(coverage.unvisitedKnots).toEqual(['lost']);
  });

  test.each([
    ['# spekaer: ana', 'tag.spekaer'],
    ['# audio:', 'tag.audio'],
    ['# vocab: llave,', 'tag.vocab[1]'],
    ['# vocab: {lessonNumber()}', 'tag.vocab'],
    ['#', 'tag.(empty)'],
  ])('rejects an invalid tag in a choice, %s', async (tag, symbol) => {
    const result = await rejected(market.replace('# vocab: llave]', `${tag}]`));
    expect(result.diagnostics).toEqual([expect.objectContaining({ line: 8, code: 'ink-tag', symbol })]);
  });

  test('accepts escaped hash marks and world-like prose without linting it as control syntax', async () => {
    await compiled(market.replace('Mira bien.', 'Mira \\# 2, giveProp(falso) y EXTERNAL.'));
  });

  test.each([
    ['giveProp("missing")', 'giveProp.args[0]', 'Unknown props ID "missing".'],
    ['giveProp(world_doors.id_doors_00660072006f006e0074002d0064006f006f0072)', 'giveProp.args[0]', 'Expected one props LIST token'],
    ['giveProp("key", "a-b")', 'giveProp.args', 'Expected 1 argument, got 2.'],
    ['giveProp()', 'giveProp.args', 'Expected 1 argument, got 0.'],
    ['giveProp(17)', 'giveProp.args[0]', 'Expected a literal ID or one generated LIST token.'],
    ['giveProp("k{lessonNumber()}")', 'giveProp.args[0]', 'Expected a literal ID or one generated LIST token.'],
    ['giveProp((id_props_0061002d0062, id_props_006b00650079))', 'giveProp.args[0]', 'Expected a literal ID or one generated LIST token.'],
  ])('rejects an unsafe external argument even in dead logic, %s', async (call, symbol, message) => {
    const result = await rejected(market.replace('Mira bien.', `{false:\n    ~ ${call}\n}`));
    expect(result.diagnostics).toEqual([
      expect.objectContaining({ line: 15, code: 'ink-external-argument', symbol }),
    ]);
    expect(result.diagnostics[0]?.message).toContain(message);
  });

  test.each([
    ['EXTERNAL custom(prop)', 'ink-external-declaration', 'custom'],
    ['VAR world_props = 1', 'ink-shadow', 'world_props'],
    ['CONST id_props_006b00650079 = "key"', 'ink-shadow', 'id_props_006b00650079'],
    ['=== function giveProp(prop) ===\n~ return', 'ink-shadow', 'giveProp'],
  ])('rejects a declaration that bypasses the generated header, %s', async (declaration, code, symbol) => {
    const result = await rejected(`${market}${declaration}\n`);
    expect(result.diagnostics).toEqual([expect.objectContaining({ line: 48, code, symbol })]);
  });

  test.each(['other.ink', '_world_externals.ink'])('rejects authored INCLUDE %s in memory', async (filename) => {
    const result = await rejected(`INCLUDE ${filename}\n${market}`);
    expect(result.diagnostics).toEqual([expect.objectContaining({ line: 1, code: 'ink-include', symbol: 'INCLUDE' })]);
  });

  test('checks branching and the authored dialogue length independently of control lines', async () => {
    const lines = ['Hola.', '¿Qué tal?', 'Buenos días.', 'Busco una llave.', 'Aquí la tienes.', 'Gracias.'];
    const short = await rejected(`${lines.join('\n')}\n* [Sí]\n    -> END\n* [No]\n    -> END\n`);
    expect(short.coverage.dialogueLines).toBe(6);
    expect(short.diagnostics.map(({ code }) => code)).toEqual(['ink-short-dialogue']);

    const boundary = await compiled(`${lines.join('\n')}\nHasta luego.\n* [Sí]\n    -> END\n* [No]\n    -> END\n`);
    expect(boundary.coverage.dialogueLines).toBe(7);
    const linear = await rejected(`${lines.join('\n')}\nHasta luego.\n-> END\n`);
    expect(linear.diagnostics.map(({ code }) => code)).toEqual(['ink-nonbranching']);
  });

  test('fails closed on a loose end', async () => {
    const result = await rejected(market.replace('Volvemos al mercado.\n-> END', 'Volvemos al mercado.'));
    expect(result.diagnostics).toContainEqual(expect.objectContaining({ line: 44, code: 'ink-compile-warning' }));
  });

  test('reports a runtime fault from a later indexed branch', async () => {
    const source = market.replace('[Deja la caja]', '[Deja la caja {giveProp("key")}]');
    const result = await rejected(source);
    const error = result.diagnostics.find(({ code }) => code === 'ink-runtime');
    expect(error?.line).toBe(20);
    expect(error?.choices).toEqual([{ index: 0, text: 'Buscar la llave' }]);
    expect(error?.message).toContain('External function giveProp');
  });

  test('replays Ink random choices with the same fixed seed', async () => {
    const source = market.replace('Buscar la llave #', 'Buscar {RANDOM(1, 10000)} la llave #');
    const limits = { maxDepth: 1 };
    const first = await rejected(source, { limits });
    expect(first.diagnostics[0]?.choices?.[0]?.text).toMatch(/^Buscar \d+ la llave$/);
    expect(await rejected(source, { limits })).toEqual(first);
  });

  test.each([
    { limits: { maxStates: 2 }, index: 1 },
    { limits: { maxDepth: 1 }, index: 0 },
  ])('fails closed at the configured exploration boundary, %j', async ({ limits, index }) => {
    const result = await rejected(market, { limits });
    expect(result.coverage.truncated).toBe(true);
    expect(result.diagnostics.find(({ code }) => code === 'ink-limit')?.choices?.[0]?.index).toBe(index);
  });

  test('bounds a tight divert loop inside Continue', async () => {
    const source = market.replace('Mira bien.', '-> box');
    const result = await rejected(source, { limits: { maxStepsPerState: 300 } });
    expect(result.coverage.truncated).toBe(true);
    expect(result.diagnostics).toContainEqual(expect.objectContaining({
      code: 'ink-limit', line: 13, symbol: 'box.0', choices: [{ index: 0, text: 'Buscar la llave' }],
    }));
  });

  test('bounds a repeatable choice loop across turns', async () => {
    const source = market.replace('* [Mirar la puerta # vocab: café]\n    -> hall', '+ [Mirar la puerta]\n    -> market');
    const result = await rejected(source, { limits: { maxDepth: 3 } });
    expect(result.coverage.truncated).toBe(true);
    expect(result.diagnostics.find(({ code }) => code === 'ink-limit')?.choices?.length).toBe(3);
  });

  test('checks an empty manifest kind with the same Zod rules as populated kinds', async () => {
    const result = await rejected(market, { manifest: { ...manifest, audioClips: [] } });
    expect(result.diagnostics).toContainEqual(expect.objectContaining({
      code: 'ink-tag', line: 6, symbol: 'tag.audio',
    }));
  });
});

describe('Ink runtime', () => {
  test('plays with pure Ink fallbacks and returns false from unbound queries', async () => {
    const { json } = await compiled();
    const effect = createInkStory(json);
    expect(effect.Continue()).toBe('Buenos días.\n');
    expect(effect.currentTags).toEqual(['speaker: ana', 'audio: greeting', 'vocab: llave, café']);
    expect(effect.ContinueMaximally()).toContain('Hay algo');
    expect(effect.currentChoices[0]?.tags).toEqual(['vocab: llave']);
    effect.ChooseChoiceIndex(0);
    expect(effect.ContinueMaximally()).toContain('Aquí está la caja');
    effect.ChooseChoiceIndex(0);
    expect(effect.ContinueMaximally()).toContain('La caja está abierta');

    const query = createInkStory(json);
    query.ContinueMaximally();
    query.ChooseChoiceIndex(1);
    expect(query.ContinueMaximally()).toContain('La puerta está cerrada');
    expect(query.canContinue).toBe(false);
  });

  test('passes canonical string IDs exactly once to validated host effects', async () => {
    const { json } = await compiled();
    const worldHost = host();
    const story = createInkStory(json, { manifest, host: worldHost });
    story.ContinueMaximally();
    story.ChooseChoiceIndex(0);
    story.ContinueMaximally();
    story.ChooseChoiceIndex(0);
    story.ContinueMaximally();
    expect(worldHost.giveProp).toHaveBeenCalledExactlyOnceWith('key');
    expect(worldHost.teachVocab).toHaveBeenCalledExactlyOnceWith('llave');
  });

  test('revalidates an Ink LIST value from compiled JSON before calling the runtime host', async () => {
    const { json } = await compiled();
    const worldHost = host();
    const story = createInkStory(json, { manifest: { ...manifest, props: [] }, host: worldHost });
    story.ContinueMaximally();
    story.ChooseChoiceIndex(0);
    expect(() => story.ContinueMaximally()).toThrow('giveProp.args[0]: Expected one props LIST token');
    expect(worldHost.giveProp).not.toHaveBeenCalled();
  });
});
