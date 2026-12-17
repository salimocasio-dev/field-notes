import { readFile, stat, writeFile } from 'node:fs/promises';
import { basename, dirname, isAbsolute, join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { z } from 'zod';
import type { QuestQaCheckpoint } from '@coqui/testing';
import type { ValidatedPack } from './pack.ts';
import { command, fail, node, type Verification } from './report.ts';

const audit = z.object({ ok: z.literal(true) });
const visualReport = z.object({
  runId: z.string(), commit: z.string(), mode: z.literal('quest'),
  failures: z.array(z.string()), browserErrors: z.array(z.string()), findings: z.array(z.unknown()),
  quest: z.object({
    fixture: z.string(), critic: z.string(), reverseOrder: z.array(z.string()),
    steps: z.array(z.object({
      questId: z.string(), stepId: z.string(), roomId: z.string(), targetEntityId: z.string(),
      objectiveText: z.string(), restored: z.object({ checkpoint: z.unknown() }),
      dialogue: z.object({ line: z.unknown() }),
      glossary: z.array(z.strictObject({ id: z.string(), word: z.string(), meaning: z.string() })),
      audits: z.object({
        raycast: audit.extend({ probes: z.array(z.unknown()).length(9) }), spatial: audit, beacon: audit, health: audit,
      }),
      sheet: z.string(), stateFile: z.string(), panels: z.array(z.object({ file: z.string() })).length(4),
    })),
  }).nullable(),
});

export function requireVisualSupport(pack: ValidatedPack) {
  // QF10 currently supplies just this fixed browser layout and one captured line per step.
  const targets = new Map([['find-fridge', 'ta_kitchen_fridge'], ['find-stove', 'ta_kitchen_stove']]);
  if (pack.id !== 'qa-kitchen-tour' || pack.ink !== undefined || pack.quest.startRoomId !== 'home_kitchen' ||
    pack.quest.steps.length !== targets.size || !pack.quest.steps.every((step) =>
      step.targetRoomId === 'home_kitchen' && step.trigger.kind === 'tap' &&
      targets.get(step.stepId) === step.targetEntityId && step.lines.length === 1)) {
    return fail(pack.questDoc.file, 'quest.visual.unsupported',
      'QF10 supports only the two single-line kitchen-tour tap targets. Add a candidate-driven visual adapter before verifying this pack.', ['steps']);
  }
}

function assertStepEvidence(pack: ValidatedPack, steps: NonNullable<z.infer<typeof visualReport>['quest']>['steps'],
  checkpoints: readonly QuestQaCheckpoint[], file: string) {
  if (steps.length !== pack.quest.steps.length) return fail(file, 'quest.visual.coverage', 'QF10 did not cover every candidate step.', ['quest', 'steps']);
  for (const [index, candidate] of pack.quest.steps.entries()) {
    const step = steps[index];
    const line = candidate.lines[0];
    const path = ['quest', 'steps', index];
    if (!step || !line || step.questId !== pack.id || step.stepId !== candidate.stepId ||
      step.targetEntityId !== candidate.targetEntityId || step.roomId !== candidate.targetRoomId ||
      step.objectiveText !== candidate.hudPrompt || !isDeepStrictEqual(step.restored.checkpoint, checkpoints[index])) {
      return fail(file, 'quest.visual.checkpoint', `QF10 objective or replay differs from the headless checkpoint for ${candidate.stepId}.`, path);
    }
    const glossary = line.vocabIds.map((id) => ({ id, ...pack.qa.glossary[id] }));
    if (!isDeepStrictEqual(step.dialogue.line, line) || !isDeepStrictEqual(step.glossary, glossary)) {
      return fail(file, 'quest.visual.content-drift',
        `QF10 rendered fixture dialogue or glossary that differs from the candidate at ${candidate.stepId}. Sync the fixture or use a candidate-driven adapter.`, path);
    }
  }
}

async function evidenceFile(directory: string, file: string, extension: string) {
  if (file !== basename(file) || !file.endsWith(extension)) return fail(directory, 'quest.visual.artifact', 'QF10 returned an unsafe artifact path.');
  const absolute = join(directory, file);
  const info = await stat(absolute).catch(() => undefined);
  if (!info?.isFile() || info.size === 0) return fail(absolute, 'quest.visual.artifact', 'QF10 did not write this artifact.');
  return absolute;
}

export async function runVisual(pack: ValidatedPack, root: string, file: string, checkpoints: readonly QuestQaCheckpoint[],
  directory: string, artifacts: Verification['artifacts']) {
  requireVisualSupport(pack);
  const qaRoot = join(root, '../../e2e/town-visual-qa');
  const sha = command('git', ['rev-parse', 'HEAD'], qaRoot, 10_000);
  const child = node(['test/run.ts', '--quest-only', `--checkpoints=${file}`], qaRoot, 300_000);
  const log = join(directory, 'browser.log');
  await writeFile(log, child.stdout + child.stderr);
  artifacts['browserLog'] = log;
  const reportFile = child.stdout.trimEnd().split('\n').at(-1) ?? '';
  const evidence = dirname(reportFile);
  if (!isAbsolute(reportFile) || dirname(evidence) !== join(qaRoot, 'test-results') || basename(reportFile) !== 'report.json') {
    return fail(log, 'quest.visual.report', `QF10 did not return its current report (exit ${String(child.exitCode)}). Inspect the browser log.`);
  }
  artifacts['visualReport'] = reportFile;
  const parsed = visualReport.safeParse(JSON.parse(await readFile(reportFile, 'utf8')) as unknown);
  if (!parsed.success) return fail(reportFile, 'quest.visual.report', parsed.error.message);
  const report = parsed.data;
  const errors = [...report.failures, ...report.browserErrors];
  if (child.exitCode !== 0 || errors.length || report.findings.length) {
    return fail(reportFile, 'quest.visual.audit', errors.join('\n') || `QF10 failed (exit ${String(child.exitCode)}). Inspect the browser log.`);
  }
  const data = report.quest;
  const reverse = [...pack.quest.steps].reverse().map(({ stepId }) => stepId);
  if (report.runId !== basename(evidence) || report.commit !== sha.stdout.trim() || !data || data.fixture !== pack.id ||
    !isDeepStrictEqual(data.reverseOrder, reverse)) {
    return fail(reportFile, 'quest.visual.identity', 'QF10 report does not identify the current commit, candidate, and reverse replay.');
  }
  const observed: unknown = JSON.parse(await readFile(join(evidence, 'quest-checkpoints.json'), 'utf8'));
  if (!isDeepStrictEqual(observed, checkpoints)) {
    return fail(reportFile, 'quest.visual.replay', 'QF10 did not consume the exact headless checkpoint file.');
  }
  assertStepEvidence(pack, data.steps, checkpoints, reportFile);
  artifacts['contactSheets'] = await Promise.all(data.steps.map(({ sheet }) => evidenceFile(evidence, sheet, '.png')));
  artifacts['stepEvidence'] = await Promise.all(data.steps.map(({ stateFile }) => evidenceFile(evidence, stateFile, '.json')));
  artifacts['panels'] = await Promise.all(data.steps.flatMap(({ panels }) => panels.map(({ file: panel }) => evidenceFile(evidence, panel, '.png'))));
  return { steps: data.steps.length, rays: data.steps.length * 9, critic: data.critic, commit: report.commit };
}
