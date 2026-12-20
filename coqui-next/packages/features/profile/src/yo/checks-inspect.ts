import {
  a1Done,
  cefrLevel,
  levelCheckOf,
  supportsCheckCatalog,
  supportsLevelProgress,
  type CourseCatalog,
  type Language,
  type ProgressStore,
  type WordRecord,
} from "@coqui/contracts";

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function own(record: unknown, key: string): unknown {
  return isRecord(record) && Object.hasOwn(record, key) ? record[key] : undefined;
}

/** `if (x)`: false for null, undefined, false, 0, NaN and "". */
export function jsTruthy(value: unknown): boolean {
  if (value === null || value === undefined) return false;
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0 && !Number.isNaN(value);
  if (typeof value === "string") return value !== "";
  return true;
}

export const CHECK_SKILLS = ["reading", "listening", "writing", "speaking"] as const;
export type CheckSkill = (typeof CHECK_SKILLS)[number];

const CHECK_LEVELS = ["belowA1", "a1", "a2", "b1", "b2", "c1", "c2"] as const;
type CheckLevel = (typeof CHECK_LEVELS)[number];
type ExamStage = Exclude<CheckLevel, "belowA1">;

const CEFR_ORDER: readonly string[] = ["A1", "A2", "B1", "B2", "C1", "C2"];

export interface DecodedSkillCheckResult {
  readonly skill: CheckSkill;
  readonly points: number;
  readonly level: CheckLevel;
  readonly completedAtMs: number;
}

export interface DecodedSkillCheckInProgress {
  readonly skill: CheckSkill;
  readonly testId: string;
  readonly taskIndex: number;
  readonly startedAtMs: number;
  readonly updatedAtMs: number;
}

export interface DecodedStageExamResult {
  readonly stage: ExamStage;
  readonly passed: boolean;
}

function isFiniteNumber(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function hasValidOptionalTestId(record: Record<string, unknown>): boolean {
  const testId = own(record, "testId");
  return testId === undefined || testId === null || typeof testId === "string";
}

function checkLevelRank(level: CheckLevel): number {
  return CHECK_LEVELS.indexOf(level);
}

function nextStageAfter(level: CheckLevel): ExamStage {
  const rank = checkLevelRank(level);
  const next = CHECK_LEVELS[Math.min(rank + 1, CHECK_LEVELS.length - 1)];
  return next === undefined || next === "belowA1" ? "a1" : next;
}

export function higherCefr(left: string, right: string): string {
  const rankLeft = CEFR_ORDER.indexOf(left.trim().toUpperCase());
  const rankRight = CEFR_ORDER.indexOf(right.trim().toUpperCase());
  if (rankLeft < 0 && rankRight < 0) return left;
  if (rankLeft < 0) return right;
  if (rankRight < 0) return left;
  return rankRight > rankLeft ? right : left;
}

export function decodeSkillCheckResult(
  skill: CheckSkill,
  value: unknown,
): DecodedSkillCheckResult | null {
  if (!isRecord(value)) return null;
  if (own(value, "skill") !== skill) return null;
  const rawLevel = own(value, "level");
  const level = CHECK_LEVELS.find((candidate) => candidate === rawLevel);
  if (level === undefined) return null;
  const points = own(value, "points");
  const completedAtMs = own(value, "completedAtMs");
  if (!isFiniteNumber(points) || points < 0 || points > 250) return null;
  if (!isFiniteNumber(completedAtMs)) return null;
  if (!hasValidOptionalTestId(value)) return null;
  return { skill, points, level, completedAtMs: Math.trunc(completedAtMs) };
}

export function decodeSkillCheckInProgress(
  skill: CheckSkill,
  value: unknown,
): DecodedSkillCheckInProgress | null {
  if (!isRecord(value)) return null;
  if (own(value, "skill") !== skill) return null;
  const testId = own(value, "testId");
  if (typeof testId !== "string") return null;
  const taskIndex = own(value, "taskIndex");
  const itemIndex = own(value, "itemIndex") ?? 0;
  const elapsedSeconds = own(value, "elapsedSeconds") ?? 0;
  const startedAtMs = own(value, "startedAtMs");
  const updatedAtMs = own(value, "updatedAtMs");
  if (!isFiniteNumber(taskIndex) || Math.trunc(taskIndex) < 0) return null;
  if (!isFiniteNumber(itemIndex) || Math.trunc(itemIndex) < 0) return null;
  if (!isFiniteNumber(elapsedSeconds) || Math.trunc(elapsedSeconds) < 0) return null;
  if (!isFiniteNumber(startedAtMs) || !isFiniteNumber(updatedAtMs)) return null;
  const answers = own(value, "answers") ?? {};
  if (!isRecord(answers)) return null;
  return {
    skill,
    testId,
    taskIndex: Math.trunc(taskIndex),
    startedAtMs: Math.trunc(startedAtMs),
    updatedAtMs: Math.trunc(updatedAtMs),
  };
}

function decodeExamPaper(
  skill: CheckSkill,
  value: unknown,
): { readonly points: number; readonly maxPoints: number } | null {
  if (!isRecord(value) || own(value, "skill") !== skill) return null;
  const rawMax = own(value, "maxPoints") ?? 25;
  const rawPoints = own(value, "points");
  if (!isFiniteNumber(rawMax) || !isFiniteNumber(rawPoints)) return null;
  const maxPoints = Math.trunc(rawMax);
  if (maxPoints <= 0 || rawPoints < 0 || rawPoints > maxPoints) return null;
  return { points: rawPoints, maxPoints };
}

export function decodeStageExamResult(value: unknown): DecodedStageExamResult | null {
  if (!isRecord(value)) return null;
  const rawStage = own(value, "stage");
  const stage = CHECK_LEVELS.find(
    (candidate): candidate is ExamStage => candidate !== "belowA1" && candidate === rawStage,
  );
  if (stage === undefined) return null;
  const completedAtMs = own(value, "completedAtMs");
  if (!isFiniteNumber(completedAtMs)) return null;
  if (!hasValidOptionalTestId(value)) return null;
  const reading = decodeExamPaper("reading", own(value, "reading"));
  const writing = decodeExamPaper("writing", own(value, "writing"));
  const listening = decodeExamPaper("listening", own(value, "listening"));
  const speaking = decodeExamPaper("speaking", own(value, "speaking"));
  if (!reading || !writing || !listening || !speaking) return null;
  const rawThreshold = own(value, "groupPassThreshold") ?? 30;
  if (!isFiniteNumber(rawThreshold)) return null;
  const threshold = Math.trunc(rawThreshold);
  const minGroupMax = Math.min(
    reading.maxPoints + writing.maxPoints,
    listening.maxPoints + speaking.maxPoints,
  );
  if (threshold < 0 || threshold > minGroupMax) return null;
  const passed =
    reading.points + writing.points >= threshold &&
    listening.points + speaking.points >= threshold;
  return { stage, passed };
}

export function skillCheckResultsFromRaw(
  checks: unknown,
): ReadonlyMap<CheckSkill, DecodedSkillCheckResult> {
  const results = new Map<CheckSkill, DecodedSkillCheckResult>();
  if (!isRecord(checks)) return results;
  const skills = own(checks, "skills");
  if (!isRecord(skills)) return results;
  for (const skill of CHECK_SKILLS) {
    const decoded = decodeSkillCheckResult(skill, own(skills, skill));
    if (decoded !== null) results.set(skill, decoded);
  }
  return results;
}

export function checkPlacementStageFromRaw(checks: unknown): string | null {
  const results = skillCheckResultsFromRaw(checks);
  if (results.size !== CHECK_SKILLS.length) return null;
  let lowest: CheckLevel = "c2";
  for (const { level } of results.values()) {
    if (checkLevelRank(level) < checkLevelRank(lowest)) lowest = level;
  }
  return nextStageAfter(lowest).toUpperCase();
}

export function hasInProgressCheckFromRaw(checks: unknown): boolean {
  if (!isRecord(checks)) return false;
  const inProgress = own(checks, "inProgress");
  if (!isRecord(inProgress)) return false;
  return CHECK_SKILLS.some((skill) => {
    const decoded = decodeSkillCheckInProgress(skill, own(inProgress, skill));
    return decoded !== null && decoded.testId.trim() !== "";
  });
}

export function passedStageExamNextLevelsFromRaw(checks: unknown): readonly string[] {
  if (!isRecord(checks)) return [];
  const entries = own(checks, "stageExams");
  if (!Array.isArray(entries)) return [];
  const levels: string[] = [];
  for (const entry of entries) {
    const decoded = decodeStageExamResult(entry);
    if (decoded !== null && decoded.passed) {
      levels.push(nextStageAfter(decoded.stage).toUpperCase());
    }
  }
  return levels;
}

export function hasSavedChecksFromRaw(checks: unknown): boolean {
  if (skillCheckResultsFromRaw(checks).size > 0) return true;
  if (hasInProgressCheckFromRaw(checks)) return true;
  if (!isRecord(checks)) return false;
  const entries = own(checks, "stageExams");
  if (!Array.isArray(entries)) return false;
  return entries.some((entry) => decodeStageExamResult(entry) !== null);
}

/**
 * Resolves the learner's effective CEFR level from `progress` (`override`,
 * authoritative `LevelProgressStore.cefrLevel` when supported, or fallback
 * `cefrLevel` / `a1Done` / strictly validated `checks` records).
 */
export function resolveEffectiveCefr(progress: ProgressStore, override?: string): string {
  if (override !== undefined && override !== "") return override;
  if (supportsLevelProgress(progress)) return progress.cefrLevel;
  let level = cefrLevel(progress);
  if (a1Done(progress)) level = higherCefr(level, "A2");
  const checks = progress.raw["checks"];
  const placement = checkPlacementStageFromRaw(checks);
  if (placement !== null) level = higherCefr(level, placement);
  for (const stageNext of passedStageExamNextLevelsFromRaw(checks)) {
    level = higherCefr(level, stageNext);
  }
  return level;
}

/**
 * Whether `word` has progressed past initial exposure (`etapa > 0` on any skill),
 * matching Palabras and Biblioteca.
 */
export function isCountedWord(word: WordRecord): boolean {
  return word.ear.etapa > 0 || word.mouth.etapa > 0 || (word.read?.etapa ?? 0) > 0;
}

/**
 * Whether the active course has a ready level check.
 * Precedence: explicit host flag -> `CheckCatalog.levelCheck` matching active `language.code` ->
 * fallback `course.levelItems.length > 0` for non-CheckCatalog course catalogs.
 */
export function hasReadyLevelCheck(
  course: CourseCatalog,
  language: Language,
  explicit?: boolean,
): boolean {
  if (explicit !== undefined) return explicit;
  if (supportsCheckCatalog(course)) {
    const check = levelCheckOf(course);
    return check !== null && check.kind === "levelCheck" && check.languageCode === language.code;
  }
  return course.levelItems.length > 0;
}
