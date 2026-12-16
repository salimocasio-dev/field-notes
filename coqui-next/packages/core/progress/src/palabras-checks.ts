import type { Clock } from '@coqui/contracts';
import {
  CHECK_SKILLS,
  type CheckLevel,
  type CheckSkill,
  type ExamStage,
  type SkillCheckInProgress,
  type SkillCheckResult,
  type StageExamResult,
  checkLevelRank,
  decodeCheckpoint,
  decodeSkillResult,
  decodeStageExam,
  examPassed,
  nextStageAfter,
  stageExamEntries,
} from './check-records';
import {
  dartTrim,
  ensureObject,
  isList,
  isObject,
  objectMap,
  own,
  type StoredObject,
} from './stored-json';

const cefrLevels: readonly string[] = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
const defaultCefrLevel = 'A1';

function higherCefr(a: string, b: string): string {
  return cefrLevels.indexOf(b) > cefrLevels.indexOf(a) ? b : a;
}

function normalizeCefr(value: unknown): string {
  if (typeof value !== 'string') return defaultCefrLevel;
  const upper = dartTrim(value).toUpperCase();
  return cefrLevels.includes(upper) ? upper : defaultCefrLevel;
}

/** Reads and updates recorded checks and the learner's CEFR level. */
export class PalabrasChecks {
  static readonly cefrLevels = cefrLevels;
  static readonly defaultCefrLevel = defaultCefrLevel;

  constructor(
    private readonly db: StoredObject,
    private readonly clock: Clock,
  ) {}

  storedCefr(): string {
    const nivel = this.db['nivel'];
    let level = normalizeCefr(own(nivel, 'cefr'));
    if (own(nivel, 'a1Done')) level = higherCefr(level, 'A2');
    const placement = this.checkPlacementStage;
    if (placement !== null) level = higherCefr(level, placement.toUpperCase());
    for (const exam of this.stageExamResults) {
      if (examPassed(exam)) level = higherCefr(level, nextStageAfter(exam.stage).toUpperCase());
    }
    return level;
  }

  ensureNivelCefr(): StoredObject {
    const level = this.storedCefr();
    const nivel = ensureObject(this.db, 'nivel');
    nivel['cefr'] = level;
    return nivel;
  }

  get a1Done(): boolean {
    return cefrLevels.indexOf(this.storedCefr()) >= 1;
  }

  markA1Done(): boolean {
    const target = higherCefr(this.storedCefr(), 'A2');
    const existing = this.db['nivel'];
    if (own(existing, 'a1Done') && own(existing, 'cefr') === target) return false;
    const nivel = this.ensureNivelCefr();
    nivel['cefr'] = target;
    if (!nivel['a1Done']) nivel['a1Done'] = this.clock.nowMs() || 1;
    return true;
  }

  recordPresumedLevel(
    at: number,
    log: readonly unknown[],
    storyCount: number,
    cefr: string | null,
    legacy: boolean,
  ): void {
    const resolved = legacy ? cefr : higherCefr(this.storedCefr(), normalizeCefr(cefr));
    const nivel = Object.assign(objectMap(), { t: at, log: [...log], historias: storyCount });
    if (resolved !== null && resolved !== '') nivel['cefr'] = resolved;
    const existing = this.db['nivel'];
    if (!legacy && isObject(existing)) {
      for (const [key, value] of Object.entries(existing)) {
        if (!Object.hasOwn(nivel, key)) nivel[key] = value;
      }
    }
    this.db['nivel'] = nivel;
  }

  private ensureSubMap(key: string): StoredObject {
    return ensureObject(ensureObject(this.db, 'checks'), key);
  }

  clearSkillCheckInProgress(skill: CheckSkill): boolean {
    const checks = this.db['checks'];
    if (!isObject(checks)) return false;
    const inProgress = checks['inProgress'];
    if (!isObject(inProgress) || !Object.hasOwn(inProgress, skill)) return false;
    Reflect.deleteProperty(inProgress, skill);
    if (Object.keys(inProgress).length === 0) delete checks['inProgress'];
    if (Object.keys(checks).length === 0) delete this.db['checks'];
    return true;
  }

  get skillCheckResults(): ReadonlyMap<CheckSkill, SkillCheckResult> {
    const results = new Map<CheckSkill, SkillCheckResult>();
    for (const skill of CHECK_SKILLS) {
      const result = this.skillCheckResult(skill);
      if (result !== null) results.set(skill, result);
    }
    return results;
  }

  get checkPlacementStage(): ExamStage | null {
    const results = this.skillCheckResults;
    if (results.size !== CHECK_SKILLS.length) return null;
    let lowest: CheckLevel = 'c2';
    for (const { level } of results.values()) {
      if (checkLevelRank(level) < checkLevelRank(lowest)) lowest = level;
    }
    return nextStageAfter(lowest);
  }

  skillCheckResult(skill: CheckSkill): SkillCheckResult | null {
    return decodeSkillResult(skill, own(own(this.db['checks'], 'skills'), skill));
  }

  updateSkillCheckResult(result: SkillCheckResult): boolean {
    const stored = this.skillCheckResult(result.skill);
    const candidate = decodeSkillResult(result.skill, result);
    if (candidate === null) throw new TypeError('Invalid skill check result.');
    const rank = checkLevelRank(candidate.level);
    const currentRank = stored === null ? -1 : checkLevelRank(stored.level);
    const better =
      stored === null ||
      rank > currentRank ||
      (rank === currentRank && candidate.points >= stored.points);
    const changed =
      better &&
      (stored === null ||
        candidate.level !== stored.level ||
        candidate.points !== stored.points ||
        candidate.completedAtMs !== stored.completedAtMs ||
        candidate.testId !== stored.testId);
    if (changed) this.ensureSubMap('skills')[result.skill] = candidate;
    const cleared = this.clearSkillCheckInProgress(result.skill);
    const placement = this.checkPlacementStage;
    let cefrChanged = false;
    if (placement !== null) {
      const target = higherCefr(this.storedCefr(), placement.toUpperCase());
      if (own(this.db['nivel'], 'cefr') !== target) {
        this.ensureNivelCefr()['cefr'] = target;
        cefrChanged = true;
      }
    }
    return changed || cleared || cefrChanged;
  }

  skillCheckInProgress(skill: CheckSkill): SkillCheckInProgress | null {
    return decodeCheckpoint(skill, own(own(this.db['checks'], 'inProgress'), skill));
  }

  writeSkillCheckInProgress(progress: SkillCheckInProgress): void {
    const checkpoint = decodeCheckpoint(progress.skill, progress);
    if (checkpoint === null) throw new TypeError('Invalid skill check checkpoint.');
    this.ensureSubMap('inProgress')[progress.skill] = checkpoint;
  }

  get stageExamResults(): readonly StageExamResult[] {
    return stageExamEntries(this.db['checks'])
      .map(decodeStageExam)
      .filter((result) => result !== null);
  }

  latestStageExamResult(stage: CheckLevel): StageExamResult | null {
    let latest: StageExamResult | null = null;
    for (const result of this.stageExamResults) {
      if (
        result.stage === stage &&
        (latest === null || result.completedAtMs >= latest.completedAtMs)
      )
        latest = result;
    }
    return latest;
  }

  stageExamPassed(stage: CheckLevel): boolean {
    return this.stageExamResults.some((result) => result.stage === stage && examPassed(result));
  }

  addStageExamResult(result: StageExamResult): StageExamResult {
    const exam = decodeStageExam(result);
    if (exam === null) throw new TypeError('Invalid stage exam result.');
    const checks = ensureObject(this.db, 'checks');
    checks['stageExams'] = [...stageExamEntries(checks), exam];
    return exam;
  }

  advanceAfterStageExam(stage: ExamStage): void {
    const target = higherCefr(this.storedCefr(), nextStageAfter(stage).toUpperCase());
    this.ensureNivelCefr()['cefr'] = target;
  }

  get levelResult(): Readonly<StoredObject> | null {
    const level = this.db['nivel'];
    if (!isObject(level)) return null;
    const log = level['log'];
    return Object.freeze(isList(log) ? { ...level, log: Object.freeze([...log]) } : { ...level });
  }
}
