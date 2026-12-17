import { Mulberry32 } from '@coqui/contracts';
import type { Rng } from '@coqui/contracts';
import type { CheckSkill, CheckLevel, SkillCheckResult } from '@coqui/progress';
import { levels, scoredItems, strings, type Answers, type CheckItem, type CheckOption, type CheckPaper, type CheckTask } from './models.ts';

export const seedKey = '_check_seed';
export const playsKey = '_check_audio_plays';
export const writingChoicesKey = '_check_writing_choices';
export const speakingChoicesKey = '_check_speaking_choices';
export const confidencesKey = '_check_speaking_confidences';
export const stepKey = '_check_speaking_step';

export function checkSeed(rng: Rng): number {
  return (Math.floor(rng.next() * 0x7fffffff) & 0x7fffffff) || 1;
}

// check_engine.dart: _stableHash32, orderedOptionsForTask
function stableHash(value: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < value.length; i++) hash = Math.imul(hash ^ value.charCodeAt(i), 0x01000193);
  return hash >>> 0;
}

function shuffle<T>(items: readonly T[], rng: Rng): T[] {
  const result = [...items];
  for (let i = result.length - 1; i > 0; i--) {
    const j = Math.floor(rng.next() * (i + 1));
    const end = result[i];
    const draw = result[j];
    if (end === undefined || draw === undefined) throw new RangeError('Invalid shuffle index.');
    result[i] = draw;
    result[j] = end;
  }
  return result;
}

export function optionsFor(task: CheckTask, item: CheckItem): readonly CheckOption[] {
  return item.options.length > 0 ? item.options : task.sharedOptions;
}

export function orderedOptionsForTask(task: CheckTask, seed: number): ReadonlyMap<string, readonly CheckOption[]> {
  const result = new Map(task.items.map((item) => [item.id, optionsFor(task, item)]));
  if (task.kind !== 'threeOptions' && task.kind !== 'pictureOptions' && task.kind !== 'fillGap') return result;
  const groups = new Map<number, { item: CheckItem; correct: CheckOption }[]>();
  for (const item of scoredItems(task)) {
    const correct = item.options.find(({ id }) => id === item.answerKey.correctOptionId);
    if (item.options.length < 2 || correct === undefined || item.answerKey.correctOptionIds.length > 0) continue;
    const count = item.options.length;
    const group = groups.get(count) ?? [];
    group.push({ item, correct });
    groups.set(count, group);
  }
  const rng = new Mulberry32(seed ^ stableHash(task.id));
  for (const [count, group] of groups) {
    const positions = Array.from({ length: count }, (_, i) => i);
    const fullCount = group.length - group.length % count;
    const slots = Array.from({ length: fullCount }, (_, i) => i % count);
    if (fullCount < group.length) slots.push(...shuffle(positions, rng).slice(0, group.length - fullCount));
    const targets = shuffle(slots, rng);
    for (const [index, { item, correct }] of group.entries()) {
      const distractors = shuffle(item.options.filter(({ id }) => id !== correct.id), rng);
      distractors.splice(targets[index] ?? 0, 0, correct);
      result.set(item.id, distractors);
    }
  }
  return result;
}

export function requiredSelections(item: CheckItem): number {
  return item.answerKey.correctOptionIds.length || 1;
}

export function itemQuestionCount(item: CheckItem): number {
  return item.isExample ? 0 : requiredSelections(item);
}

export function itemCorrectCount(item: CheckItem, raw: unknown): number {
  if (item.isExample) return 0;
  const { correctOptionId, correctOptionIds } = item.answerKey;
  if (correctOptionIds.length === 0) return typeof raw === 'string' && raw === correctOptionId ? 1 : 0;
  const selected = new Set(strings(raw));
  return selected.size > correctOptionIds.length ? 0 : correctOptionIds.filter((id) => selected.has(id)).length;
}

export function scoreTask(task: CheckTask, answers: Answers) {
  let total = 0;
  let correct = 0;
  for (const item of task.items) {
    total += itemQuestionCount(item);
    correct += itemCorrectCount(item, answers[item.id]);
  }
  return { total, correct, shouldStopEarly: total > 0 && correct * 2 < total };
}

export function paperQuestionCount(paper: CheckPaper): number {
  return paper.tasks.reduce((sum, task) => sum + task.items.reduce((count, item) => count + itemQuestionCount(item), 0), 0);
}

export function countTaskAnswered(task: CheckTask, answers: Answers): number {
  const items = scoredItems(task);
  const first = items[0];
  if (items.length === 1 && first !== undefined && first.answerKey.correctOptionIds.length > 0) {
    return new Set(strings(answers[first.id])).size;
  }
  return items.filter((item) => {
    const raw = answers[item.id];
    return item.answerKey.correctOptionIds.length > 0 ? strings(raw).length > 0 : typeof raw === 'string' && raw !== '';
  }).length;
}

export function objectivePoints(paper: CheckPaper, answers: Answers, through = paper.tasks.length - 1): number {
  const total = paperQuestionCount(paper);
  const correct = paper.tasks.slice(0, Math.max(0, through + 1)).reduce((sum, task) => sum + scoreTask(task, answers).correct, 0);
  return total === 0 ? 0 : Math.round(correct * paper.maxPoints / total);
}

const thresholds: Readonly<Record<CheckSkill, readonly number[]>> = {
  reading: [33, 66, 118, 178, 217],
  listening: [33, 66, 112, 164, 211],
  writing: [34, 69, 104, 167, 215],
  speaking: [40, 76, 125, 176, 215],
};

export function sieleLevelForPoints(skill: CheckSkill, points: number): CheckLevel {
  if (!Number.isFinite(points) || points < 0 || points > 250) throw new RangeError('SIELE points must be between 0 and 250.');
  return levels[thresholds[skill].filter((threshold) => points >= threshold).length] ?? 'c1';
}

export function sieleResult(skill: CheckSkill, points: number, completedAtMs: number, testId: string): SkillCheckResult {
  return { skill, points, completedAtMs, testId, level: sieleLevelForPoints(skill, points) };
}
