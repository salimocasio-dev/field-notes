import type { Language } from '@coqui/contracts';
import type { StageExamResult } from '@coqui/progress';
import { paperFor, scoredItems, string, type CheckItem, type CheckPaper, type CheckPassage, type CheckTask, type StageExamTest } from './models.ts';
import { asksForCard, clamp01, copiedPrompt, countCheckWords, normalizedWords, overlapRatio, referenceKeywords } from './open-scoring.ts';
import { objectivePoints } from './objective.ts';
import { examPaper, type ExamPaperSession, type ExamSession } from './exam-session.ts';

/** Points a group of two papers needs to pass the stage exam. */
export const examPassLine = 30;

export function examPassed(result: StageExamResult): boolean {
  return result.reading.points + result.writing.points >= result.groupPassThreshold &&
    result.listening.points + result.speaking.points >= result.groupPassThreshold;
}

export function examLexicon(test: StageExamTest, language: Language): ReadonlySet<string> {
  const words = new Set<string>();
  const add = (...texts: readonly (string | undefined)[]) => {
    for (const text of texts) for (const word of normalizedWords(text ?? '', language)) words.add(word);
  };
  for (const paper of test.papers) {
    for (const task of paper.tasks) {
      add(task.title, task.instructions);
      for (const passage of task.passages) add(passage.title, passage.text, ...passage.points);
      for (const option of task.sharedOptions) add(option.text);
      for (const item of task.items) {
        add(item.prompt, ...item.options.map(({ text }) => text),
          ...item.answerKey.requiredPoints, ...item.answerKey.sampleAnswers);
      }
    }
  }
  return words;
}

export function isExamFormField(item: CheckItem): boolean {
  return item.answerKey.requiredPoints.length === 0 &&
    item.answerKey.maxWords !== undefined && item.answerKey.maxWords <= 5;
}

export function examShownPassage(
  paper: CheckPaper, task: CheckTask, item: CheckItem, choices: Readonly<Record<string, string>>,
): CheckPassage | undefined {
  if (item.passageId !== undefined) return task.passages.find(({ id }) => id === item.passageId);
  const chosen = task.passages.find(({ id }) => id === choices[task.id]);
  if (chosen !== undefined) return chosen;
  if (task.passages.length === 0 || (task.choosePromptCount ?? 0) > 0) return undefined;
  for (const other of paper.tasks) {
    if (!asksForCard(other) || other.passages.length !== task.passages.length) continue;
    const index = other.passages.findIndex(({ id }) => id === choices[other.id]);
    if (index >= 0) return task.passages[index];
  }
  return task.passages[0];
}

function medianWordCount(samples: readonly string[]): number {
  const counts = samples.map(countCheckWords).sort((a, b) => a - b);
  const mid = Math.floor(counts.length / 2);
  const upper = counts[mid] ?? 0;
  return counts.length % 2 === 1 ? upper : Math.round(((counts[mid - 1] ?? 0) + upper) / 2);
}

export function scoreExamAnswer(
  item: CheckItem, text: string, lexicon: ReadonlySet<string>, language: Language, copySources: readonly string[] = [],
): number {
  const key = item.answerKey;
  const count = countCheckWords(text);
  if (count === 0) return 0;
  if (isExamFormField(item)) {
    if (count < (key.minWords ?? 1)) return 0;
    return count <= (key.maxWords ?? 5) ? 1 : 0.5;
  }
  const words = normalizedWords(text, language);
  if (words.length === 0) return 0;
  const unique = new Set(words);
  const minimum = key.minWords ?? (key.sampleAnswers.length === 0 ? 12 : Math.max(5, Math.round(0.6 * medianWordCount(key.sampleAnswers))));
  const length = clamp01(words.length / minimum);
  const variety = clamp01(unique.size / Math.max(3, 0.6 * minimum));
  const reference = referenceKeywords([...key.sampleAnswers, ...key.requiredPoints], language);
  const relevance = overlapRatio(unique, reference, 3);
  const lexical = words.filter((word) => !/^\d+$/u.test(word));
  const share = lexical.length === 0 ? 0 : lexical.filter((word) => lexicon.has(word)).length / lexical.length;
  const languageScore = clamp01((share - 0.20) / 0.30);
  const diversity = clamp01(unique.size / words.length / 0.35);
  const score = (0.50 * length + 0.25 * variety + 0.25 * relevance * length) * languageScore * diversity;
  return copiedPrompt(text, copySources.join(' '), count, words, language) ? Math.min(score, 0.05) : score;
}

function examOpenPoints(paper: CheckPaper, session: ExamPaperSession, lexicon: ReadonlySet<string>, language: Language): number {
  let weight = 0;
  let earned = 0;
  for (const task of paper.tasks) {
    for (const item of scoredItems(task)) {
      const shown = examShownPassage(paper, task, item, session.choices);
      const sources = [item.prompt, task.instructions, shown?.title ?? '', shown?.text ?? '', ...shown?.points ?? []];
      weight += item.points;
      earned += item.points * scoreExamAnswer(item, string(session.answers[item.id]), lexicon, language, sources);
    }
  }
  return weight === 0 ? 0 : Math.round(clamp01(earned / weight) * paper.maxPoints);
}

export function buildStageExamResult(test: StageExamTest, session: ExamSession, language: Language, completedAtMs: number): StageExamResult {
  const lexicon = examLexicon(test, language);
  const result = (skill: CheckPaper['skill']) => {
    const paper = paperFor(test, skill);
    const saved = examPaper(session, skill);
    const points = skill === 'reading' || skill === 'listening' ? objectivePoints(paper, saved.answers) :
      examOpenPoints(paper, saved, lexicon, language);
    return { skill, points, maxPoints: paper.maxPoints };
  };
  return {
    stage: test.stage, testId: test.id, completedAtMs, groupPassThreshold: examPassLine,
    reading: result('reading'), listening: result('listening'),
    writing: result('writing'), speaking: result('speaking'),
  };
}
