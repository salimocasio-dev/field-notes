import { describe, expect, expectTypeOf, test } from 'vitest';
import {
  CHECK_LEVELS,
  isStageExamRoute,
  stageExamRoute,
  type AppRoute,
  type ExamStage,
  type StageExamRoute,
} from '../src/index';

describe('the stage exam route', () => {
  test('is a plain object with the Dart class name as its type', () => {
    expect(stageExamRoute('b1')).toEqual({ type: 'stageExamRoute', stage: 'b1' });
    expectTypeOf(stageExamRoute).parameter(0).toEqualTypeOf<ExamStage>();
    expectTypeOf(stageExamRoute('a1')).toEqualTypeOf<StageExamRoute>();
  });

  test('is not a member of the AppRoute union', () => {
    expectTypeOf<StageExamRoute>().not.toExtend<AppRoute>();
  });

  test('is recognised for every stage and no other level or type', () => {
    for (const level of CHECK_LEVELS) {
      const route: { readonly type: string; readonly stage?: string } = {
        type: 'stageExamRoute',
        stage: level,
      };
      expect(isStageExamRoute(route)).toBe(level !== 'belowA1');
    }
    expect(isStageExamRoute({ type: 'levelCheckRoute' })).toBe(false);
    expect(isStageExamRoute({ type: 'stageExamRoute' })).toBe(false);
    expect(isStageExamRoute({ type: 'stageExamRoute', stage: 'A1' } as { type: string })).toBe(false);
    expect(isStageExamRoute({ type: 'stageExamRoute', stage: 3 } as { type: string })).toBe(false);
  });

  test('narrows an AppRoute | StageExamRoute', () => {
    const route = stageExamRoute('c2') as AppRoute | StageExamRoute;
    if (isStageExamRoute(route)) expect(route.stage).toBe('c2');
    else throw new Error('expected a stage exam route');
  });
});
