import { Mulberry32, SPANISH, type ProgressStore } from '@coqui/contracts';
import { PalabrasStore, type CheckSkill, type SkillCheckResult } from '@coqui/progress';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { expect, test } from 'vitest';
import { buildStageExamResult, examPassed } from '../src/exam-scoring.ts';
import { currentPaper, examPaper, freshExam, tickExamPaper, withExamPaper } from '../src/exam-session.ts';
import { fields, number, paperFor, skills, string, strings } from '../src/models.ts';
import { applyPlacement } from '../src/placement.ts';
import { ExamRun, recoverExam } from '../src/run.ts';
import { CheckStore, placementStage, retakeDelayMs } from '../src/store.ts';
import { course, examForm, levelForm, readFixture, strongExamAnswers } from './forms.ts';

const day = 86400000;

function report(skill: CheckSkill, level: SkillCheckResult['level'], points: number): SkillCheckResult {
  return { skill, level, points, completedAtMs: 100, testId: levelForm.id };
}

test('only derives the stage after all four skills, using the weakest kept level', () => {
  const keys = new FakeKeyValueStore();
  const clock = new FakeClock(100);
  const progress = new PalabrasStore(keys, clock);
  const store = new CheckStore(progress, keys, 'es');
  const catalog = course();
  const rng = new Mulberry32(8);
  for (const skill of skills.slice(0, 3)) store.saveSkill(report(skill, 'b1', 150), catalog, undefined, rng);
  expect(placementStage(store.results())).toBeNull();
  const good = report('speaking', 'a1', 64);
  store.saveSkill(good, catalog, undefined, rng);
  expect(placementStage(store.results())).toBe('a2');
  store.saveInProgress({
    skill: 'speaking', testId: levelForm.id, taskIndex: 1, itemIndex: 2, answers: {}, elapsedSeconds: 8,
    updatedAtMs: 100, startedAtMs: 92,
  });
  expect(store.saveSkill(report('speaking', 'belowA1', 15), catalog, undefined, rng).kept).toEqual(good);
  expect(store.inProgress('speaking')).toBeNull();
  expect(progress.cefrLevel).toBe('A2');
  progress.dispose();
});

test('recovers Flutter wire keys in feature storage when progress lacks check methods', async () => {
  const keys = new FakeKeyValueStore();
  const clock = new FakeClock();
  const progress = new PalabrasStore(keys, clock);
  function unused(): never { throw new Error('Unexpected legacy progress call.'); }
  const legacy: ProgressStore = {
    changes: progress.changes, raw: {}, words: [], word: unused, story: unused,
    played: unused, due: unused, heard: unused, answer: unused, storyFinished: unused,
    presume: unused, listened: unused, hasRead: unused, markRead: unused, addMinutes: unused,
    minutes: 0, streak: 0, openForSpeaking: unused, setting: unused, setSetting: unused,
    added: [], add: unused, levelResult: null, export: unused, import: unused, reset: unused,
  };
  const checkpoint = {
    skill: 'listening', testId: levelForm.id, taskIndex: 1, itemIndex: 2,
    answers: { _check_seed: 5, _check_audio_plays: { listening_t2: 1 }, l2_q3: 'a' },
    elapsedSeconds: 44, startedAtMs: 0, updatedAtMs: 44000,
  } as const;
  await keys.write('in_progress', JSON.stringify({ listening: checkpoint }));
  const store = new CheckStore(legacy, keys, 'es');
  expect(store.inProgress('listening')).toEqual(checkpoint);
  store.saveInProgress({ ...checkpoint, itemIndex: 3 });
  expect(new CheckStore(legacy, keys, 'es').inProgress('listening')?.itemIndex).toBe(3);
  store.saveSkill(report('listening', 'a1', 55), course(), undefined, new Mulberry32(5));
  expect(store.inProgress('listening')).toBeNull();
  expect(store.results().get('listening')?.points).toBe(55);
  progress.dispose();
});

test('preserves the DELE clock high-water across rollback, including prep into talk while away', () => {
  const paper = paperFor(examForm, 'speaking');
  const fresh = freshExam(examForm, 0);
  const prep = { ...examPaper(fresh, 'speaking'), prepStartedAtMs: 1000 };
  const tick = tickExamPaper(paper, prep, 401000);
  expect(tick.prepElapsedMs).toBe(400000);
  expect(tickExamPaper(paper, tick, 2000).prepElapsedMs).toBe(400000);
  const talk = tickExamPaper(paper, tick, 620000);
  expect(talk.startedAtMs).toBe(601000);
  expect(talk.elapsedMs).toBe(19000);
  expect(talk.options['speaking_t2']).toEqual([0, 1, 2]);
  expect(tickExamPaper(paper, talk, 650000).elapsedMs).toBe(49000);
  expect(tickExamPaper(paper, talk, 62000).elapsedMs).toBe(19000);
});

test('recovers a completed exam idempotently, prefers a saved pass, and waits seven days after failure', async () => {
  const keys = new FakeKeyValueStore();
  const clock = new FakeClock(100);
  const progress = new PalabrasStore(keys, clock);
  const store = new CheckStore(progress, keys, 'es');
  const services = { store, clock, language: SPANISH, course: course(), rng: new Mulberry32(1) };
  const fresh = freshExam(examForm, 0);
  const failed = buildStageExamResult(examForm, fresh, SPANISH, 100);
  store.saveExam(fresh, failed);
  expect(progress.a1Done).toBe(false);
  expect(store.retakeAt('a1')).toBe(100 + retakeDelayMs);
  let completed = fresh;
  const answers = strongExamAnswers();
  for (const skill of skills) completed = withExamPaper(completed, skill, {
    ...examPaper(fresh, skill), startedAtMs: 0, finishedAtMs: 200, answers: answers[skill],
  });
  expect(currentPaper(completed)).toBeUndefined();
  store.saveExamSession(completed);
  expect(currentPaper(recoverExam(examForm, services))).toBe('reading');
  expect(progress.a1Done).toBe(true);
  expect(store.retakeAt('a1')).toBeNull();
  await keys.write('unused', '');
  store.saveExamSession(completed);
  recoverExam(examForm, services);
  store.saveExam(fresh, { ...failed, completedAtMs: 300 });
  expect(progress.stageExamResults).toHaveLength(3);
  const latest = store.latestExam('a1');
  if (latest === null) throw new Error('No saved pass.');
  expect(examPassed(latest)).toBe(true);
  progress.dispose();
});

test('retains the started paper clock between visits and starts the next paper only on entry', () => {
  const keys = new FakeKeyValueStore();
  const clock = new FakeClock(1000);
  const progress = new PalabrasStore(keys, clock);
  const store = new CheckStore(progress, keys, 'es');
  const services = { store, clock, language: SPANISH, course: course(), rng: new Mulberry32(1) };
  const first = new ExamRun(examForm, paperFor(examForm, 'reading'), services, freshExam(examForm, 1000));
  first.start();
  clock.advance(3000);
  first.pause();
  clock.advance(9000);
  const again = new ExamRun(examForm, paperFor(examForm, 'reading'), services, recoverExam(examForm, services));
  again.tick();
  expect(again.state.elapsedMs).toBe(12000);
  clock.set(10);
  again.tick();
  expect(again.state.elapsedMs).toBe(12000);
  again.finish(true);
  expect(currentPaper(again.session)).toBe('listening');
  expect(examPaper(again.session, 'listening').startedAtMs).toBeUndefined();
  progress.dispose();
});

test('schedules only eligible cold skill records from the kept reading, listening and speaking levels', () => {
  const clock = new FakeClock(86400000);
  const keys = new FakeKeyValueStore([[PalabrasStore.storageKey, JSON.stringify({
    palabras: { noche: { w: 'noche', ear: {}, read: { etapa: 2, n: 1, bien: 1, due: 30 } }, ' Sol ': { w: ' Sol ' }, cielo: { w: 'cielo' } },
  })]]);
  const progress = new PalabrasStore(keys, clock);
  const catalog = course();
  Object.defineProperty(catalog, 'levelItems', { value: ['mañana', 'noche', 'sol', 'cielo'].map((word) => ({ word, step: 1, pictures: [] })) });
  const results = new Map<CheckSkill, SkillCheckResult>([
    ['reading', report('reading', 'a2', 70)], ['listening', report('listening', 'a1', 55)],
    ['writing', report('writing', 'c1', 240)], ['speaking', report('speaking', 'belowA1', 0)],
  ]);
  expect(applyPlacement(progress, catalog, undefined, new Mulberry32(15), results)).toBe(4);
  const morning = progress.word('mañana');
  const night = progress.word('noche');
  expect(morning?.ear.due).toBeGreaterThanOrEqual(clock.nowMs() + day * 14);
  expect(morning?.read?.due).toBeLessThanOrEqual(clock.nowMs() + day * 60);
  expect(morning?.mouth.bien).toBe(0);
  expect(night?.read).toMatchObject({ etapa: 2, bien: 1, due: 30 });
  expect(progress.isFullyLearned('mañana')).toBe(false);
  expect(progress.word('sol')).toBeNull();
  expect(progress.word('cielo')?.ear.etapa).toBe(0);
  expect(progress.word('cielo')?.read?.etapa).toBe(3);
  progress.dispose();
});

const fixture = fields(readFixture('coqui-next/tools/parity/fixtures/v1/placement_spread.json'));
const scenarios = Array.isArray(fixture['scenarios']) ? (fixture['scenarios'] as unknown[]).map(fields) : [];

test.each(scenarios.map((scenario) => [string(scenario['id']), scenario] as const))(
  'matches every recorded M06 placement_spread %s step against PalabrasStore',
  (_, scenario) => {
    const setup = fields(scenario['setup']);
    const clock = new FakeClock(number(setup['startMs']));
    const keys = new FakeKeyValueStore([[PalabrasStore.storageKey, JSON.stringify({ palabras: setup['initialWords'] })]]);
    const settings = { utcOffset: number(setup['utcOffsetMinutes']) };
    const store = new PalabrasStore(keys, clock, settings);
    const source = new Mulberry32(number(setup['seed']));
    let draws = 0;
    const rng = { next() { draws++; return source.next(); } };
    const steps = scenario['steps'];
    if (!Array.isArray(steps)) throw new Error('Missing fixture steps.');
    for (const row of steps as unknown[]) {
      const { operation, input: rawInput, expected } = fields(row);
      if (operation === 'presumeSkillSpread') {
        const input = fields(rawInput);
        const skill = input['skill'];
        if (skill !== 'read' && skill !== 'mouth') throw new Error('Invalid M06 placement skill.');
        const placed = store.presumeSkillSpread(skill, strings(input['words']), {
          rng, minDays: number(input['minDays']), maxDays: number(input['maxDays']),
        });
        expect({ placed, draws, words: store.raw['palabras'] }).toEqual(expected);
      } else if (operation === 'reload') {
        const reloaded = new PalabrasStore(keys, clock, settings);
        expect({ matchesPlacement: reloaded.export() === store.export() }).toEqual(expected);
        reloaded.dispose();
      } else throw new Error('Unknown M06 placement operation.');
    }
    store.dispose();
  },
);
