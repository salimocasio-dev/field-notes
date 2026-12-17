// Checks that the ported Dart fixtures parse as check tests, and prints their shape.
//   node test/visual/validate-fixtures.mjs
import console from 'node:console';
import assert from 'node:assert/strict';
import { parseCheckTest } from '../../src/models.ts';
import { forWeb, levelCheckFixture, stageExamFixture } from './fixtures.ts';

const level = parseCheckTest(forWeb(levelCheckFixture, 'es'));
const exam = parseCheckTest(forWeb(stageExamFixture, 'es'));
assert.throws(() => parseCheckTest({ ...levelCheckFixture, languageCode: 'es' }), /Missing check text/, 'expected the raw Dart empty prompts to be rejected');
assert.equal(level.kind, 'levelCheck');
assert.equal(exam.kind, 'stageExam');
assert.deepEqual(level.papers.map((paper) => paper.skill), ['reading', 'listening', 'writing', 'speaking']);
assert.deepEqual(exam.papers.map((paper) => paper.skill), ['reading', 'listening', 'writing', 'speaking']);
for (const test of [level, exam]) {
  console.log(test.id, test.papers.map((paper) => `${paper.skill}:${String(paper.tasks.length)}t/${String(paper.tasks.reduce((n, task) => n + task.items.length, 0))}i`).join(' '));
}
