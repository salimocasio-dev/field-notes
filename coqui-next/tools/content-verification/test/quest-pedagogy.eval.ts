import { readFileSync, writeFileSync } from 'node:fs';
import process from 'node:process';
import { afterAll, expect } from 'vitest';
import { createHarness, describeEval } from 'vitest-evals';
import { z } from 'zod';
import { localJudge, recordLine, type Evaluation } from '../dev/quest/recordings.ts';
import { lineSchema, rubricNames, scoreLine, type LineCase } from '../dev/quest/rubric.ts';

const inputSchema = z.strictObject({
  recordings: z.string(), report: z.string(), lines: z.array(lineSchema).min(1),
});
const inputFile = process.env['COQUI_QUEST_EVAL_INPUT'];
if (!inputFile) throw new Error('Run this suite through verify:quest.');
const input = inputSchema.parse(JSON.parse(readFileSync(inputFile, 'utf8')) as unknown);
const judge = await localJudge(process.env);
const passedControls: string[] = [];
const scores: { index: number; output: Evaluation }[] = [];

const harness = createHarness<{ line: LineCase; control: boolean }, Evaluation>({
  name: 'Coqui quest pedagogy',
  async run({ input: { line, control } }) {
    const output = control
      ? { findings: scoreLine(line), cached: false }
      : await recordLine(input.recordings, line, judge);
    return { events: [{ type: 'message', role: 'user', content: line.text }], output };
  },
});

const controls = [
  { rule: rubricNames[0], text: '[TODO] La nevera', vocabIds: [] },
  { rule: rubricNames[1], text: 'Dónde está la la nevera?', vocabIds: [] },
  { rule: rubricNames[2], text: 'Aquí está la mesa.', vocabIds: ['nevera'] },
];

describeEval('Quest dialogue pedagogy', { harness }, (it) => {
  for (const [index, line] of input.lines.entries()) {
    it(line.path.join('.'), async ({ run }) => {
      const { output } = await run({ line, control: false });
      expect(output).toBeDefined();
      scores.push({ index, output });
      expect(output.findings).toEqual([]);
    });
  }

  for (const { rule, text, vocabIds } of controls) {
    it(`rejects the ${rule} control`, async ({ run }) => {
      const line = { path: [], text, vocabIds, glossary: { nevera: { word: 'nevera', meaning: 'refrigerator' } } };
      const { output } = await run({ line, control: true });
      expect(output.findings.map(({ rule }) => rule)).toContain(rule);
      passedControls.push(rule);
    });
  }

  afterAll(() => {
    writeFileSync(input.report, JSON.stringify({ scores, controls: passedControls.length, mode: judge ? 'local-judge' : 'deterministic' }) + '\n');
  });
});
