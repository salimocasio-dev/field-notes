import type { CheckSkill } from '@coqui/progress';
import {
  fields, mapNumbers, mapStrings, number, skills, string,
  type Answers, type CheckPaper, type StageExamTest,
} from './models.ts';
import { asksForCard } from './open-scoring.ts';

export interface ExamPaperSession {
  readonly startedAtMs?: number;
  readonly prepStartedAtMs?: number;
  readonly prepElapsedMs?: number;
  readonly elapsedMs: number;
  readonly finishedAtMs?: number;
  readonly timedOut?: boolean;
  readonly taskIndex: number;
  readonly pageIndex: number;
  readonly answers: Answers;
  readonly plays: Readonly<Record<string, number>>;
  readonly choices: Readonly<Record<string, string>>;
  readonly options: Readonly<Record<string, readonly number[]>>;
  readonly notes?: string;
  readonly stepIndex: number;
  readonly spentMs?: Readonly<Record<string, number>>;
}

export interface ExamSession {
  readonly testId: string;
  readonly startedAtMs: number;
  readonly papers: Partial<Readonly<Record<CheckSkill, ExamPaperSession>>>;
}

const blankPaper: ExamPaperSession = {
  elapsedMs: 0, taskIndex: 0, pageIndex: 0, answers: {}, plays: {}, choices: {}, options: {}, stepIndex: 0,
};

export function examPaper(session: ExamSession, skill: CheckSkill): ExamPaperSession {
  return session.papers[skill] ?? blankPaper;
}
export function currentPaper(session: ExamSession): CheckSkill | undefined {
  return skills.find((skill) => examPaper(session, skill).finishedAtMs === undefined);
}
export function withExamPaper(session: ExamSession, skill: CheckSkill, paper: ExamPaperSession): ExamSession {
  return { ...session, papers: { ...session.papers, [skill]: paper } };
}

function nonNegative(value: unknown): number {
  return Math.max(0, Math.trunc(number(value)));
}
function readExamPaper(value: unknown): ExamPaperSession {
  const row = fields(value);
  const times = mapNumbers(row);
  const { startedAtMs, prepStartedAtMs, finishedAtMs } = {
    startedAtMs: times['startedAtMs'], prepStartedAtMs: times['prepStartedAtMs'], finishedAtMs: times['finishedAtMs'],
  };
  return {
    ...blankPaper,
    ...(startedAtMs === undefined ? {} : { startedAtMs }),
    ...(prepStartedAtMs === undefined ? {} : { prepStartedAtMs }),
    ...(finishedAtMs === undefined ? {} : { finishedAtMs }),
    ...(row['timedOut'] === true ? { timedOut: true } : {}),
    prepElapsedMs: nonNegative(row['prepElapsedMs']),
    elapsedMs: nonNegative(row['elapsedMs']),
    taskIndex: nonNegative(row['taskIndex']),
    pageIndex: nonNegative(row['pageIndex']),
    stepIndex: nonNegative(row['stepIndex']),
    answers: fields(row['answers']),
    plays: mapNumbers(row['plays']),
    choices: mapStrings(row['choices']),
    options: Object.fromEntries(Object.entries(fields(row['options'])).map(
      ([key, values]) => [key, Array.isArray(values) ? values.filter(
        (entry): entry is number => typeof entry === 'number' && Number.isInteger(entry) && entry >= 0,
      ) : []],
    )),
    notes: string(row['notes']),
    spentMs: mapNumbers(row['spentMs']),
  };
}
export function readExamSession(value: unknown, testId: string): ExamSession | null {
  const row = fields(value);
  if (row['testId'] !== testId || !Number.isFinite(row['startedAtMs'])) return null;
  const papers = fields(row['papers']);
  return {
    testId, startedAtMs: number(row['startedAtMs']),
    papers: Object.fromEntries(skills.filter((skill) => papers[skill] !== undefined)
      .map((skill) => [skill, readExamPaper(papers[skill])])),
  };
}
export function freshExam(test: StageExamTest, now: number): ExamSession {
  return { testId: test.id, startedAtMs: now, papers: {} };
}

export function fillTalkChoices(paper: CheckPaper, saved: ExamPaperSession): ExamPaperSession {
  const choices = { ...saved.choices };
  const options = { ...saved.options };
  for (const task of paper.tasks.filter(asksForCard)) {
    const card = task.passages.find(({ id }) => id === choices[task.id]) ?? task.passages[0];
    if (card === undefined) continue;
    choices[task.id] = card.id;
    const picked = new Set((options[task.id] ?? []).filter((index) => index >= 0 && index < card.points.length));
    for (let i = 0; i < card.points.length && picked.size < 3; i++) picked.add(i);
    options[task.id] = [...picked].slice(0, 3).sort((a, b) => a - b);
  }
  return { ...saved, choices, options };
}

export function prepElapsed(paper: CheckPaper, saved: ExamPaperSession, now: number): number {
  if (saved.prepStartedAtMs === undefined) return 0;
  return Math.min(paper.prepSeconds * 1000, Math.max(saved.prepElapsedMs ?? 0, now - saved.prepStartedAtMs));
}

/** The same anchor and high-water mark survive remounts, time away, and backwards clock changes. */
export function tickExamPaper(paper: CheckPaper, saved: ExamPaperSession, now: number): ExamPaperSession {
  if (saved.finishedAtMs !== undefined) return saved;
  let current = saved;
  if (current.startedAtMs === undefined && current.prepStartedAtMs !== undefined) {
    const elapsed = prepElapsed(paper, current, now);
    if (elapsed !== current.prepElapsedMs) current = { ...current, prepElapsedMs: elapsed };
    if (elapsed >= paper.prepSeconds * 1000) {
      current = { ...fillTalkChoices(paper, current), startedAtMs: saved.prepStartedAtMs === undefined ? now :
        saved.prepStartedAtMs + paper.prepSeconds * 1000 };
    }
  }
  if (current.startedAtMs === undefined) return current;
  const elapsedMs = Math.max(current.elapsedMs, now - current.startedAtMs);
  return elapsedMs === current.elapsedMs ? current : { ...current, elapsedMs };
}
