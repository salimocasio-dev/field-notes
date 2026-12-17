// Port of the levels, rules, result and capability parts of check_contracts_test.dart.
import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  CHECK_KINDS,
  CHECK_LEVELS,
  CHECK_SKILLS,
  CHECK_TASK_KINDS,
  STAGE_EXAM_GROUPS,
  STAGE_EXAM_GROUP_MAX_POINTS,
  STAGE_EXAM_GROUP_PASS_POINTS,
  STAGE_EXAM_PAPER_MAX_POINTS,
  SIELE_MAX_SKILL_POINTS,
  SIELE_OBJECTIVE_ITEM_COUNT,
  UnsupportedCapabilityError,
  checkLevelCefrCode,
  checkLevelFromStageSlug,
  checkLevelRank,
  checkPlacementStage,
  checkSkillExamGroup,
  checkLevelStageCode,
  clearSkillCheckInProgress,
  isStageLevel,
  keepBetterSkillResult,
  latestStageExamResult,
  placementStageForSkills,
  saveSkillCheckInProgress,
  saveSkillCheckResult,
  saveStageExamResult,
  sieleLevelForPoints,
  sielePointsFromCorrect,
  skillCheckInProgress,
  skillCheckResult,
  skillCheckResults,
  stageExamPassed,
  stageExamResultPassed,
  stageExamResults,
  supportsCheckProgressStore,
  tryParseCheckLevel,
  tryParseStageLevel,
  type CheckLevel,
  type CheckProgressStore,
  type CheckSkill,
  type ExamStage,
  type SkillCheckInProgress,
  type SkillCheckResult,
  type StageExamPaperResult,
  type StageExamResult,
} from '../src/index';
import { plainStore } from './fakes';

describe('constants and enums', () => {
  test('match the SIELE and DELE specifications', () => {
    expect(SIELE_MAX_SKILL_POINTS).toBe(250);
    expect(SIELE_OBJECTIVE_ITEM_COUNT).toBe(38);
    expect(STAGE_EXAM_PAPER_MAX_POINTS).toBe(25);
    expect(STAGE_EXAM_GROUP_MAX_POINTS).toBe(50);
    expect(STAGE_EXAM_GROUP_PASS_POINTS).toBe(30);
  });

  test('the enums are the Dart names in Dart order', () => {
    expect(CHECK_KINDS).toEqual(['levelCheck', 'stageExam']);
    expect(STAGE_EXAM_GROUPS).toEqual(['readingWriting', 'listeningSpeaking']);
    expect(CHECK_SKILLS).toEqual(['reading', 'listening', 'writing', 'speaking']);
    expect(CHECK_LEVELS).toEqual(['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1', 'c2']);
    expect(CHECK_TASK_KINDS).toEqual([
      'threeOptions',
      'match',
      'fillGap',
      'optionBank',
      'pictureOptions',
      'writtenAnswer',
      'spokenAnswer',
    ]);
  });

  test('ExamStage is every level but belowA1', () => {
    expectTypeOf<ExamStage>().toEqualTypeOf<'a1' | 'a2' | 'b1' | 'b2' | 'c1' | 'c2'>();
  });

  test('a skill belongs to its DELE group', () => {
    expect(checkSkillExamGroup('reading')).toBe('readingWriting');
    expect(checkSkillExamGroup('writing')).toBe('readingWriting');
    expect(checkSkillExamGroup('listening')).toBe('listeningSpeaking');
    expect(checkSkillExamGroup('speaking')).toBe('listeningSpeaking');
  });
});

describe('levels', () => {
  test('codes, stage codes and ranks', () => {
    expect(checkLevelCefrCode('belowA1')).toBeNull();
    expect(checkLevelStageCode('belowA1')).toBe('A1');
    expect(isStageLevel('belowA1')).toBe(false);
    const codes = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
    CHECK_LEVELS.filter(isStageLevel).forEach((level, i) => {
      expect(checkLevelCefrCode(level)).toBe(codes[i]);
      expect(checkLevelStageCode(level)).toBe(codes[i]);
      expect(isStageLevel(level)).toBe(true);
    });
    expect(CHECK_LEVELS.map(checkLevelRank)).toEqual([0, 1, 2, 3, 4, 5, 6]);
  });

  test('tryParseCheckLevel is forgiving about case, space, "_" and "-"', () => {
    const parse: [string | null | undefined, CheckLevel | null][] = [
      ['belowA1', 'belowA1'],
      ['  below_a1 ', 'belowA1'],
      ['BELOW-A1', 'belowA1'],
      ['Below A1', 'belowA1'],
      [' a1 ', 'a1'],
      ['A2', 'a2'],
      ['b-1', 'b1'],
      ['B_2', 'b2'],
      ['c1', 'c1'],
      ['C2', 'c2'],
      [null, null],
      [undefined, null],
      ['', null],
      ['C3', null],
      ['a 1 b', null],
    ];
    for (const [raw, expected] of parse) expect(tryParseCheckLevel(raw)).toBe(expected);
  });

  test('tryParseStageLevel never gives belowA1', () => {
    expect(tryParseStageLevel('below_a1')).toBeNull();
    expect(tryParseStageLevel('belowa1')).toBeNull();
    expect(tryParseStageLevel(null)).toBeNull();
    expect(tryParseStageLevel('a1')).toBe('a1');
    expect(tryParseStageLevel('B2')).toBe('b2');
    expect(tryParseStageLevel('c2')).toBe('c2');
  });

  test('checkLevelFromStageSlug takes only the exact lowercase slug', () => {
    for (const slug of ['a1', 'a2', 'b1', 'b2', 'c1', 'c2'] as const) {
      expect(checkLevelFromStageSlug(slug)).toBe(slug);
    }
    for (const bad of ['belowA1', 'A1', 'a-1', 'a_1', ' a1 ', '', null, undefined]) {
      expect(checkLevelFromStageSlug(bad)).toBeNull();
    }
  });
});

describe('sieleLevelForPoints', () => {
  const thresholds: Record<CheckSkill, number[]> = {
    reading: [33, 66, 118, 178, 217],
    listening: [33, 66, 112, 164, 211],
    writing: [34, 69, 104, 167, 215],
    speaking: [40, 76, 125, 176, 215],
  };
  const bands: CheckLevel[] = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1'];

  test.each(CHECK_SKILLS)('matches every band boundary for %s', (skill) => {
    thresholds[skill].forEach((point, i) => {
      expect(sieleLevelForPoints(skill, point - 1)).toBe(bands[i]);
      expect(sieleLevelForPoints(skill, point - 0.5)).toBe(bands[i]);
      expect(sieleLevelForPoints(skill, point)).toBe(bands[i + 1]);
    });
    expect(sieleLevelForPoints(skill, 0)).toBe('belowA1');
    expect(sieleLevelForPoints(skill, 250)).toBe('c1');
  });

  test('rejects out-of-range points with RangeError and NaN or infinity with TypeError', () => {
    expect(() => sieleLevelForPoints('reading', -1)).toThrow(RangeError);
    expect(() => sieleLevelForPoints('reading', 250.1)).toThrow(RangeError);
    expect(() => sieleLevelForPoints('reading', Number.NaN)).toThrow(TypeError);
    expect(() => sieleLevelForPoints('reading', Number.POSITIVE_INFINITY)).toThrow(TypeError);
    expect(() => sieleLevelForPoints('reading', Number.NEGATIVE_INFINITY)).toThrow(TypeError);
  });
});

describe('sielePointsFromCorrect', () => {
  test('rounds objective counts out of 38 to 0..250', () => {
    const expected: [number, number][] = [
      [0, 0],
      [1, 7],
      [2, 13],
      [12, 79],
      [18, 118],
      [19, 125],
      [20, 132],
      [38, 250],
    ];
    for (const [correct, points] of expected) expect(sielePointsFromCorrect(correct)).toBe(points);
    expect(sielePointsFromCorrect(5, 10)).toBe(125);
  });

  test('rejects counts out of range with RangeError and non-integers with TypeError', () => {
    expect(() => sielePointsFromCorrect(-1)).toThrow(RangeError);
    expect(() => sielePointsFromCorrect(39)).toThrow(RangeError);
    expect(() => sielePointsFromCorrect(0, 0)).toThrow(RangeError);
    expect(() => sielePointsFromCorrect(0, -5)).toThrow(RangeError);
    expect(() => sielePointsFromCorrect(1.5)).toThrow(TypeError);
    expect(() => sielePointsFromCorrect(Number.NaN)).toThrow(TypeError);
    expect(() => sielePointsFromCorrect(1, 2.5)).toThrow(TypeError);
  });
});

describe('placementStageForSkills', () => {
  const every = (level: CheckLevel) => new Map(CHECK_SKILLS.map((skill) => [skill, level]));

  test('places one stage above the lowest across all four skills; a missing skill counts as belowA1', () => {
    expect(placementStageForSkills(new Map())).toBe('a1');
    expect(
      placementStageForSkills(
        new Map<CheckSkill, CheckLevel>([
          ['reading', 'c1'],
          ['listening', 'b2'],
          ['writing', 'b1'],
        ]),
      ),
    ).toBe('a1');
    expect(
      placementStageForSkills(
        new Map<CheckSkill, CheckLevel>([
          ['reading', 'c1'],
          ['listening', 'b1'],
          ['writing', 'belowA1'],
          ['speaking', 'a2'],
        ]),
      ),
    ).toBe('a1');
    expect(
      placementStageForSkills(
        new Map<CheckSkill, CheckLevel>([
          ['reading', 'b1'],
          ['listening', 'a2'],
          ['writing', 'a1'],
          ['speaking', 'a1'],
        ]),
      ),
    ).toBe('a2');
    const next: [CheckLevel, ExamStage][] = [
      ['a1', 'a2'],
      ['a2', 'b1'],
      ['b1', 'b2'],
      ['b2', 'c1'],
      ['c1', 'c2'],
      ['c2', 'c2'],
    ];
    for (const [level, stage] of next) expect(placementStageForSkills(every(level))).toBe(stage);
  });

  test('is clamped to maxStage', () => {
    expect(placementStageForSkills(every('b2'), 'b2')).toBe('b2');
    expect(placementStageForSkills(every('c2'), 'a1')).toBe('a1');
  });

  test('rejects maxStage belowA1', () => {
    expect(() => placementStageForSkills(new Map(), 'belowA1')).toThrow(TypeError);
  });
});

function skillResult(
  skill: CheckSkill,
  points: number,
  level: CheckLevel,
  completedAtMs = 0,
): SkillCheckResult {
  return { skill, points, level, completedAtMs };
}

describe('keepBetterSkillResult', () => {
  const a1Low = skillResult('reading', 40, 'a1', 1000);
  const a1Equal = skillResult('reading', 40, 'a1', 2000);
  const a1High = skillResult('reading', 55, 'a1', 3000);
  const a2 = skillResult('reading', 70, 'a2', 4000);

  test('never lowers the level and prefers a higher or equal candidate at the same level', () => {
    expect(keepBetterSkillResult(null, a1Low)).toBe(a1Low);
    expect(keepBetterSkillResult(a1Low, a2)).toBe(a2);
    expect(keepBetterSkillResult(a2, a1High)).toBe(a2);
    expect(keepBetterSkillResult(a1Low, a1High)).toBe(a1High);
    expect(keepBetterSkillResult(a1High, a1Low)).toBe(a1High);
    expect(keepBetterSkillResult(a1Low, a1Equal)).toBe(a1Equal);
  });

  test('keeps the level as stored, not as the points would give', () => {
    const odd = skillResult('reading', 10, 'b1');
    expect(keepBetterSkillResult(a2, odd)).toBe(odd);
  });

  test('throws on mismatched skills', () => {
    expect(() => keepBetterSkillResult(a1Low, skillResult('listening', 80, 'a1'))).toThrow(
      /Cannot compare reading with listening/,
    );
    expect(() => keepBetterSkillResult(a1Low, skillResult('listening', 80, 'a1'))).toThrow(TypeError);
  });
});

function paper(skill: CheckSkill, points: number, maxPoints = 25): StageExamPaperResult {
  return { skill, points, maxPoints };
}

function examResult(
  points: readonly [number, number, number, number],
  groupPassThreshold = 30,
): StageExamResult {
  return {
    stage: 'a1',
    reading: paper('reading', points[0]),
    writing: paper('writing', points[1]),
    listening: paper('listening', points[2]),
    speaking: paper('speaking', points[3]),
    completedAtMs: 1,
    groupPassThreshold,
  };
}

describe('stageExamResultPassed', () => {
  test('both groups must meet the threshold in the same sitting', () => {
    expect(stageExamResultPassed(examResult([15, 15, 15, 15]))).toBe(true);
    expect(stageExamResultPassed(examResult([25, 25, 5, 24]))).toBe(false);
    expect(stageExamResultPassed(examResult([5, 24, 25, 25]))).toBe(false);
    expect(stageExamResultPassed(examResult([14.5, 15, 15, 15]))).toBe(false);
    expect(stageExamResultPassed(examResult([14.5, 15.5, 15, 15]))).toBe(true);
    expect(stageExamResultPassed(examResult([0, 0, 0, 0], 0))).toBe(true);
    expect(stageExamResultPassed(examResult([20, 20, 20, 20], 40))).toBe(true);
    expect(stageExamResultPassed(examResult([20, 19, 20, 20], 40))).toBe(false);
  });
});

// A small in-memory CheckProgressStore with the semantics of PalabrasStore.
function checkMembers(): CheckProgressStore {
  const results = new Map<CheckSkill, SkillCheckResult>();
  const checkpoints = new Map<CheckSkill, SkillCheckInProgress>();
  const exams: StageExamResult[] = [];
  const store: CheckProgressStore = {
    get skillCheckResults() {
      return results;
    },
    skillCheckResult: (skill) => results.get(skill) ?? null,
    saveSkillCheckResult: (result) => void results.set(result.skill, result),
    skillCheckInProgress: (skill) => checkpoints.get(skill) ?? null,
    saveSkillCheckInProgress: (progress) => void checkpoints.set(progress.skill, progress),
    clearSkillCheckInProgress: (skill) => void checkpoints.delete(skill),
    get stageExamResults() {
      return exams;
    },
    latestStageExamResult: (stage) => exams.findLast((result) => result.stage === stage) ?? null,
    stageExamPassed: (stage) =>
      exams.some((result) => result.stage === stage && stageExamResultPassed(result)),
    saveStageExamResult: (result) => void exams.push(result),
  };
  return store;
}

function checkStore() {
  return Object.assign(plainStore(), checkMembers());
}

// A store with every member of the capability but one.
function checkStoreWithout(member: keyof CheckProgressStore) {
  const descriptors = Object.getOwnPropertyDescriptors(checkMembers());
  Reflect.deleteProperty(descriptors, member);
  return Object.defineProperties(plainStore(), descriptors);
}

describe('the CheckProgressStore capability', () => {
  const checkpoint: SkillCheckInProgress = {
    skill: 'reading',
    testId: 't',
    taskIndex: 1,
    itemIndex: 2,
    answers: { q1: 'a' },
    elapsedSeconds: 3,
    startedAtMs: 4,
    updatedAtMs: 5,
  };

  test('a store with every member supports it, one without does not', () => {
    expect(supportsCheckProgressStore(checkStore())).toBe(true);
    expect(supportsCheckProgressStore(plainStore())).toBe(false);
    const members: (keyof CheckProgressStore)[] = [
      'skillCheckResults',
      'skillCheckResult',
      'saveSkillCheckResult',
      'skillCheckInProgress',
      'saveSkillCheckInProgress',
      'clearSkillCheckInProgress',
      'stageExamResults',
      'latestStageExamResult',
      'stageExamPassed',
      'saveStageExamResult',
    ];
    for (const member of members) {
      expect(supportsCheckProgressStore(checkStoreWithout(member))).toBe(false);
    }
  });

  test('a legacy store gets safe defaults for reads', () => {
    const store = plainStore();
    expect(skillCheckResults(store).size).toBe(0);
    expect(skillCheckResult(store, 'reading')).toBeNull();
    expect(skillCheckInProgress(store, 'reading')).toBeNull();
    expect(stageExamResults(store)).toEqual([]);
    expect(latestStageExamResult(store, 'a1')).toBeNull();
    expect(stageExamPassed(store, 'a1')).toBe(false);
    expect(checkPlacementStage(store)).toBeNull();
  });

  test('a legacy store throws UnsupportedCapabilityError on every write and delete', () => {
    const store = plainStore();
    const writes = [
      () => {
        saveSkillCheckResult(store, skillResult('reading', 1, 'belowA1'));
      },
      () => {
        saveSkillCheckInProgress(store, checkpoint);
      },
      () => {
        clearSkillCheckInProgress(store, 'reading');
      },
      () => {
        saveStageExamResult(store, examResult([1, 1, 1, 1]));
      },
    ];
    for (const write of writes) expect(write).toThrow(UnsupportedCapabilityError);
  });

  test('a store with the capability reads and writes through the free functions', () => {
    const store = checkStore();
    const result = skillResult('reading', 120, 'a2', 9);
    saveSkillCheckResult(store, result);
    expect(skillCheckResult(store, 'reading')).toBe(result);
    expect(skillCheckResults(store).get('reading')).toBe(result);

    saveSkillCheckInProgress(store, checkpoint);
    expect(skillCheckInProgress(store, 'reading')).toBe(checkpoint);
    clearSkillCheckInProgress(store, 'reading');
    expect(skillCheckInProgress(store, 'reading')).toBeNull();

    const failed = examResult([5, 5, 5, 5]);
    const passed = examResult([20, 20, 20, 20]);
    saveStageExamResult(store, failed);
    expect(stageExamPassed(store, 'a1')).toBe(false);
    saveStageExamResult(store, passed);
    expect(stageExamResults(store)).toEqual([failed, passed]);
    expect(latestStageExamResult(store, 'a1')).toBe(passed);
    expect(latestStageExamResult(store, 'a2')).toBeNull();
    expect(stageExamPassed(store, 'a1')).toBe(true);
  });

  test('the placement stage is there only once all four skills are checked', () => {
    const store = checkStore();
    const levels: [CheckSkill, CheckLevel][] = [
      ['reading', 'b1'],
      ['listening', 'a2'],
      ['writing', 'a1'],
    ];
    for (const [skill, level] of levels) {
      saveSkillCheckResult(store, skillResult(skill, 100, level));
      expect(checkPlacementStage(store)).toBeNull();
    }
    saveSkillCheckResult(store, skillResult('speaking', 100, 'a1'));
    expect(checkPlacementStage(store)).toBe('a2');
    saveSkillCheckResult(store, skillResult('writing', 100, 'belowA1'));
    expect(checkPlacementStage(store)).toBe('a1');
  });
});
