import { SPANISH } from '@coqui/contracts';
import type { CheckSkill } from '@coqui/progress';
import { expect, test } from 'vitest';
import { buildStageExamResult, examPassed, examShownPassage } from '../src/exam-scoring.ts';
import { examPaper, freshExam, withExamPaper } from '../src/exam-session.ts';
import { paperFor, parseCheckTest, scoredItems, skills, type CheckTask } from '../src/models.ts';
import { itemCorrectCount, objectivePoints, orderedOptionsForTask, paperQuestionCount, scoreTask, sieleLevelForPoints } from '../src/objective.ts';
import { countCheckWords, scoreSpeakingItem, scoreSpeakingTask, scoreWritingTask } from '../src/open-scoring.ts';
import { correct, examForm, levelForm, loadedExam, sample, strongExamAnswers } from './forms.ts';

function task(skill: CheckSkill, at: number): CheckTask {
  const found = paperFor(levelForm, skill).tasks[at];
  if (found === undefined) throw new Error('No such fixture task.');
  return found;
}

test('loads the raw real forms with their original task counts and denominators', () => {
  expect(levelForm.papers.map(({ tasks }) => tasks.length)).toEqual([5, 6, 2, 5]);
  expect(examForm.papers.map(({ tasks }) => tasks.length)).toEqual([4, 4, 2, 3]);
  expect(paperQuestionCount(paperFor(levelForm, 'reading'))).toBe(38);
  expect(paperQuestionCount(paperFor(levelForm, 'listening'))).toBe(38);
  expect(paperQuestionCount(paperFor(examForm, 'reading'))).toBe(25);
  expect(paperQuestionCount(paperFor(examForm, 'listening'))).toBe(25);
  expect(loadedExam.missingRecordedClipIds).toEqual(loadedExam.requiredClipIds);
  expect(Object.keys(loadedExam.picturePaths).length).toBeGreaterThan(10);
  expect(() => parseCheckTest({ ...levelForm, papers: levelForm.papers.slice(1) })).toThrow('all four');
});

test.each<[CheckSkill, number[]]>([
  ['reading', [33, 66, 118, 178, 217]], ['listening', [33, 66, 112, 164, 211]],
  ['writing', [34, 69, 104, 167, 215]], ['speaking', [40, 76, 125, 176, 215]],
])('applies each score boundary for %s', (skill, boundaries) => {
  const bands = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1'];
  boundaries.forEach((point, at) => {
    expect(sieleLevelForPoints(skill, point - 1)).toBe(bands[at]);
    expect(sieleLevelForPoints(skill, point)).toBe(bands[at + 1]);
  });
  expect(sieleLevelForPoints(skill, 250)).toBe('c1');
});

test('balances correct positions with the Flutter FNV and Mulberry32 ordering', () => {
  const first = task('reading', 0);
  const ordering = [...orderedOptionsForTask(first, 123).values()].map((options) => options.map(({ id }) => id).join(''));
  expect(ordering).toEqual(['cba', 'cab', 'cab', 'bac', 'acb']);
  const hits = [0, 0, 0];
  for (const item of scoredItems(first)) {
    const at = orderedOptionsForTask(first, 123).get(item.id)?.findIndex(({ id }) => id === item.answerKey.correctOptionId) ?? -1;
    hits[at] = (hits[at] ?? 0) + 1;
  }
  expect(Math.max(...hits)).toBeLessThanOrEqual(2);
  const shared = task('listening', 2);
  expect(orderedOptionsForTask(shared, 123).get(shared.items[0]?.id ?? '')).toEqual(shared.sharedOptions);
});

test('awards partial multi-answer credit, deduplicates, and rejects over-selection', () => {
  const item = task('listening', 5).items[0];
  if (item === undefined) throw new Error('Missing multi-answer fixture.');
  const ids = item.answerKey.correctOptionIds;
  expect(ids).toHaveLength(6);
  expect(itemCorrectCount(item, [...ids.slice(0, 3), ...ids.slice(0, 3)])).toBe(3);
  expect(itemCorrectCount(item, [...ids, 'extra'])).toBe(0);
  expect(scoreTask(task('listening', 5), { [item.id]: ids.slice(0, 3) }).shouldStopEarly).toBe(false);
  expect(scoreTask(task('listening', 5), { [item.id]: ids.slice(0, 2) }).shouldStopEarly).toBe(true);
});

test('retains the full placement denominator after an early stop', () => {
  const reading = paperFor(levelForm, 'reading');
  expect(objectivePoints(reading, correct(reading), 0)).toBe(33);
  expect(objectivePoints(reading, correct(reading))).toBe(250);
  const first = task('reading', 0);
  expect(scoreTask(first, correct({ ...reading, tasks: [] }))).toEqual({ total: 5, correct: 0, shouldStopEarly: true });
});

test('writing recognises Unicode words, penalises prompt copying and repeated text', () => {
  const first = task('writing', 0);
  const passage = first.passages[0];
  const item = first.items[0];
  if (passage?.text === undefined || item === undefined) throw new Error('Missing writing fixture.');
  const exemplar = item.answerKey.sampleAnswers[0] ?? '';
  expect(countCheckWords('¿¡ mañana ٣ كلمة …')).toBe(3);
  expect(scoreWritingTask(first, passage.text, SPANISH, passage)).toBe(0.05);
  expect(scoreWritingTask(first, 'aaaa '.repeat(100), SPANISH)).toBeLessThanOrEqual(0.05);
  expect(scoreWritingTask(first, exemplar, SPANISH, passage)).toBeGreaterThan(0.6);
});

test('speech echoes cannot pass and a real sample uses the recognition confidence', () => {
  const first = task('speaking', 0);
  const item = first.items[0];
  if (item === undefined) throw new Error('Missing speaking fixture.');
  const exemplar = item.answerKey.sampleAnswers[0] ?? '';
  expect(scoreSpeakingItem(first, item, item.prompt, SPANISH, 1)).toBe(0.05);
  expect(scoreSpeakingItem(first, item, exemplar, SPANISH, 1)).toBeGreaterThan(
    scoreSpeakingItem(first, item, exemplar, SPANISH, 0),
  );
  expect(scoreSpeakingTask(first, {}, SPANISH).shouldStopEarly).toBe(true);
  expect(scoreSpeakingTask(first, sample({ ...paperFor(levelForm, 'speaking'), tasks: [first] }), SPANISH).shouldStopEarly).toBe(false);
});

test('uses both DELE groups with the inclusive threshold and excludes worked examples', () => {
  let sitting = freshExam(examForm, 0);
  const answers = strongExamAnswers();
  for (const skill of skills) sitting = withExamPaper(sitting, skill, {
    ...examPaper(sitting, skill), finishedAtMs: 1, answers: answers[skill],
  });
  const result = buildStageExamResult(examForm, sitting, SPANISH, 1);
  expect(result.reading.points).toBe(25);
  expect(result.listening.points).toBe(25);
  expect(result.writing.points).toBeGreaterThanOrEqual(20);
  expect(result.speaking.points).toBeGreaterThanOrEqual(20);
  expect(examPassed(result)).toBe(true);
  const onThreshold = {
    ...result, reading: { ...result.reading, points: 20 }, writing: { ...result.writing, points: 10 },
    listening: { ...result.listening, points: 18 }, speaking: { ...result.speaking, points: 12 },
  };
  expect(examPassed(onThreshold)).toBe(true);
  expect(examPassed({ ...onThreshold, reading: result.reading, speaking: { ...result.speaking, points: 11 } })).toBe(false);
  const objective = paperFor(examForm, 'reading');
  const onlyExamples = Object.fromEntries(objective.tasks.flatMap((entry) => entry.items.filter(({ isExample }) => isExample)
    .map((item) => [item.id, item.answerKey.correctOptionId])));
  expect(objectivePoints(objective, onlyExamples)).toBe(0);
});

test('uses the chosen DELE card’s follow-up and rejects copied instructions', () => {
  const paper = paperFor(examForm, 'speaking');
  const choiceTask = paper.tasks[1];
  const followUp = paper.tasks[2];
  if (choiceTask === undefined || followUp === undefined || followUp.items[0] === undefined) throw new Error('Missing cards.');
  const choices = { [choiceTask.id]: choiceTask.passages[1]?.id ?? '' };
  expect(examShownPassage(paper, followUp, followUp.items[0], choices)).toBe(followUp.passages[1]);
  const sitting = freshExam(examForm, 0);
  const answers = Object.fromEntries(paper.tasks.flatMap((entry) => scoredItems(entry).map(({ id }) => [id, entry.instructions])));
  const completed = withExamPaper(sitting, 'speaking', { ...examPaper(sitting, 'speaking'), choices, answers });
  expect(buildStageExamResult(examForm, completed, SPANISH, 1).speaking.points).toBeLessThan(5);
});
