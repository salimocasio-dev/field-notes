import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { ContentCatalog, StageExamLoader } from '@coqui/content';
import { paperFor, parseCheckTest, scoredItems, type Answers, type CheckPaper } from '../src/models.ts';

export const repo = resolve(process.cwd(), '../../../..');
export function readFixture(path: string): unknown {
  return JSON.parse(readFileSync(resolve(repo, path), 'utf8')) as unknown;
}

export const loadedExam = await new StageExamLoader((path) =>
  Promise.resolve().then(() => readFileSync(resolve(repo, path), 'utf8')),
).load('es');
export const rawLevel = readFixture('content/check/es/level_check_form1.json');
const level = parseCheckTest(rawLevel);
const exam = parseCheckTest(loadedExam.test);
if (level.kind !== 'levelCheck' || exam.kind !== 'stageExam') throw new Error('Invalid real test fixtures.');
export const levelForm = level;
export const examForm = exam;
export const levelSound = loadedSoundId();

function loadedSoundId(): string {
  const scripts = readFixture('content/check/es/level_check_form1_scripts.json');
  if (typeof scripts !== 'object' || scripts === null || !('clips' in scripts) || !Array.isArray(scripts.clips)) {
    throw new Error('Missing level scripts.');
  }
  for (const row of scripts.clips as unknown[]) {
    if (typeof row !== 'object' || row === null || !('clipId' in row)) continue;
    if ('level' in row && row.level === 'sound_test' && typeof row.clipId === 'string') return row.clipId;
  }
  throw new Error('Missing sound test.');
}

export function course() {
  return new ContentCatalog((path) => Promise.resolve().then(() => readFileSync(resolve(repo, 'historia', path), 'utf8')));
}
export function correct(paper: CheckPaper): Answers {
  return Object.fromEntries(paper.tasks.flatMap((task) => scoredItems(task).map((item) => [
    item.id, item.answerKey.correctOptionIds.length > 0 ? item.answerKey.correctOptionIds : item.answerKey.correctOptionId,
  ])));
}
export function sample(paper: CheckPaper, index = 0): Answers {
  return Object.fromEntries(paper.tasks.flatMap((task) => scoredItems(task).map((item) => [
    item.id, item.answerKey.sampleAnswers[index] ?? item.answerKey.sampleAnswers[0] ?? '',
  ])));
}
export function strongExamAnswers() {
  return {
    reading: correct(paperFor(examForm, 'reading')),
    listening: correct(paperFor(examForm, 'listening')),
    writing: sample(paperFor(examForm, 'writing')),
    speaking: sample(paperFor(examForm, 'speaking')),
  };
}
