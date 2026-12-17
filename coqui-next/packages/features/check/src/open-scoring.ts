import { normalizeForLanguage, type Language } from '@coqui/contracts';
import {
  mapNumbers, mapStrings, scoredItems, string,
  type Answers, type CheckItem, type CheckOption, type CheckPaper, type CheckPassage, type CheckTask,
} from './models.ts';
import { confidencesKey, speakingChoicesKey, writingChoicesKey } from './objective.ts';

export const clamp01 = (value: number): number => Math.max(0, Math.min(1, value));

export function countCheckWords(text: string): number {
  return text.trim().split(/\s+/u).filter((chunk) => /[\p{L}\p{N}]/u.test(chunk)).length;
}

function normalize(text: string, language: Language): string {
  return language.script === 'Latn' || language.script === 'Arab'
    ? normalizeForLanguage(language, text).trim()
    : text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

export function normalizedWords(text: string, language: Language): string[] {
  const normalized = normalize(text, language);
  return normalized === '' ? [] : normalized.split(/\s+/u);
}

function plausible(word: string, { script }: Language): boolean {
  if (word === '' || word.length > 24 || /^\d+$/u.test(word) || /(.)\1{3,}/u.test(word)) return false;
  return script !== 'Latn' || word.length < 4 || (/[aeiouy]/u.test(word) && !/[bcdfghjklmnpqrstvwxz]{5,}/u.test(word));
}

function analyze(text: string, count: number, language: Language) {
  const tokens = normalizedWords(text, language);
  const valid = tokens.filter((word) => plausible(word, language));
  const unique = new Set(valid);
  return {
    tokens, unique,
    long: [...unique].filter((word) => word.length >= 5).length,
    diversity: clamp01(unique.size / count / 0.35),
    plausibility: tokens.length === 0 ? 0 : clamp01(valid.length / tokens.length / 0.70) ** 2,
  };
}

export function referenceKeywords(texts: readonly (string | undefined)[], language: Language): Set<string> {
  return new Set(texts.flatMap((text) => text === undefined ? [] : normalizedWords(text, language)).filter((word) => word.length >= 4));
}

export function overlapRatio(words: ReadonlySet<string>, reference: ReadonlySet<string>, limit: number): number {
  if (reference.size === 0) return 1;
  return clamp01([...words].filter((word) => reference.has(word)).length / Math.min(limit, reference.size));
}

function matchesTrigrams(prompt: readonly string[], response: readonly string[]): boolean {
  if (prompt.length < 3 || response.length < 3) return false;
  const groups = new Set(prompt.slice(2).map((_, i) => prompt.slice(i, i + 3).join(' ')));
  const covered = new Set<number>();
  for (let i = 0; i <= response.length - 3; i++) {
    if (groups.has(response.slice(i, i + 3).join(' '))) {
      covered.add(i);
      covered.add(i + 1);
      covered.add(i + 2);
    }
  }
  return covered.size / response.length >= 0.85;
}

export function copiedPrompt(text: string, source: string | undefined, count: number, tokens: readonly string[], language: Language): boolean {
  if (source === undefined || count < 6) return false;
  const prompt = normalize(source, language);
  const response = normalize(text, language);
  return prompt !== '' && response !== '' &&
    (prompt.includes(response) || matchesTrigrams(normalizedWords(source, language), tokens));
}

export function asksForCard(task: CheckTask): boolean {
  return (task.choosePromptCount ?? 0) > 0 && task.passages.length > 1;
}

export function selectedCard(task: CheckTask, choices: Readonly<Record<string, string>>): CheckPassage | undefined {
  return task.passages.find(({ id }) => id === choices[task.id]) ??
    (task.choosePromptCount === undefined ? task.passages[0] : undefined);
}

export function scoreWritingTask(task: CheckTask, text: string, language: Language, selected?: CheckPassage): number {
  const count = countCheckWords(text);
  if (count === 0) return 0;
  const words = analyze(text, count, language);
  const passages = selected === undefined ? task.passages.slice(0, asksForCard(task) ? undefined : 1) : [selected];
  if ([task.instructions, ...passages.map(({ text }) => text)].some(
    (source) => copiedPrompt(text, source, count, words.tokens, language),
  )) return 0.05;

  const item = scoredItems(task)[0];
  const min = item?.answerKey.minWords ?? (task.number === 1 ? 100 : 250);
  const length = clamp01(count / Math.max(1, min));
  const breadth = clamp01(words.unique.size / Math.max(12, Math.round(min * 0.55)));
  const long = clamp01(words.long / Math.max(5, Math.round(min * 0.22)));
  const vocab = 0.65 * breadth + 0.35 * long;
  const sentences = text.split(/[.!?¡¿؟\n]+/u).filter((segment) => countCheckWords(segment) >= 2).length;
  const structure = Math.min(clamp01(sentences / Math.max(2, Math.round(min / 18))),
    count >= 25 && sentences <= 1 ? 0.35 : 1);
  const references = referenceKeywords([
    ...item?.answerKey.requiredPoints ?? [], ...item?.answerKey.sampleAnswers ?? [],
    ...passages.flatMap(({ title, text: passageText }) => [title, passageText]), task.instructions,
  ], language);
  const relevance = overlapRatio(words.unique, references, 4);
  const raw = 0.35 * length + 0.25 * vocab + 0.15 * structure + 0.25 * relevance;
  return Math.min(words.unique.size < 3 ? 0.05 : 1, clamp01(raw * words.diversity * words.plausibility));
}

function speakingEcho(source: string, tokens: readonly string[], count: number, language: Language): boolean {
  if (tokens.length === 0) return false;
  const sourceTokens = normalizedWords(source, language);
  const prompt = sourceTokens.join(' ');
  const response = tokens.join(' ');
  return prompt === response || (count >= 6 && tokens.length >= 6 &&
    (` ${prompt} `.includes(` ${response} `) || matchesTrigrams(sourceTokens, tokens)));
}

const speakingMinimums = { belowA1: 12, a1: 8, a2: 16, b1: 24, b2: 30, c1: 40, c2: 40 };

export function scoreSpeakingItem(
  task: CheckTask, item: CheckItem, text: string, language: Language,
  confidence?: number, selectedPassage?: CheckPassage, selectedOption?: CheckOption,
): number {
  const count = countCheckWords(text);
  if (count === 0) return 0;
  const words = analyze(text, count, language);
  const passage = selectedPassage ?? (item.passageId === undefined ? task.passages[0] :
    task.passages.find(({ id }) => id === item.passageId));
  const options = selectedOption === undefined ? item.options : [selectedOption];
  const title = passage?.title ?? '';
  const body = passage?.text ?? '';
  const choice = (task.choosePromptCount ?? 0) > 0;
  const sources = [item.prompt, task.instructions, body, ...(choice ? [title, `${title} ${body}`] : []),
    ...options.map((option) => option.text ?? option.label ?? '')];
  if (sources.some((source) => speakingEcho(source, words.tokens, count, language))) return 0.05;

  const min = item.answerKey.minWords ?? speakingMinimums[task.targetLevel ?? 'belowA1'];
  const length = clamp01(count / Math.max(1, min));
  const breadth = clamp01(words.unique.size / Math.max(4, Math.round(min * 0.65)));
  const long = clamp01(words.long / Math.max(2, Math.round(min * 0.25)));
  const vocab = 0.70 * breadth + 0.30 * long;
  const references = referenceKeywords([
    ...item.answerKey.requiredPoints, ...item.answerKey.sampleAnswers, item.prompt,
    passage?.title, passage?.text, task.instructions,
  ], language);
  const relevance = overlapRatio(words.unique, references, 4);
  const effectiveConfidence = confidence !== undefined && Number.isFinite(confidence) ? clamp01(confidence) : 0.65;
  const clarity = 0.5 * effectiveConfidence + 0.5 * relevance;
  const raw = 0.45 * length + 0.35 * vocab + 0.20 * clarity;
  return Math.min(words.unique.size < 2 && count >= 3 ? 0.10 : 1, clamp01(raw * words.diversity * words.plausibility));
}

export function scoreSpeakingTask(task: CheckTask, answers: Answers, language: Language) {
  const items = scoredItems(task);
  if (items.length === 0) return { score: 0, shouldStopEarly: false };
  const choices = mapStrings(answers[speakingChoicesKey]);
  const confidences = mapNumbers(answers[confidencesKey]);
  const chosen = selectedCard(task, choices);
  const score = items.reduce((sum, item) => {
    const passage = task.passages.find(({ id }) => id === item.passageId) ?? chosen;
    const option = item.options.find(({ id }) => id === choices[item.id]);
    return sum + scoreSpeakingItem(task, item, string(answers[item.id]), language, confidences[item.id], passage, option);
  }, 0) / items.length;
  return { score, shouldStopEarly: score < 0.40 };
}

export function writingAnswerId(task: CheckTask): string {
  return scoredItems(task)[0]?.id ?? task.id;
}

export function levelOpenPoints(paper: CheckPaper, answers: Answers, language: Language, through: number): number {
  let weight = 0;
  let earned = 0;
  const writing = paper.skill === 'writing';
  const choices = mapStrings(answers[writingChoicesKey]);
  for (const [index, task] of paper.tasks.entries()) {
    const items = scoredItems(task);
    if (!writing && items.length === 0) continue;
    const taskWeight = items.reduce((total, item) => total + item.points, 0) || 1;
    weight += taskWeight;
    if (writing) {
      earned += taskWeight * scoreWritingTask(task, string(answers[writingAnswerId(task)]), language, selectedCard(task, choices));
    } else if (index <= through) {
      earned += taskWeight * scoreSpeakingTask(task, answers, language).score;
    }
  }
  return weight === 0 ? 0 : Math.round(clamp01(earned / weight) * paper.maxPoints);
}
