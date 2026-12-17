import type { CheckLevel, CheckSkill, ExamStage } from '@coqui/progress';

export const skills = ['reading', 'listening', 'writing', 'speaking'] as const;
export const levels = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1', 'c2'] as const;
const kinds = ['threeOptions', 'match', 'fillGap', 'optionBank', 'pictureOptions', 'writtenAnswer', 'spokenAnswer'] as const;
export type CheckTaskKind = (typeof kinds)[number];
export type Answers = Readonly<Record<string, unknown>>;

interface Stimulus {
  readonly id: string;
  readonly text?: string;
  readonly picture?: string;
  readonly clipId?: string;
}
export interface CheckOption extends Stimulus {
  readonly label?: string;
}
export interface CheckPassage extends Stimulus {
  readonly title?: string;
  readonly points: readonly string[];
}
export interface CheckAnswerKey {
  readonly correctOptionId?: string;
  readonly correctOptionIds: readonly string[];
  readonly minWords?: number;
  readonly maxWords?: number;
  readonly requiredPoints: readonly string[];
  readonly sampleAnswers: readonly string[];
}
export interface CheckItem extends Stimulus {
  readonly prompt: string;
  readonly isExample: boolean;
  readonly passageId?: string;
  readonly options: readonly CheckOption[];
  readonly selectCount: number;
  readonly answerKey: CheckAnswerKey;
  readonly points: number;
}
export interface CheckTask {
  readonly id: string;
  readonly number: number;
  readonly kind: CheckTaskKind;
  readonly targetLevel?: CheckLevel;
  readonly targetLevelMax?: CheckLevel;
  readonly title: string;
  readonly instructions: string;
  readonly passages: readonly CheckPassage[];
  readonly sharedOptions: readonly CheckOption[];
  readonly items: readonly CheckItem[];
  readonly clipId?: string;
  readonly maxPlays: number;
  readonly preReadSeconds?: number;
  readonly prepSeconds?: number;
  readonly responseSeconds?: number;
  readonly choosePromptCount?: number;
  readonly allowBackNavigation: boolean;
}
export interface CheckPaper {
  readonly id: string;
  readonly skill: CheckSkill;
  readonly timeLimitSeconds: number;
  readonly prepSeconds: number;
  readonly maxPoints: number;
  readonly requiresAudioCheck: boolean;
  readonly allowsTaskNavigation: boolean;
  readonly tasks: readonly CheckTask[];
}
interface TestFields {
  readonly id: string;
  readonly languageCode: string;
  readonly papers: readonly CheckPaper[];
}
export type CheckTest = TestFields & (
  | { readonly kind: 'levelCheck' }
  | { readonly kind: 'stageExam'; readonly stage: ExamStage }
);
export type LevelCheckTest = Extract<CheckTest, { kind: 'levelCheck' }>;
export type StageExamTest = Extract<CheckTest, { kind: 'stageExam' }>;

export function fields(value: unknown): Answers {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? Object.fromEntries(Object.entries(value)) : {};
}
export function string(value: unknown): string {
  return typeof value === 'string' ? value : '';
}
export function number(value: unknown, fallback = 0): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}
export function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((entry): entry is string => typeof entry === 'string') : [];
}
export function mapStrings(value: unknown): Readonly<Record<string, string>> {
  return Object.fromEntries(Object.entries(fields(value)).filter(
    (entry): entry is [string, string] => typeof entry[1] === 'string',
  ));
}
export function mapNumbers(value: unknown): Readonly<Record<string, number>> {
  return Object.fromEntries(Object.entries(fields(value)).filter(
    (entry): entry is [string, number] => typeof entry[1] === 'number' && Number.isFinite(entry[1]),
  ));
}

function required(value: unknown): string {
  if (typeof value !== 'string' || value.trim() === '') throw new TypeError('Missing check text or ID.');
  return value;
}
function integer(value: unknown, min: number, fallback?: number): number {
  const candidate = value ?? fallback;
  if (typeof candidate !== 'number' || !Number.isSafeInteger(candidate) || candidate < min) {
    throw new TypeError('Invalid check duration or count.');
  }
  return candidate;
}
function optionalTexts<K extends string>(row: Answers, keys: readonly K[]): Partial<Record<K, string>> {
  const result: Partial<Record<K, string>> = {};
  for (const key of keys) if (row[key] != null) result[key] = required(row[key]);
  return result;
}
function optionalInts<K extends string>(row: Answers, keys: readonly K[]): Partial<Record<K, number>> {
  const result: Partial<Record<K, number>> = {};
  for (const key of keys) if (row[key] != null) result[key] = integer(row[key], 0);
  return result;
}
function readList<T>(value: unknown, read: (row: Answers) => T): T[] {
  if (value == null) return [];
  if (!Array.isArray(value)) throw new TypeError('Expected check list.');
  return value.map((row: unknown) => read(fields(row)));
}
function unique(rows: readonly { id: string }[]): void {
  if (new Set(rows.map(({ id }) => id)).size !== rows.length) throw new TypeError('Duplicate check ID.');
}
function option(row: Answers): CheckOption {
  return { id: required(row['id']), ...optionalTexts(row, ['text', 'label', 'picture', 'clipId']) };
}
function passage(row: Answers): CheckPassage {
  return { id: required(row['id']), ...optionalTexts(row, ['text', 'title', 'picture', 'clipId']), points: strings(row['points']) };
}
function item(row: Answers): CheckItem {
  const key = fields(row['answerKey']);
  const answerKey: CheckAnswerKey = {
    ...optionalTexts(key, ['correctOptionId']),
    ...optionalInts(key, ['minWords', 'maxWords']),
    correctOptionIds: strings(key['correctOptionIds']),
    requiredPoints: strings(key['requiredPoints']),
    sampleAnswers: strings(key['sampleAnswers']),
  };
  const isExample = row['isExample'] === true;
  const points = number(row['points'], isExample ? 0 : 1);
  if (points < 0 || (isExample && points !== 0) ||
      (answerKey.minWords ?? 0) > (answerKey.maxWords ?? Infinity) ||
      new Set(answerKey.correctOptionIds).size !== answerKey.correctOptionIds.length) {
    throw new TypeError('Invalid check answer key or points.');
  }
  return {
    id: required(row['id']), prompt: required(row['prompt']), isExample, points, answerKey,
    selectCount: integer(row['selectCount'], 0, 1),
    options: readList(row['options'], option),
    ...optionalTexts(row, ['picture', 'passageId', 'clipId']),
  };
}
function task(row: Answers): CheckTask {
  const kind = kinds.find((value) => value === row['kind']);
  if (kind === undefined) throw new TypeError('Unknown check task kind.');
  const targetLevel = levels.find((value) => value === row['targetLevel']);
  const targetLevelMax = levels.find((value) => value === row['targetLevelMax']);
  const items = readList(row['items'], item);
  const passages = readList(row['passages'], passage);
  const sharedOptions = readList(row['sharedOptions'], option);
  unique(items);
  unique(passages);
  unique(sharedOptions);
  if (!items.some((entry) => !entry.isExample)) throw new TypeError('Empty check task.');
  for (const question of items) {
    unique(question.options);
    if (question.passageId !== undefined && !passages.some(({ id }) => id === question.passageId)) {
      throw new TypeError('Unknown check passage.');
    }
    if (kind === 'writtenAnswer' || kind === 'spokenAnswer') continue;
    const { correctOptionId, correctOptionIds } = question.answerKey;
    const ids = correctOptionId === undefined ? correctOptionIds : [correctOptionId, ...correctOptionIds];
    const options = question.options.length > 0 ? question.options : sharedOptions;
    if (ids.length === 0 || question.selectCount < 1 || ids.some((id) => !options.some((entry) => entry.id === id))) {
      throw new TypeError('Unknown check answer.');
    }
  }
  return {
    id: required(row['id']), number: integer(row['number'], 1), kind,
    title: required(row['title']), instructions: required(row['instructions']), passages, items, sharedOptions,
    allowBackNavigation: row['allowBackNavigation'] === true, maxPlays: integer(row['maxPlays'], 0, 0),
    ...optionalTexts(row, ['clipId']),
    ...optionalInts(row, ['choosePromptCount', 'preReadSeconds', 'prepSeconds', 'responseSeconds']),
    ...(targetLevel === undefined ? {} : { targetLevel }),
    ...(targetLevelMax === undefined ? {} : { targetLevelMax }),
  };
}
function paper(row: Answers): CheckPaper {
  const skill = skills.find((value) => value === row['skill']);
  if (skill === undefined) throw new TypeError('Unknown check skill.');
  const tasks = readList(row['tasks'], task);
  const expectedOpen = skill === 'writing' ? 'writtenAnswer' : skill === 'speaking' ? 'spokenAnswer' : null;
  if (tasks.length === 0 || tasks.some(({ kind }) =>
    expectedOpen === null ? kind === 'writtenAnswer' || kind === 'spokenAnswer' : kind !== expectedOpen,
  )) throw new TypeError('Invalid check paper tasks.');
  unique(tasks);
  unique(tasks.flatMap(({ items }) => items));
  return {
    id: required(row['id']), skill, tasks, timeLimitSeconds: integer(row['timeLimitSeconds'], 1),
    prepSeconds: integer(row['prepSeconds'], 0, 0), maxPoints: integer(row['maxPoints'], 1),
    requiresAudioCheck: row['requiresAudioCheck'] === true, allowsTaskNavigation: row['allowsTaskNavigation'] === true,
  };
}

/** Accepts the Flutter JSON shape and supplies the same defaults to the runners. */
export function parseCheckTest(value: unknown): CheckTest {
  const row = fields(value);
  const papers = readList(row['papers'], paper);
  if (papers.length !== skills.length || skills.some((skill) => !papers.some((entry) => entry.skill === skill))) {
    throw new TypeError('Check requires all four papers.');
  }
  const base = { id: required(row['id']), languageCode: required(row['languageCode']), papers };
  if (row['kind'] === 'levelCheck' && papers.every(({ maxPoints }) => maxPoints === 250)) {
    return { ...base, kind: 'levelCheck' };
  }
  const stage = levels.find((entry): entry is ExamStage => entry !== 'belowA1' && entry === row['stage']);
  if (row['kind'] === 'stageExam' && stage !== undefined && papers.every(({ maxPoints }) => maxPoints === 25)) {
    if (stage === 'a1' && skills.some((skill, i) => papers.find((entry) => entry.skill === skill)?.tasks.length !== [4, 4, 2, 3][i])) {
      throw new TypeError('Incorrect DELE A1 task counts.');
    }
    return { ...base, kind: 'stageExam', stage };
  }
  throw new TypeError('Invalid check format.');
}

export function scoredItems(task: CheckTask): readonly CheckItem[] {
  return task.items.filter((item) => !item.isExample);
}

export function paperFor(test: CheckTest, skill: CheckSkill): CheckPaper {
  const paper = test.papers.find((entry) => entry.skill === skill);
  if (paper === undefined) throw new TypeError('Missing check paper.');
  return paper;
}

export function levelRank(level: CheckLevel): number {
  return levels.indexOf(level);
}
