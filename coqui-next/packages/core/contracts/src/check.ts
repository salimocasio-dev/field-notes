// check.dart (part 1): the level check and stage exam levels, the scoring and placement
// rules, the result records, and the progress capability. The test content shapes and their
// parser are in check-test.ts, with the course capability that supplies them.
//
// Where Dart throws `ArgumentError` this throws `TypeError`; where Dart throws `RangeError`
// this throws `RangeError`. Value equality, `hashCode`, `toString`, and the JSON codec of the
// result records (which `@coqui/progress` owns) are not ported.
import { hasMembers, hasMethods, UnsupportedCapabilityError } from './capability';
import type { ProgressStore } from './progress-store';
import { dartToLowerCase } from './dart-lowercase';
import { dartTrim } from './text';

// check.dart: sieleMaxSkillPoints
/** Maximum points per skill in the SIELE Global level check. */
export const SIELE_MAX_SKILL_POINTS = 250;

// check.dart: sieleObjectiveItemCount
/** Number of scored objective items in SIELE Global Reading and Listening. */
export const SIELE_OBJECTIVE_ITEM_COUNT = 38;

// check.dart: stageExamPaperMaxPoints
/** Maximum points per paper in a DELE-format stage exam. */
export const STAGE_EXAM_PAPER_MAX_POINTS = 25;

// check.dart: stageExamGroupMaxPoints
/** Maximum combined points per two-paper group in a stage exam. */
export const STAGE_EXAM_GROUP_MAX_POINTS = 50;

// check.dart: stageExamGroupPassPoints
/** Minimum combined points required in each group to pass a stage exam. */
export const STAGE_EXAM_GROUP_PASS_POINTS = 30;

// check.dart: CheckKind
export const CHECK_KINDS = ['levelCheck', 'stageExam'] as const;
/** Which kind of assessment a check test represents. */
export type CheckKind = (typeof CHECK_KINDS)[number];

// check.dart: StageExamGroup
export const STAGE_EXAM_GROUPS = ['readingWriting', 'listeningSpeaking'] as const;
/** The two pass/fail scoring groups of a DELE-format stage exam. */
export type StageExamGroup = (typeof STAGE_EXAM_GROUPS)[number];

// check.dart: CheckSkill
export const CHECK_SKILLS = ['reading', 'listening', 'writing', 'speaking'] as const;
/** The four CEFR communication skills assessed in level checks and stage exams. */
export type CheckSkill = (typeof CHECK_SKILLS)[number];

// check.dart: CheckLevel
export const CHECK_LEVELS = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1', 'c2'] as const;
/** CEFR placement and stage levels, including pre-A1 (`belowA1`). */
export type CheckLevel = (typeof CHECK_LEVELS)[number];

/** A level that names a testable stage: `a1` or higher. */
export type ExamStage = Exclude<CheckLevel, 'belowA1'>;

// check.dart: CheckTaskKind
export const CHECK_TASK_KINDS = [
  'threeOptions',
  'match',
  'fillGap',
  'optionBank',
  'pictureOptions',
  'writtenAnswer',
  'spokenAnswer',
] as const;
/** Task interaction shapes across SIELE Global and DELE stage exams. */
export type CheckTaskKind = (typeof CHECK_TASK_KINDS)[number];

// check.dart: CheckSkill.examGroup
/** Which DELE-format `StageExamGroup` the skill belongs to. */
export function checkSkillExamGroup(skill: CheckSkill): StageExamGroup {
  return skill === 'reading' || skill === 'writing' ? 'readingWriting' : 'listeningSpeaking';
}

const CEFR_CODES: Readonly<Record<ExamStage, string>> = {
  a1: 'A1',
  a2: 'A2',
  b1: 'B1',
  b2: 'B2',
  c1: 'C1',
  c2: 'C2',
};

// check.dart: CheckLevel.cefrCode
/** Standard uppercase CEFR code (`'A1'`..`'C2'`), or null for `belowA1`. */
export function checkLevelCefrCode(level: CheckLevel): string | null {
  return level === 'belowA1' ? null : CEFR_CODES[level];
}

// check.dart: CheckLevel.stageCode
/** Stage CEFR code (`'A1'`..`'C2'`), mapping `belowA1` to `'A1'`. */
export function checkLevelStageCode(level: CheckLevel): string {
  return checkLevelCefrCode(level) ?? 'A1';
}

// check.dart: CheckLevel.isStage
/** Whether the level names a playable and testable stage (`a1` or higher). */
export function isStageLevel(level: CheckLevel): level is ExamStage {
  return level !== 'belowA1';
}

// check.dart: CheckLevel.index
/** The level's place in `CHECK_LEVELS` (`belowA1` is 0). */
export function checkLevelRank(level: CheckLevel): number {
  return CHECK_LEVELS.indexOf(level);
}

// check.dart: CheckLevel.tryParse
/** Parses a level from strings like `'A1'`, `'below_a1'` or `'below-a1'`; null otherwise. */
export function tryParseCheckLevel(raw: string | null | undefined): CheckLevel | null {
  if (raw === null || raw === undefined) return null;
  const normalized = dartToLowerCase(dartTrim(raw)).replace(/[\s_-]+/g, '');
  switch (normalized) {
    case 'belowa1':
      return 'belowA1';
    case 'a1':
    case 'a2':
    case 'b1':
    case 'b2':
    case 'c1':
    case 'c2':
      return normalized;
    default:
      return null;
  }
}

// check.dart: CheckLevel.tryParseStage
/** Parses a stage level (`a1`..`c2`); null for `belowA1` or invalid input. */
export function tryParseStageLevel(raw: string | null | undefined): ExamStage | null {
  const parsed = tryParseCheckLevel(raw);
  return parsed === null || parsed === 'belowA1' ? null : parsed;
}

// check.dart: CheckLevel.fromStageSlug
/**
 * Parses an exact canonical lowercase stage slug (`'a1'`..`'c2'`); null for anything else
 * (`'belowA1'`, uppercase, separators or whitespace).
 */
export function checkLevelFromStageSlug(raw: string | null | undefined): ExamStage | null {
  switch (raw) {
    case 'a1':
    case 'a2':
    case 'b1':
    case 'b2':
    case 'c1':
    case 'c2':
      return raw;
    default:
      return null;
  }
}

// check.dart: _sieleThresholds
const SIELE_THRESHOLDS: Readonly<Record<CheckSkill, readonly number[]>> = {
  reading: [33, 66, 118, 178, 217],
  listening: [33, 66, 112, 164, 211],
  writing: [34, 69, 104, 167, 215],
  speaking: [40, 76, 125, 176, 215],
};

const SIELE_LEVELS: readonly ExamStage[] = ['a1', 'a2', 'b1', 'b2', 'c1'];

// check.dart: sieleLevelForPoints
/**
 * Maps SIELE Global `points` (`0..250`) for `skill` to its level (`belowA1` through `c1`).
 * Throws `TypeError` when `points` is not finite and `RangeError` when it is outside `0..250`.
 */
export function sieleLevelForPoints(skill: CheckSkill, points: number): CheckLevel {
  if (!Number.isFinite(points)) throw new TypeError(`points: Must be finite. (${String(points)})`);
  if (points < 0 || points > SIELE_MAX_SKILL_POINTS) {
    throw new RangeError(
      `points: Must be between 0 and ${String(SIELE_MAX_SKILL_POINTS)}. (${String(points)})`,
    );
  }
  const thresholds = SIELE_THRESHOLDS[skill];
  for (let i = 0; i < thresholds.length; i += 1) {
    if (points < (thresholds[i] ?? 0)) return i === 0 ? 'belowA1' : (SIELE_LEVELS[i - 1] ?? 'c1');
  }
  return 'c1';
}

// check.dart: sielePointsFromCorrect
/**
 * Converts `correct` answers out of `total` into rounded SIELE points (`0..250`). Throws
 * `RangeError` when `total` is not positive or `correct` is outside `0..total`, and
 * `TypeError` when either is not an integer (Dart's `int` types rule that out).
 */
export function sielePointsFromCorrect(
  correct: number,
  total: number = SIELE_OBJECTIVE_ITEM_COUNT,
): number {
  if (!Number.isInteger(correct) || !Number.isInteger(total)) {
    throw new TypeError('correct and total: Must be integers.');
  }
  if (total <= 0) throw new RangeError(`total: Must be positive. (${String(total)})`);
  if (correct < 0 || correct > total) {
    throw new RangeError(
      `correct: Must be between 0 and ${String(total)}. (${String(correct)})`,
    );
  }
  return Math.round((correct * SIELE_MAX_SKILL_POINTS) / total);
}

// check.dart: placementStageForSkills
/**
 * The learner's placement stage after the lowest level reached across all four skills,
 * clamped to `a1..maxStage`. A skill missing from `skills` counts as `belowA1`. Throws
 * `TypeError` when `maxStage` is `belowA1`.
 */
export function placementStageForSkills(
  skills: ReadonlyMap<CheckSkill, CheckLevel>,
  maxStage: CheckLevel = 'c2',
): ExamStage {
  if (maxStage === 'belowA1') {
    throw new TypeError(`maxStage: maxStage must be A1 or higher. (${maxStage})`);
  }
  let lowest = checkLevelRank('c2');
  for (const skill of CHECK_SKILLS) {
    lowest = Math.min(lowest, checkLevelRank(skills.get(skill) ?? 'belowA1'));
  }
  const next = Math.min(Math.max(lowest + 1, checkLevelRank('a1')), checkLevelRank(maxStage));
  return CHECK_LEVELS[next] as ExamStage;
}

// check.dart: SkillCheckResult
/** Completed SIELE-style level-check outcome for one skill. `level` is stored as given. */
export interface SkillCheckResult {
  readonly skill: CheckSkill;
  /** SIELE points, `0..250`. */
  readonly points: number;
  readonly level: CheckLevel;
  /** Completion instant, epoch milliseconds. */
  readonly completedAtMs: number;
  readonly testId?: string;
}

// check.dart: SkillCheckInProgress
/** Resumable mid-skill state for an in-progress level check. */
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

// check.dart: StageExamPaperResult
/** Score of a single paper in a DELE-format stage exam. */
export interface StageExamPaperResult {
  readonly skill: CheckSkill;
  readonly points: number;
  /** Defaults to `STAGE_EXAM_PAPER_MAX_POINTS` in the file. */
  readonly maxPoints: number;
}

// check.dart: StageExamResult
/**
 * Complete outcome of one sitting of a DELE-format stage exam, as the progress file stores it:
 * one paper result for each skill, under the skill's name.
 */
export interface StageExamResult extends Readonly<Record<CheckSkill, StageExamPaperResult>> {
  readonly stage: ExamStage;
  /** Completion instant, epoch milliseconds. */
  readonly completedAtMs: number;
  readonly groupPassThreshold: number;
  readonly testId?: string;
}

// check.dart: StageExamResult.passed
/**
 * Whether both groups (reading + writing, listening + speaking) meet `groupPassThreshold`
 * in the same sitting. Unlike Dart, it does not check that the threshold fits the groups'
 * maximum points: `@coqui/progress` refuses such a result when it reads it.
 */
export function stageExamResultPassed(result: StageExamResult): boolean {
  return (
    result.reading.points + result.writing.points >= result.groupPassThreshold &&
    result.listening.points + result.speaking.points >= result.groupPassThreshold
  );
}

// check.dart: keepBetterSkillResult
/**
 * Whichever result is stronger for the same skill: a retake never lowers a level, and at
 * the same level keeps the higher or equal `candidate` points. Throws `TypeError` when the
 * skills differ.
 */
export function keepBetterSkillResult(
  existing: SkillCheckResult | null,
  candidate: SkillCheckResult,
): SkillCheckResult {
  if (existing === null) return candidate;
  if (existing.skill !== candidate.skill) {
    throw new TypeError(`Cannot compare ${existing.skill} with ${candidate.skill}.`);
  }
  const existingRank = checkLevelRank(existing.level);
  const candidateRank = checkLevelRank(candidate.level);
  if (candidateRank > existingRank) return candidate;
  if (candidateRank < existingRank) return existing;
  return candidate.points >= existing.points ? candidate : existing;
}

// check.dart: CheckProgressStore
/**
 * An optional `ProgressStore` capability that persists level-check skill results, resumable
 * mid-skill level-check sessions and stage-exam results. Read and write through the free
 * functions below: reads return safe defaults when a store lacks it, writes throw.
 */
export interface CheckProgressStore {
  readonly skillCheckResults: ReadonlyMap<CheckSkill, SkillCheckResult>;
  skillCheckResult(skill: CheckSkill): SkillCheckResult | null;
  saveSkillCheckResult(result: SkillCheckResult): void;
  skillCheckInProgress(skill: CheckSkill): SkillCheckInProgress | null;
  saveSkillCheckInProgress(progress: SkillCheckInProgress): void;
  clearSkillCheckInProgress(skill: CheckSkill): void;
  readonly stageExamResults: readonly StageExamResult[];
  latestStageExamResult(stage: CheckLevel): StageExamResult | null;
  stageExamPassed(stage: CheckLevel): boolean;
  saveStageExamResult(result: StageExamResult): void;
}

// check.dart: `p is CheckProgressStore`
export function supportsCheckProgressStore(
  store: ProgressStore,
): store is ProgressStore & CheckProgressStore {
  return (
    hasMethods(
      store,
      'skillCheckResult',
      'saveSkillCheckResult',
      'skillCheckInProgress',
      'saveSkillCheckInProgress',
      'clearSkillCheckInProgress',
      'latestStageExamResult',
      'stageExamPassed',
      'saveStageExamResult',
    ) && hasMembers(store, 'skillCheckResults', 'stageExamResults')
  );
}

const NO_SKILL_RESULTS: ReadonlyMap<CheckSkill, SkillCheckResult> = new Map();
const NO_STAGE_EXAM_RESULTS: readonly StageExamResult[] = Object.freeze([]);

function missingStore(): UnsupportedCapabilityError {
  return new UnsupportedCapabilityError('This store does not implement CheckProgressStore.');
}

// check.dart: CheckProgress.skillCheckResults
/** Saved level-check results by skill; empty when the store has no `CheckProgressStore`. */
export function skillCheckResults(store: ProgressStore): ReadonlyMap<CheckSkill, SkillCheckResult> {
  return supportsCheckProgressStore(store) ? store.skillCheckResults : NO_SKILL_RESULTS;
}

// check.dart: CheckProgress.skillCheckResult
export function skillCheckResult(store: ProgressStore, skill: CheckSkill): SkillCheckResult | null {
  return supportsCheckProgressStore(store) ? store.skillCheckResult(skill) : null;
}

// check.dart: CheckProgress.saveSkillCheckResult
/** Throws `UnsupportedCapabilityError` when the store has no `CheckProgressStore`. */
export function saveSkillCheckResult(store: ProgressStore, result: SkillCheckResult): void {
  if (!supportsCheckProgressStore(store)) throw missingStore();
  store.saveSkillCheckResult(result);
}

// check.dart: CheckProgress.skillCheckInProgress
export function skillCheckInProgress(
  store: ProgressStore,
  skill: CheckSkill,
): SkillCheckInProgress | null {
  return supportsCheckProgressStore(store) ? store.skillCheckInProgress(skill) : null;
}

// check.dart: CheckProgress.saveSkillCheckInProgress
/** Throws `UnsupportedCapabilityError` when the store has no `CheckProgressStore`. */
export function saveSkillCheckInProgress(
  store: ProgressStore,
  progress: SkillCheckInProgress,
): void {
  if (!supportsCheckProgressStore(store)) throw missingStore();
  store.saveSkillCheckInProgress(progress);
}

// check.dart: CheckProgress.clearSkillCheckInProgress
/** Throws `UnsupportedCapabilityError` when the store has no `CheckProgressStore`. */
export function clearSkillCheckInProgress(store: ProgressStore, skill: CheckSkill): void {
  if (!supportsCheckProgressStore(store)) throw missingStore();
  store.clearSkillCheckInProgress(skill);
}

// check.dart: CheckProgress.stageExamResults
/** Saved stage-exam results; empty when the store has no `CheckProgressStore`. */
export function stageExamResults(store: ProgressStore): readonly StageExamResult[] {
  return supportsCheckProgressStore(store) ? store.stageExamResults : NO_STAGE_EXAM_RESULTS;
}

// check.dart: CheckProgress.latestStageExamResult
export function latestStageExamResult(
  store: ProgressStore,
  stage: CheckLevel,
): StageExamResult | null {
  return supportsCheckProgressStore(store) ? store.latestStageExamResult(stage) : null;
}

// check.dart: CheckProgress.stageExamPassed
/** Whether the stage's exam has been passed; false when the store has no `CheckProgressStore`. */
export function stageExamPassed(store: ProgressStore, stage: CheckLevel): boolean {
  return supportsCheckProgressStore(store) ? store.stageExamPassed(stage) : false;
}

// check.dart: CheckProgress.saveStageExamResult
/** Throws `UnsupportedCapabilityError` when the store has no `CheckProgressStore`. */
export function saveStageExamResult(store: ProgressStore, result: StageExamResult): void {
  if (!supportsCheckProgressStore(store)) throw missingStore();
  store.saveStageExamResult(result);
}

// check.dart: CheckProgress.checkPlacementStage
/**
 * The placement stage computed from the saved skill results once all four skills are
 * present, or null if any skill has not been checked yet.
 */
export function checkPlacementStage(store: ProgressStore): ExamStage | null {
  const results = skillCheckResults(store);
  if (results.size !== CHECK_SKILLS.length) return null;
  return placementStageForSkills(
    new Map([...results].map(([skill, result]) => [skill, result.level])),
  );
}
