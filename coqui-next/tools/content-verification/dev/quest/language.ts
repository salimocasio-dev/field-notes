import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import process from 'node:process';
import { z } from 'zod';
import type { ValidatedPack } from './pack.ts';
import { fail, GateFailure, node, type Finding } from './report.ts';
import { localJudge, verdictSchema } from './recordings.ts';
import { questLines, rubricVersion, words } from './rubric.ts';

const diagnosticSchema = z.object({
  file: z.string(), line: z.int().positive(), column: z.int().positive().optional(),
  path: z.array(z.union([z.string(), z.number()])), rule: z.string(), message: z.string(),
});
const lintReport = z.object({
  diagnostics: z.array(diagnosticSchema), skipped: z.array(diagnosticSchema), exitCode: z.int(),
});

export function validateGlossary(pack: ValidatedPack) {
  const findings: Finding[] = [];
  const manifest = new Set(pack.manifest.vocab);
  const used = new Set<string>();
  for (const { path, vocabIds } of questLines(pack)) {
    vocabIds.forEach((id, index) => {
      used.add(id);
      if (vocabIds.indexOf(id) !== index) {
        findings.push(pack.questDoc.finding([...path.slice(0, -1), 'vocabIds', index],
          'quest.glossary.duplicate', `Vocabulary tag ${id} appears twice on this line.`));
      }
    });
  }
  for (const id of manifest) {
    const entry = pack.qa.glossary[id];
    if (!Object.hasOwn(pack.qa.glossary, id) || !entry || words(entry.word).length === 0) {
      findings.push(pack.qaDoc.finding(['glossary', id], 'quest.glossary.missing', `Define a glossary word and meaning for ${id}.`));
    }
    if (!used.has(id)) findings.push(pack.worldDoc.finding(['vocab', pack.manifest.vocab.indexOf(id)],
      'quest.glossary.unused', `No quest dialogue uses vocabulary ID ${id}.`));
  }
  for (const id of Object.keys(pack.qa.glossary)) {
    if (!manifest.has(id)) findings.push(pack.qaDoc.finding(['glossary', id], 'quest.glossary.unused',
      `Glossary ID ${id} is absent from the quest's world manifest.`));
  }
  if (findings.length > 0) throw new GateFailure(findings);
}

export async function runTypecheck(root: string, directory: string, metrics: Record<string, unknown>) {
  const tsc = node([join(root, '../../node_modules/typescript/bin/tsc'), '--noEmit', '--pretty', 'false'], root, 180_000);
  const tscLog = join(directory, 'typecheck.log');
  await writeFile(tscLog, tsc.stdout + tsc.stderr);
  metrics['typecheck'] = { exitCode: tsc.exitCode, log: tscLog };
  if (tsc.exitCode !== 0) {
    const findings = tsc.stdout.split('\n').flatMap((line) => {
      const match = /^(?<file>.+)\((?<line>\d+),(?<column>\d+)\): error (?<rule>TS\d+): (?<message>.+)$/u.exec(line)?.groups;
      const { file, line: number, column, rule, message } = match ?? {};
      return file && rule && message ? [{ file: join(root, file), line: Number(number), column: Number(column),
        rule, message, path: [] }] : [];
    });
    if (findings.length) throw new GateFailure(findings);
    return fail(tscLog, 'quest.typecheck', `Package tsc --noEmit failed. ${tsc.stderr}`);
  }

}

export async function runStatic(pack: ValidatedPack, root: string, directory: string, metrics: Record<string, unknown>) {
  await runTypecheck(root, directory, metrics);
  const lint = join(root, '../guardrails/quest-lint.mjs');
  const maxRank = pack.qa.maxLemmaRank;
  const args = [lint, '--json', ...(maxRank === undefined ? [] : ['--max-lemma-rank', String(maxRank)]),
    pack.questDoc.file, pack.worldDoc.file, pack.audioFile];
  const child = node(args, root);
  const lintLog = join(directory, 'quest-lint.json');
  await writeFile(lintLog, child.stdout);
  let report;
  try {
    report = lintReport.parse(JSON.parse(child.stdout) as unknown);
  } catch {
    return fail(lintLog, 'quest.lint.report', `QF03 did not produce a valid JSON report. ${child.stderr}`);
  }
  metrics['lint'] = { ...report, maxLemmaRank: maxRank ?? 5000, report: lintLog };
  if (report.exitCode !== child.exitCode) return fail(lintLog, 'quest.lint.exit', 'QF03 exit status disagrees with its report.');
  if (report.diagnostics.length) throw new GateFailure(report.diagnostics);
  if (child.exitCode !== 0) return fail(lintLog, 'quest.lint.exit', `QF03 exited ${String(child.exitCode)}. ${child.stderr}`);
  validateGlossary(pack);
  metrics['glossaryIds'] = pack.manifest.vocab.length;
}

const evalReport = z.strictObject({
  scores: z.array(z.strictObject({
    index: z.int().nonnegative(), output: verdictSchema.extend({ cached: z.boolean() }),
  })),
  controls: z.int().min(0).max(3),
  mode: z.enum(['deterministic', 'local-judge']),
});

export async function runPedagogy(pack: ValidatedPack, root: string, directory: string, metrics: Record<string, unknown>) {
  try {
    await localJudge(process.env);
  } catch (error) {
    return fail(pack.qaDoc.file, 'quest.eval.judge', error instanceof Error ? error.message : String(error));
  }
  const lines = questLines(pack);
  if (lines.length === 0) return fail(pack.questDoc.file, 'quest.eval.empty', 'Provide quest dialogue for the pedagogical gate.', ['steps']);
  const input = join(directory, 'eval-input.json');
  const report = join(directory, 'pedagogy.json');
  const log = join(directory, 'vitest-evals.log');
  const recordings = join(root, '.vitest-evals', 'recordings');
  await writeFile(input, JSON.stringify({ lines, report, recordings }) + '\n');
  const vitest = join(root, '../../node_modules/vitest/vitest.mjs');
  const child = node([vitest, 'run', '--config', 'dev/quest/vitest.config.mjs', '--no-color'],
    root, 120_000, { ...process.env, COQUI_QUEST_EVAL_INPUT: input });
  await writeFile(log, child.stdout + child.stderr);
  let evaluation;
  try {
    evaluation = evalReport.parse(JSON.parse(await readFile(report, 'utf8')) as unknown);
  } catch {
    return fail(log, 'quest.eval.report', 'The vitest-evals suite did not produce a valid verdict. Inspect the suite log.');
  }
  const passed = evaluation.scores.filter(({ output }) => output.findings.length === 0).length;
  metrics['pedagogy'] = {
    lines: lines.length, passed, passRate: passed / lines.length, controls: evaluation.controls,
    cacheHits: evaluation.scores.filter(({ output }) => output.cached).length,
    mode: evaluation.mode, rubricVersion, report, log,
  };
  const visited = new Set<number>();
  const findings = evaluation.scores.flatMap(({ index, output }) => {
    const line = lines[index];
    if (!line || visited.has(index)) return fail(report, 'quest.eval.coverage', 'Unexpected line index in the eval verdict.');
    visited.add(index);
    return output.findings.map(({ rule, message }) => pack.questDoc.finding(line.path, `quest.eval.${rule}`, message));
  });
  if (visited.size !== lines.length || evaluation.controls !== 3 || (child.exitCode !== 0 && findings.length === 0)) {
    findings.push({ file: log, path: [], rule: 'quest.eval.suite', message: 'The eval suite failed or omitted quest lines. Inspect its log.' });
  }
  if (findings.length > 0) throw new GateFailure(findings);
}
