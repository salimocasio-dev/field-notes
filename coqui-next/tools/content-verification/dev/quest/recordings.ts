import { createHash, randomUUID } from 'node:crypto';
import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { isAbsolute, join } from 'node:path';
import { z } from 'zod';
import { command } from './report.ts';
import { rubricFindingSchema, rubricVersion, scoreLine, type LineCase } from './rubric.ts';

export const verdictSchema = z.strictObject({ findings: z.array(rubricFindingSchema).max(20) });
const recordingSchema = verdictSchema.extend({ key: z.string() });
export type Evaluation = z.infer<typeof verdictSchema> & { cached: boolean };
export type Judge = { executable: string; digest: string } | null;

export async function localJudge(env: NodeJS.ProcessEnv): Promise<Judge> {
  const flag = env['COQUI_QUEST_JUDGE'];
  if (flag === undefined) return null;
  if (flag !== '1') throw new Error('Set COQUI_QUEST_JUDGE=1 to enable the optional local judge.');
  if (env['CI'] !== undefined || env['GITHUB_ACTIONS'] !== undefined) throw new Error('The optional local judge is disabled in CI.');
  const executable = env['COQUI_QUEST_JUDGE_EXECUTABLE'];
  if (executable === undefined || !isAbsolute(executable)) {
    throw new Error('Set COQUI_QUEST_JUDGE_EXECUTABLE to an absolute path to an offline executable.');
  }
  const digest = createHash('sha256').update(await readFile(executable)).digest('hex');
  return { executable, digest };
}

function judgeLine(input: LineCase, judge: NonNullable<Judge>, cwd: string) {
  const result = command(judge.executable, [], cwd, 10_000, {
    input: JSON.stringify({ rubricVersion, text: input.text, vocabIds: input.vocabIds, glossary: input.glossary }) + '\n',
    env: { LANG: 'C.UTF-8' },
  });
  if (result.exitCode !== 0) throw new Error(`Local judge failed (exit ${String(result.exitCode)}): ${result.stderr}`);
  return verdictSchema.parse(JSON.parse(result.stdout) as unknown).findings;
}

export async function recordLine(directory: string, input: LineCase, judge: Judge): Promise<Evaluation> {
  const { text, vocabIds, glossary } = input;
  const key = createHash('sha256').update(JSON.stringify({
    rubricVersion, judge: judge?.digest ?? null, text, vocabIds, glossary,
  })).digest('hex');
  const file = join(directory, key + '.json');
  try {
    const recording = recordingSchema.safeParse(JSON.parse(await readFile(file, 'utf8')) as unknown);
    if (recording.success && recording.data.key === key) return { findings: recording.data.findings, cached: true };
  } catch (error) {
    if (!(error instanceof SyntaxError) && !(error instanceof Error && 'code' in error && error.code === 'ENOENT')) throw error;
  }
  await mkdir(directory, { recursive: true });
  const findings = scoreLine(input);
  if (judge !== null) findings.push(...judgeLine(input, judge, directory));
  const temporary = join(directory, key + '.' + randomUUID() + '.tmp');
  try {
    // Write complete recordings even when separate invocations evaluate the same line.
    await writeFile(temporary, JSON.stringify({ key, findings }) + '\n', { flag: 'wx' });
    await rename(temporary, file);
  } finally {
    await rm(temporary, { force: true });
  }
  return { findings, cached: false };
}
