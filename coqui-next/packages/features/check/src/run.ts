import type { Clock, CourseCatalog, Language, Rng, TownPack } from '@coqui/contracts';
import type { SkillCheckInProgress, StageExamResult } from '@coqui/progress';
import { buildStageExamResult } from './exam-scoring.ts';
import { currentPaper, examPaper, freshExam, tickExamPaper, withExamPaper, type ExamPaperSession, type ExamSession } from './exam-session.ts';
import { mapNumbers, number, type CheckPaper, type LevelCheckTest, type StageExamTest } from './models.ts';
import { checkSeed, objectivePoints, playsKey, seedKey, sieleResult, stepKey } from './objective.ts';
import { levelOpenPoints } from './open-scoring.ts';
import type { CheckStore, SkillOutcome } from './store.ts';

export interface RunServices {
  readonly language: Language;
  readonly clock: Clock;
  readonly course: CourseCatalog;
  readonly rng: Rng;
  readonly town?: TownPack | undefined;
  readonly store: CheckStore;
}
export type AssessmentRun = LevelRun | ExamRun;

export class LevelRun {
  readonly mode = 'level';
  readonly seed: number;
  readonly resumed: boolean;
  readonly startedAtMs: number;
  state: ExamPaperSession;
  #anchor: number | undefined;
  #baseElapsed: number;

  constructor(readonly test: LevelCheckTest, readonly paper: CheckPaper, readonly services: RunServices) {
    const saved = services.store.inProgress(paper.skill);
    const valid = saved?.testId === test.id && saved.taskIndex < paper.tasks.length ? saved : null;
    this.resumed = valid !== null;
    this.startedAtMs = valid?.startedAtMs ?? services.clock.nowMs();
    this.#baseElapsed = (valid?.elapsedSeconds ?? 0) * 1000;
    const answers = valid?.answers ?? {};
    const savedSeed = number(answers[seedKey]);
    this.seed = Number.isSafeInteger(savedSeed) && savedSeed !== 0 ? savedSeed :
      paper.skill === 'reading' || paper.skill === 'listening' ? checkSeed(services.rng) : 0;
    const taskIndex = valid?.taskIndex ?? 0;
    const itemIndex = valid?.itemIndex ?? 0;
    this.state = {
      taskIndex, pageIndex: itemIndex, stepIndex: Math.max(0, Math.trunc(number(answers[stepKey], itemIndex))),
      elapsedMs: this.#baseElapsed, answers, plays: mapNumbers(answers[playsKey]), choices: {}, options: {},
    };
  }

  start(): void {
    if (this.#anchor !== undefined) return;
    this.#anchor = this.services.clock.nowMs();
    this.#baseElapsed = this.state.elapsedMs;
    this.state = { ...this.state, startedAtMs: this.startedAtMs };
    this.save();
  }
  tick(): void {
    if (this.#anchor === undefined || this.state.finishedAtMs !== undefined) return;
    const elapsedMs = Math.max(this.state.elapsedMs, this.#baseElapsed + this.services.clock.nowMs() - this.#anchor);
    if (elapsedMs !== this.state.elapsedMs) this.state = { ...this.state, elapsedMs };
  }
  pause(): void {
    this.tick();
    this.#anchor = undefined;
    this.save();
  }
  update(change: Partial<ExamPaperSession>): void {
    this.tick();
    this.state = { ...this.state, ...change };
    this.save();
  }
  save(): void {
    if (this.state.startedAtMs === undefined || this.state.finishedAtMs !== undefined) return;
    const { answers, plays, taskIndex, pageIndex, stepIndex, elapsedMs } = this.state;
    const speaking = this.paper.skill === 'speaking';
    const saved: SkillCheckInProgress = {
      skill: this.paper.skill, testId: this.test.id, taskIndex,
      itemIndex: speaking ? stepIndex : pageIndex,
      answers: {
        ...answers, ...(this.seed === 0 ? {} : { [seedKey]: this.seed }),
        ...(this.paper.skill === 'listening' || speaking ? { [playsKey]: plays } : {}),
        ...(speaking ? { [stepKey]: stepIndex } : {}),
      },
      startedAtMs: this.startedAtMs, updatedAtMs: this.services.clock.nowMs(),
      elapsedSeconds: Math.floor(elapsedMs / 1000),
    };
    this.services.store.saveInProgress(saved);
  }
  finish(timedOut: boolean): SkillOutcome {
    this.tick();
    const { paper, services, state } = this;
    const points = paper.skill === 'reading' || paper.skill === 'listening'
      ? objectivePoints(paper, state.answers, state.taskIndex)
      : levelOpenPoints(paper, state.answers, services.language, state.taskIndex);
    const finishedAtMs = services.clock.nowMs();
    this.state = { ...state, finishedAtMs, timedOut };
    return services.store.saveSkill(sieleResult(paper.skill, points, finishedAtMs, this.test.id),
      services.course, services.town, services.rng);
  }
}

export function recoverExam(test: StageExamTest, services: RunServices): ExamSession {
  const saved = services.store.examSession(test.id);
  if (saved === null) return freshExam(test, services.clock.nowMs());
  if (currentPaper(saved) !== undefined) return saved;
  const latest = Math.max(...Object.values(saved.papers).map((paper) => paper.finishedAtMs ?? saved.startedAtMs));
  services.store.saveExam(saved, buildStageExamResult(test, saved, services.language, latest));
  return freshExam(test, services.clock.nowMs());
}

export class ExamRun {
  readonly mode = 'exam';
  session: ExamSession;
  result: StageExamResult | undefined;
  constructor(
    readonly test: StageExamTest, readonly paper: CheckPaper, readonly services: RunServices, session: ExamSession,
  ) {
    this.session = session;
  }
  get state(): ExamPaperSession {
    return examPaper(this.session, this.paper.skill);
  }
  get resumed(): boolean {
    return this.state.startedAtMs !== undefined || this.state.prepStartedAtMs !== undefined;
  }
  start(): void {
    if (this.resumed) return;
    const now = this.services.clock.nowMs();
    if (this.paper.skill === 'speaking' && this.paper.prepSeconds > 0) this.update({ prepStartedAtMs: now });
    else this.update({ startedAtMs: now });
  }
  tick(): void {
    const saved = this.state;
    const next = tickExamPaper(this.paper, saved, this.services.clock.nowMs());
    if (next !== saved) {
      this.session = withExamPaper(this.session, this.paper.skill, next);
      this.save();
    }
  }
  pause(): void {
    this.tick();
    this.save();
  }
  update(change: Partial<ExamPaperSession>): void {
    this.tick();
    this.session = withExamPaper(this.session, this.paper.skill, { ...this.state, ...change });
    this.save();
  }
  save(): void {
    if (this.result === undefined && this.resumed) this.services.store.saveExamSession(this.session);
  }
  finish(timedOut: boolean): void {
    if (this.state.finishedAtMs !== undefined) return;
    this.tick();
    const finishedAtMs = this.services.clock.nowMs();
    this.update({ finishedAtMs, timedOut });
    if (currentPaper(this.session) !== undefined) return;
    const at = Math.max(finishedAtMs, ...Object.values(this.session.papers).map((paper) => paper.finishedAtMs ?? finishedAtMs));
    this.result = buildStageExamResult(this.test, this.session, this.services.language, at);
    this.services.store.saveExam(this.session, this.result);
  }
}

export function remainingMs(run: AssessmentRun): number {
  return Math.max(0, run.paper.timeLimitSeconds * 1000 - run.state.elapsedMs);
}
