import { cp, mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { validateGlossary } from '../dev/quest/language.ts';
import { locateJson, readPack, validatePack } from '../dev/quest/pack.ts';
import { localJudge, recordLine } from '../dev/quest/recordings.ts';
import { questLines } from '../dev/quest/rubric.ts';
import { checkInk, compileSpatial, playHeadless, verifySimulation } from '../dev/quest/simulation.ts';
import { verifyQuest } from '../dev/quest/verify.ts';
import { validateLegacyVisual } from '../dev/quest/visual.ts';

const root = resolve(import.meta.dirname, '..');
const repo = resolve(root, '../../..');
const id = 'qa-kitchen-tour';
const tempDirectories: string[] = [];
async function temporary() {
  const dir = await mkdtemp(join(tmpdir(), 'coqui-quest-test-'));
  tempDirectories.push(dir);
  return dir;
}
afterEach(async () => {
  await Promise.all(tempDirectories.splice(0).map((dir) => rm(dir, { recursive: true, force: true })));
});

describe('verify:quest', () => {
  it.each([
    { args: [], rule: 'quest.id' },
    { args: ['../qa-kitchen-tour'], rule: 'quest.id' },
    { args: ['unknown-quest'], rule: 'quest.unknown' },
    { args: [id, 'extra'], rule: 'quest.id' },
  ])('rejects $args before running any stage', async ({ args, rule }) => {
    const report = await verifyQuest(args);
    expect(report).toMatchObject({ ok: false, stages: { input: { ok: false } }, artifacts: {},
      diagnostics: [{ stage: 'input', rule }],
    });
    expect(Object.keys(report.stages)).toEqual(['input']);
  });

  it('proves and plays the real kitchen pack with exact ordered checkpoints', async () => {
    const pack = await readPack(root, [id]);
    const spatial = await compileSpatial(pack, repo);
    const validated = validatePack(pack);
    validateGlossary(validated);
    expect(await checkInk(validated)).toMatchObject({ status: 'not-applicable' });
    const metrics = {};
    const harness = verifySimulation(validated, spatial, metrics);
    const played = await playHeadless(validated, harness, join(await temporary(), 'checkpoints.json'));
    expect(metrics).toMatchObject({ solver: { ok: true, exhaustive: true, softLockStates: 0 },
      fuzz: { runs: 48, seed: 1768, coverage: { TapActiveTarget: expect.any(Number) as unknown } },
    });
    expect(played.metrics.steps).toEqual(['find-fridge', 'find-stove']);
    expect(played.metrics.movementTicks).toBeGreaterThan(0);
    expect(played.checkpoints.every(({ step }) => step?.questId === id)).toBe(true);
    expect(() => { validateLegacyVisual(validated); }).not.toThrow();
  });

  it('pinpoints invalid quest fields and checks the vocab mapping in both directions', async () => {
    const pack = await readPack(root, [id]);
    const raw = { questId: id, startRoomId: 'typo' };
    const doc = locateJson(pack.questDoc.file, JSON.stringify(raw, null, 2), raw);
    expect(() => validatePack({ ...pack, questDoc: doc })).toThrow(expect.objectContaining({
      findings: expect.arrayContaining([expect.objectContaining({ path: ['startRoomId'], line: 3, rule: 'quest.schema' })]) as unknown,
    }));
    const validated = validatePack(pack);
    const stale = { ...validated, qa: { ...validated.qa, glossary: { extra: { word: 'mesa', meaning: 'table' } } } };
    expect(() => { validateGlossary(stale); }).toThrow(expect.objectContaining({
      findings: expect.arrayContaining([
        expect.objectContaining({ rule: 'quest.glossary.missing', path: ['glossary', 'nevera'] }),
        expect.objectContaining({ rule: 'quest.glossary.unused', path: ['glossary', 'extra'] }),
      ]) as unknown,
    }));
    const { quest } = validated;
    const withoutTags = { ...quest, steps: quest.steps.map((step) => ({
      ...step, lines: step.lines.map((line) => ({ ...line, vocabIds: [] })),
    })) };
    expect(() => { validateGlossary({ ...validated, quest: withoutTags }); }).toThrow('No quest dialogue uses vocabulary ID nevera');
  });

  it('fails invalid Ink before Playwright can run', async () => {
    const valid = validatePack(await readPack(root, [id]));
    const invalid = { ...valid, ink: '-> missing_knot\n' };
    await expect(checkInk(invalid)).rejects.toThrow(expect.objectContaining({
      findings: expect.arrayContaining([expect.objectContaining({ file: valid.inkFile, line: 1, rule: expect.stringMatching(/^quest\.ink\./u) as unknown })]) as unknown,
    }));
  });

  it('requires one local tap line for QF10 evidence without singling out an ID', async () => {
    const valid = validatePack(await readPack(root, [id]));
    expect(() => { validateLegacyVisual({ ...valid, id: 'other' }); }).not.toThrow();
    expect(() => { validateLegacyVisual({ ...valid, ink: '-> END' }); }).toThrow(expect.objectContaining({
      findings: [expect.objectContaining({ rule: 'quest.visual.unsupported' })],
    }));
  });

  it('rejects an impossible precondition at the solver', async () => {
    const pack = await readPack(root, [id]);
    const spatial = await compileSpatial(pack, repo);
    const valid = validatePack(pack);
    const quest = { ...valid.quest, steps: valid.quest.steps.map((step) => ({
      ...step, preconditions: [{ kind: 'flag' as const, flag: 'absent', value: true }],
    })) };
    expect(() => verifySimulation({ ...valid, quest }, spatial, {})).toThrow(expect.objectContaining({
      findings: expect.arrayContaining([expect.objectContaining({ rule: 'quest.solver.unsolvable' })]) as unknown,
    }));
  });

  it('keys recordings by content and repairs a corrupt recording', async () => {
    const pack = validatePack(await readPack(root, [id]));
    const [line] = questLines(pack);
    if (!line) throw new Error('Missing kitchen dialogue');
    const directory = await temporary();
    expect(await recordLine(directory, line, null)).toEqual({ cached: false, findings: [] });
    expect(await recordLine(directory, line, null)).toEqual({ cached: true, findings: [] });
    const [recording] = await readdir(directory);
    if (!recording) throw new Error('Missing cached verdict');
    await writeFile(join(directory, recording), '{ broken JSON');
    expect(await recordLine(directory, line, null)).toEqual({ cached: false, findings: [] });
    expect(await recordLine(directory, { ...line, text: 'Aquí está la mesa.' }, null)).toMatchObject({
      cached: false, findings: [expect.objectContaining({ rule: 'learning' })],
    });
  });

  it('blocks later stages on an actual vitest-evals dialogue failure', async () => {
    const directory = await temporary();
    const packs = join(directory, 'quests');
    await mkdir(packs);
    await cp(join(root, 'quests', id), join(packs, id), { recursive: true });
    const quest = join(packs, id, 'quest.json');
    const original = await readFile(quest, 'utf8');
    await writeFile(quest, original.replace('Aquí está la nevera.', 'Aquí está la mesa.'));
    const report = await verifyQuest([id], directory);
    expect(report).toMatchObject({
      ok: false, stages: { '2': { ok: false, metrics: { pedagogy: { passRate: 0.5, controls: 3 } } } },
      diagnostics: [{ stage: '2', rule: 'quest.eval.learning', file: quest, path: ['steps', 0, 'lines', 0, 'text'] }],
    });
    expect(report.stages['3']).toBeUndefined();
    expect(report.stages['5']).toBeUndefined();
    expect(report.artifacts['browserLog']).toBeUndefined();
  }, 120_000);

  it('prohibits the optional judge in CI before reading an executable', async () => {
    await expect(localJudge({ CI: 'true', COQUI_QUEST_JUDGE: '1' })).rejects.toThrow('disabled in CI');
  });
});
