import { dartTrim, isList, isObject, own, type StoredObject } from './stored-json';

// Flutter check.dart wire records used by the progress file. M07 does not define
// assessment contracts. Keep only the progress-facing record shapes here.
export const CHECK_SKILLS = ['reading', 'listening', 'writing', 'speaking'] as const;
export type CheckSkill = (typeof CHECK_SKILLS)[number];
const CHECK_LEVELS = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1', 'c2'] as const;
export type CheckLevel = (typeof CHECK_LEVELS)[number];
export type ExamStage = Exclude<CheckLevel, 'belowA1'>;

export interface SkillCheckResult {
  readonly skill: CheckSkill;
  readonly points: number;
  readonly level: CheckLevel;
  readonly completedAtMs: number;
  readonly testId?: string;
}

export interface SkillCheckInProgress {
  readonly skill: CheckSkill;
  readonly testId: string;
  readonly taskIndex: number;
  readonly itemIndex: number;
  readonly answers: Readonly<Record<string, unknown>>;
  readonly elapsedSeconds: number;
  readonly startedAtMs: number;
  readonly updatedAtMs: number;
}

export interface StageExamPaperResult {
  readonly skill: CheckSkill;
  readonly points: number;
  readonly maxPoints: number;
}

export interface StageExamResult extends Readonly<Record<CheckSkill, StageExamPaperResult>> {
  readonly stage: ExamStage;
  readonly completedAtMs: number;
  readonly groupPassThreshold: number;
  readonly testId?: string;
}

function numeric(value: unknown, fallback = 0): number {
  const number = value ?? fallback;
  if (typeof number !== 'number' || !Number.isFinite(number))
    throw new TypeError('Expected a finite number.');
  return number;
}

function nonNegativeInteger(value: unknown): number {
  const number = Math.trunc(numeric(value));
  if (number < 0) throw new RangeError('Expected a non-negative integer.');
  return number;
}

function testIdField(record: StoredObject): { testId?: string } {
  const testId = record['testId'];
  if (testId == null) return {};
  if (typeof testId !== 'string') throw new TypeError('Expected a string test ID.');
  return { testId };
}

function decode<T>(value: unknown, read: (record: StoredObject) => T | null): T | null {
  if (!isObject(value)) return null;
  try {
    return read(value);
  } catch {
    return null;
  }
}

export function decodeSkillResult(skill: CheckSkill, value: unknown): SkillCheckResult | null {
  return decode(value, (record) => {
    const level = CHECK_LEVELS.find((item) => item === record['level']);
    if (record['skill'] !== skill || level === undefined) return null;
    const points = numeric(record['points']);
    const completedAtMs = Math.trunc(numeric(record['completedAtMs']));
    return points >= 0 && points <= 250
      ? { skill, points, level, completedAtMs, ...testIdField(record) }
      : null;
  });
}

export function decodeCheckpoint(skill: CheckSkill, value: unknown): SkillCheckInProgress | null {
  return decode(value, (record) => {
    const testId = record['testId'];
    const answers = record['answers'] ?? {};
    if (record['skill'] !== skill || typeof testId !== 'string' || !isObject(answers)) return null;
    return {
      skill,
      testId,
      taskIndex: nonNegativeInteger(record['taskIndex']),
      itemIndex: nonNegativeInteger(record['itemIndex']),
      answers,
      elapsedSeconds: nonNegativeInteger(record['elapsedSeconds']),
      startedAtMs: Math.trunc(numeric(record['startedAtMs'])),
      updatedAtMs: Math.trunc(numeric(record['updatedAtMs'])),
    };
  });
}

function decodePaper(skill: CheckSkill, value: unknown): StageExamPaperResult {
  if (!isObject(value) || value['skill'] !== skill) throw new TypeError('Invalid exam paper.');
  const maxPoints = Math.trunc(numeric(value['maxPoints'], 25));
  const points = numeric(value['points']);
  if (maxPoints <= 0 || points < 0 || points > maxPoints)
    throw new RangeError('Invalid exam score.');
  return { skill, points, maxPoints };
}

export function decodeStageExam(value: unknown): StageExamResult | null {
  return decode(value, (record) => {
    const stage = CHECK_LEVELS.find(
      (item): item is ExamStage => item !== 'belowA1' && item === record['stage'],
    );
    if (stage === undefined) return null;
    const reading = decodePaper('reading', record['reading']);
    const writing = decodePaper('writing', record['writing']);
    const listening = decodePaper('listening', record['listening']);
    const speaking = decodePaper('speaking', record['speaking']);
    const groupPassThreshold = Math.trunc(numeric(record['groupPassThreshold'], 30));
    if (
      groupPassThreshold < 0 ||
      groupPassThreshold >
        Math.min(reading.maxPoints + writing.maxPoints, listening.maxPoints + speaking.maxPoints)
    )
      return null;
    return {
      stage,
      reading,
      writing,
      listening,
      speaking,
      completedAtMs: Math.trunc(numeric(record['completedAtMs'])),
      groupPassThreshold,
      ...testIdField(record),
    };
  });
}

export function examPassed(result: StageExamResult): boolean {
  return (
    result.reading.points + result.writing.points >= result.groupPassThreshold &&
    result.listening.points + result.speaking.points >= result.groupPassThreshold
  );
}

export function checkLevelRank(level: CheckLevel): number {
  return CHECK_LEVELS.indexOf(level);
}

export function nextStageAfter(level: CheckLevel): ExamStage {
  const next = CHECK_LEVELS[Math.min(checkLevelRank(level) + 1, CHECK_LEVELS.length - 1)];
  return next === undefined || next === 'belowA1' ? 'a1' : next;
}

export function stageExamEntries(checks: unknown): readonly unknown[] {
  const value = own(checks, 'stageExams');
  return isList(value) ? value : [];
}

/** Visibility requires evidence of a stored attempt, including an explicit zero score. */
export function hasSavedChecks(checks: unknown): boolean {
  const skills = own(checks, 'skills');
  const inProgress = own(checks, 'inProgress');
  for (const skill of CHECK_SKILLS) {
    const result = own(skills, skill);
    if (
      isObject(result) &&
      typeof result['points'] === 'number' &&
      typeof result['completedAtMs'] === 'number' &&
      decodeSkillResult(skill, result) !== null
    )
      return true;

    const checkpoint = own(inProgress, skill);
    if (
      isObject(checkpoint) &&
      typeof checkpoint['taskIndex'] === 'number' &&
      typeof checkpoint['startedAtMs'] === 'number' &&
      typeof checkpoint['updatedAtMs'] === 'number'
    ) {
      const decoded = decodeCheckpoint(skill, checkpoint);
      if (decoded !== null && dartTrim(decoded.testId) !== '') return true;
    }
  }

  return stageExamEntries(checks).some(
    (entry) =>
      isObject(entry) &&
      typeof entry['completedAtMs'] === 'number' &&
      CHECK_SKILLS.every((skill) => typeof own(entry[skill], 'points') === 'number') &&
      decodeStageExam(entry) !== null,
  );
}
