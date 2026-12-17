import { markA1Done, type CourseCatalog, type KeyValueStore, type ProgressStore, type Rng, type TownPack } from '@coqui/contracts';
import type { CheckSkill, ExamStage, SkillCheckInProgress, SkillCheckResult, StageExamPaperResult, StageExamResult } from '@coqui/progress';
import { fields, levelRank, levels, number, skills, type Answers } from './models.ts';
import { examPassed } from './exam-scoring.ts';
import { readExamSession, type ExamSession } from './exam-session.ts';
import { applyPlacement } from './placement.ts';

interface CheckProgress extends ProgressStore {
  readonly skillCheckResults: ReadonlyMap<CheckSkill, SkillCheckResult>;
  readonly stageExamResults: readonly StageExamResult[];
  skillCheckInProgress(skill: CheckSkill): SkillCheckInProgress | null;
  saveSkillCheckInProgress(progress: SkillCheckInProgress): void;
  saveSkillCheckResult(result: SkillCheckResult): void;
  clearSkillCheckInProgress(skill: CheckSkill): void;
  saveStageExamResult(result: StageExamResult): void;
}
function checkProgress(store: ProgressStore): CheckProgress | undefined {
  if ('skillCheckResults' in store && 'stageExamResults' in store &&
      'skillCheckInProgress' in store && typeof store.skillCheckInProgress === 'function' &&
      'saveSkillCheckInProgress' in store && typeof store.saveSkillCheckInProgress === 'function' &&
      'saveSkillCheckResult' in store && typeof store.saveSkillCheckResult === 'function' &&
      'clearSkillCheckInProgress' in store && typeof store.clearSkillCheckInProgress === 'function' &&
      'saveStageExamResult' in store && typeof store.saveStageExamResult === 'function') return store as CheckProgress;
  return undefined;
}

interface PendingWrites {
  readonly values: Map<string, { readonly raw: string }>;
  tail: Promise<void>;
}
const pending = new WeakMap<KeyValueStore, PendingWrites>();

/** Serialize writes per store, and read queued checkpoints on an immediate return to the route. */
class CheckStorage {
  readonly #state: PendingWrites;
  constructor(readonly store: KeyValueStore, readonly prefix: string, readonly onError?: (error: unknown) => void) {
    this.#state = pending.get(store) ?? { values: new Map(), tail: Promise.resolve() };
    pending.set(store, this.#state);
  }
  read(key: string): unknown {
    const name = this.prefix + key;
    try {
      const raw = this.#state.values.get(name)?.raw ?? this.store.read(name);
      const value: unknown = raw === null || raw === '' ? null : JSON.parse(raw);
      return value;
    } catch {
      return null;
    }
  }
  write(key: string, value: unknown, after?: Promise<boolean>): Promise<boolean> {
    const name = this.prefix + key;
    const raw = value === '' ? '' : JSON.stringify(value);
    const entry = { raw };
    this.#state.values.set(name, entry);
    const run = this.#state.tail.then(async () => {
      try {
        if (after !== undefined && !await after) return false;
        await this.store.write(name, raw);
        return true;
      } catch (error) {
        this.onError?.(error);
        return false;
      } finally {
        if (this.#state.values.get(name) === entry) this.#state.values.delete(name);
      }
    });
    this.#state.tail = run.then(() => undefined, () => undefined);
    return run;
  }
}

function resultFor(skill: CheckSkill, value: unknown): SkillCheckResult | null {
  const row = fields(value);
  const level = levels.find((entry) => entry === row['level']);
  const points = number(row['points'], -1);
  if (row['skill'] !== skill || level === undefined || points < 0 || points > 250) return null;
  return {
    skill, level, points, completedAtMs: number(row['completedAtMs']),
    ...(typeof row['testId'] === 'string' ? { testId: row['testId'] } : {}),
  };
}
function checkpoint(skill: CheckSkill, value: unknown): SkillCheckInProgress | null {
  const row = fields(value);
  if (row['skill'] !== skill || typeof row['testId'] !== 'string') return null;
  const taskIndex = number(row['taskIndex'], -1);
  const itemIndex = number(row['itemIndex']);
  const elapsedSeconds = number(row['elapsedSeconds']);
  if ([taskIndex, itemIndex, elapsedSeconds].some((n) => !Number.isSafeInteger(n) || n < 0)) return null;
  return {
    skill, testId: row['testId'], taskIndex, itemIndex, elapsedSeconds, answers: fields(row['answers']),
    startedAtMs: number(row['startedAtMs']), updatedAtMs: number(row['updatedAtMs']),
  };
}
function examResult(value: unknown): StageExamResult | null {
  const row = fields(value);
  const stage = levels.find((entry): entry is ExamStage => entry !== 'belowA1' && entry === row['stage']);
  const paper = (skill: CheckSkill): StageExamPaperResult | null => {
    const data = fields(row[skill]);
    const maxPoints = number(data['maxPoints'], 25);
    const points = number(data['points'], -1);
    return data['skill'] === skill && points >= 0 && points <= maxPoints && maxPoints > 0 ? { skill, points, maxPoints } : null;
  };
  const reading = paper('reading');
  const listening = paper('listening');
  const writing = paper('writing');
  const speaking = paper('speaking');
  const groupPassThreshold = number(row['groupPassThreshold'], 30);
  if (stage === undefined || reading === null || listening === null || writing === null || speaking === null ||
      groupPassThreshold < 0 || groupPassThreshold > Math.min(reading.maxPoints + writing.maxPoints, listening.maxPoints + speaking.maxPoints)) return null;
  return {
    stage, reading, listening, writing, speaking, groupPassThreshold, completedAtMs: number(row['completedAtMs']),
    ...(typeof row['testId'] === 'string' ? { testId: row['testId'] } : {}),
  };
}

export function keepBetter(previous: SkillCheckResult | null, candidate: SkillCheckResult): SkillCheckResult {
  if (previous === null) return candidate;
  if (previous.skill !== candidate.skill) throw new TypeError('Check skills do not match.');
  const difference = levelRank(candidate.level) - levelRank(previous.level);
  return difference > 0 || (difference === 0 && candidate.points >= previous.points) ? candidate : previous;
}
export function placementStage(results: ReadonlyMap<CheckSkill, SkillCheckResult>): ExamStage | null {
  if (results.size !== skills.length) return null;
  const weakest = Math.min(...[...results.values()].map(({ level }) => levelRank(level)));
  const stage = levels[Math.min(weakest + 1, levels.length - 1)];
  return stage === undefined || stage === 'belowA1' ? 'a1' : stage;
}

export interface SkillOutcome {
  readonly previous: SkillCheckResult | null;
  readonly attempt: SkillCheckResult;
  readonly kept: SkillCheckResult;
  readonly placed: number;
}
export const retakeDelayMs = 7 * 24 * 60 * 60 * 1000;

export class CheckStore {
  readonly #storage: CheckStorage;
  readonly #checks: CheckProgress | undefined;
  constructor(
    readonly progress: ProgressStore, storage: KeyValueStore, readonly language: string,
    prefix = '', onError?: (error: unknown) => void,
  ) {
    this.#checks = checkProgress(progress);
    this.#storage = new CheckStorage(storage, prefix, onError);
  }
  results(): ReadonlyMap<CheckSkill, SkillCheckResult> {
    if (this.#checks !== undefined) return this.#checks.skillCheckResults;
    const raw = fields(this.#storage.read('results'));
    const results = new Map<CheckSkill, SkillCheckResult>();
    for (const skill of skills) {
      const result = resultFor(skill, raw[skill]);
      if (result !== null) results.set(skill, result);
    }
    return results;
  }
  inProgress(skill: CheckSkill): SkillCheckInProgress | null {
    if (this.#checks !== undefined) return this.#checks.skillCheckInProgress(skill);
    return checkpoint(skill, fields(this.#storage.read('in_progress'))[skill]);
  }
  saveInProgress(value: SkillCheckInProgress): void {
    if (this.#checks !== undefined) this.#checks.saveSkillCheckInProgress(value);
    else void this.#storage.write('in_progress', { ...fields(this.#storage.read('in_progress')), [value.skill]: value });
  }
  saveSkill(attempt: SkillCheckResult, course: CourseCatalog, town: TownPack | undefined, rng: Rng): SkillOutcome {
    const previous = this.results().get(attempt.skill) ?? null;
    const kept = keepBetter(previous, attempt);
    if (this.#checks !== undefined) {
      this.#checks.saveSkillCheckResult(kept);
      this.#checks.clearSkillCheckInProgress(attempt.skill);
    } else {
      const saved = this.#storage.write('results', { ...fields(this.#storage.read('results')), [attempt.skill]: kept });
      const inProgress = { ...fields(this.#storage.read('in_progress')) };
      Reflect.deleteProperty(inProgress, attempt.skill);
      void this.#storage.write('in_progress', inProgress, saved);
    }
    return { previous, attempt, kept, placed: applyPlacement(this.progress, course, town, rng, this.results()) };
  }
  examSession(testId: string): ExamSession | null {
    return readExamSession(this.#storage.read(`stage_exam_session_${testId}`), testId);
  }
  saveExamSession(session: ExamSession): void {
    void this.#storage.write(`stage_exam_session_${session.testId}`, session);
  }
  examResults(): readonly StageExamResult[] {
    if (this.#checks !== undefined) return this.#checks.stageExamResults;
    const raw = this.#storage.read(`stage_exam_results_${this.language}`);
    return Array.isArray(raw) ? raw.map(examResult).filter((result) => result !== null) : [];
  }
  latestExam(stage: ExamStage): StageExamResult | null {
    let latest: StageExamResult | null = null;
    for (const outcome of this.examResults()) {
      if (outcome.stage !== stage) continue;
      if (latest === null || (examPassed(outcome) && !examPassed(latest)) ||
          (examPassed(outcome) === examPassed(latest) && outcome.completedAtMs >= latest.completedAtMs)) latest = outcome;
    }
    return latest;
  }
  retakeAt(stage: ExamStage): number | null {
    const latest = this.latestExam(stage);
    return latest === null || examPassed(latest) ? null : latest.completedAtMs + retakeDelayMs;
  }
  saveExam(session: ExamSession, result: StageExamResult): void {
    const results = this.examResults();
    const found = results.some((prior) => prior.stage === result.stage && prior.testId === result.testId &&
      prior.completedAtMs === result.completedAtMs && prior.groupPassThreshold === result.groupPassThreshold &&
      skills.every((skill) => prior[skill].points === result[skill].points && prior[skill].maxPoints === result[skill].maxPoints));
    let saved: Promise<boolean> | undefined;
    if (!found) {
      if (this.#checks !== undefined) this.#checks.saveStageExamResult(result);
      else saved = this.#storage.write(`stage_exam_results_${this.language}`, [...results, result]);
    }
    if (result.stage === 'a1' && examPassed(result)) markA1Done(this.progress);
    void this.#storage.write(`stage_exam_session_${session.testId}`, '', saved);
  }
}

export function withAnswer(answers: Answers, id: string, value: unknown): Answers {
  return { ...answers, [id]: value };
}
