// parseCheckTest (the Flutter JSON of a level check or a stage exam), the content helpers and
// the course capability. The two real forms are read from test/fixtures/check (byte copies of content/check/es).
import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';
import {
  CHECK_SKILLS,
  checkPaperFor,
  checkSoundTestClipIdOf,
  levelCheckOf,
  parseCheckTest,
  scoredCheckItems,
  stageExamOf,
  supportsCheckCatalog,
  type CheckLevel,
  type CheckSkill,
  type CheckTest,
  type CheckTask,
  type CheckTaskKind,
} from '../src/index';
import { must, plainCourse } from './fakes';

type Json = Record<string, unknown>;

const LEVEL_FORM = new URL('./fixtures/check/level_check_form1.json', import.meta.url);
const EXAM_FORM = new URL('./fixtures/check/stage_exam_a1_form1.json', import.meta.url);

function realForm(path: URL): unknown {
  return JSON.parse(readFileSync(path, 'utf8')) as unknown;
}

function item(id: string, extra: Json = {}): Json {
  return {
    id,
    prompt: `Prompt ${id}`,
    options: [
      { id: `${id}-a`, text: 'A' },
      { id: `${id}-b`, text: 'B' },
    ],
    answerKey: { correctOptionId: `${id}-a` },
    ...extra,
  };
}

const OPEN: Partial<Record<CheckSkill, CheckTaskKind>> = {
  writing: 'writtenAnswer',
  speaking: 'spokenAnswer',
};

function task(skill: CheckSkill, id: string, extra: Json = {}): Json {
  const open = OPEN[skill];
  return {
    id,
    number: 1,
    kind: open ?? 'threeOptions',
    title: `Task ${id}`,
    instructions: 'Do it',
    items: [
      open === undefined
        ? item(`${id}-i1`)
        : { id: `${id}-i1`, prompt: 'Say it', answerKey: { minWords: 1, maxWords: 5 } },
    ],
    ...extra,
  };
}

function paper(skill: CheckSkill, maxPoints: number, tasks = 1, extra: Json = {}): Json {
  return {
    id: `p-${skill}`,
    skill,
    timeLimitSeconds: 600,
    maxPoints,
    tasks: Array.from({ length: tasks }, (_, i) => task(skill, `${skill}-t${String(i + 1)}`)),
    ...extra,
  };
}

function levelJson(extra: Json = {}): Json {
  return {
    id: 'level',
    kind: 'levelCheck',
    languageCode: 'es',
    papers: CHECK_SKILLS.map((skill) => paper(skill, 250)),
    ...extra,
  };
}

function examJson(stage: string, counts = [4, 4, 2, 3], extra: Json = {}): Json {
  return {
    id: `exam-${stage}`,
    kind: 'stageExam',
    languageCode: 'es',
    stage,
    papers: CHECK_SKILLS.map((skill, i) => paper(skill, 25, counts[i])),
    ...extra,
  };
}

function withPaper(json: Json, skill: CheckSkill, change: (paper: Json) => void): Json {
  const copy = structuredClone(json);
  change(must((copy['papers'] as Json[]).find((entry) => entry['skill'] === skill)));
  return copy;
}

function withTask(json: Json, skill: CheckSkill, change: (task: Json) => void): Json {
  return withPaper(json, skill, (entry) => {
    change(must((entry['tasks'] as Json[])[0]));
  });
}

function withItem(json: Json, change: (item: Json) => void): Json {
  return withTask(json, 'reading', (entry) => {
    change(must((entry['items'] as Json[])[0]));
  });
}

// A multi-answer item counts once for each of its correct options.
function scoredPoints(tasks: readonly CheckTask[]): number {
  return tasks.reduce(
    (n, t) =>
      n +
      scoredCheckItems(t).reduce((m, i) => m + Math.max(1, i.answerKey.correctOptionIds.length), 0),
    0,
  );
}

describe('the real forms', () => {
  test('the level check reads, with its task counts and its 38 scored items per objective paper', () => {
    const test = parseCheckTest(realForm(LEVEL_FORM));
    expect(test.kind).toBe('levelCheck');
    expect(test.papers.map((entry) => entry.tasks.length)).toEqual([5, 6, 2, 5]);
    expect(test.papers.map((entry) => entry.maxPoints)).toEqual([250, 250, 250, 250]);
    for (const skill of ['reading', 'listening'] as const) {
      const entry = must(checkPaperFor(test, skill));
      expect(scoredPoints(entry.tasks)).toBe(38);
    }
  });

  test('the A1 stage exam reads as a stage exam of stage a1 with 25 scored items per objective paper', () => {
    const exam = parseCheckTest(realForm(EXAM_FORM));
    expect(exam.kind).toBe('stageExam');
    if (exam.kind !== 'stageExam') throw new Error('unreachable');
    expect(exam.stage).toBe('a1');
    expect(exam.papers.map((entry) => entry.tasks.length)).toEqual([4, 4, 2, 3]);
    for (const skill of ['reading', 'listening'] as const) {
      const entry = must(checkPaperFor(exam, skill));
      expect(scoredPoints(entry.tasks)).toBe(25);
    }
  });
});

describe('parseCheckTest, accepting', () => {
  test('a level check, with the defaults of an item, a task and a paper', () => {
    const parsed = parseCheckTest(levelJson());
    expect(parsed.kind).toBe('levelCheck');
    expect(parsed).not.toHaveProperty('stage');
    expect(parsed.id).toBe('level');
    expect(parsed.languageCode).toBe('es');
    const reading = must(checkPaperFor(parsed, 'reading'));
    expect(reading).toMatchObject({
      id: 'p-reading',
      timeLimitSeconds: 600,
      prepSeconds: 0,
      maxPoints: 250,
      requiresAudioCheck: false,
      allowsTaskNavigation: false,
    });
    const t = must(reading.tasks[0]);
    expect(t).toMatchObject({ maxPlays: 0, allowBackNavigation: false, passages: [], sharedOptions: [] });
    expect(t).not.toHaveProperty('targetLevel');
    const i = must(t.items[0]);
    expect(i).toMatchObject({ isExample: false, points: 1, selectCount: 1 });
    expect(i.answerKey).toEqual({
      correctOptionId: 'reading-t1-i1-a',
      correctOptionIds: [],
      requiredPoints: [],
      sampleAnswers: [],
    });
  });

  test('an A1 stage exam of 4, 4, 2 and 3 tasks, and later stages with any task counts', () => {
    const a1 = parseCheckTest(examJson('a1'));
    expect(a1).toMatchObject({ kind: 'stageExam', stage: 'a1' });
    const b1 = parseCheckTest(examJson('b1', [1, 1, 1, 1]));
    expect(b1).toMatchObject({ kind: 'stageExam', stage: 'b1' });
  });

  test('every optional field of a task, passage, option and answer key', () => {
    const json = withTask(levelJson(), 'reading', (entry) => {
      Object.assign(entry, {
        number: 3,
        kind: 'optionBank',
        targetLevel: 'a2',
        targetLevelMax: 'b1',
        clipId: 'clip1',
        maxPlays: 2,
        preReadSeconds: 5,
        prepSeconds: 6,
        responseSeconds: 7,
        choosePromptCount: 2,
        allowBackNavigation: true,
        passages: [{ id: 'pa', title: 'T', text: 'x', picture: 'p.png', clipId: 'c', points: ['one'] }],
        sharedOptions: [{ id: 'so', text: 'S', label: 'L', picture: 'q.png', clipId: 'c2' }],
      });
      Object.assign(must((entry['items'] as Json[])[0]), {
        passageId: 'pa',
        clipId: 'ic',
        picture: 'ip.png',
        selectCount: 2,
        points: 2.5,
        answerKey: {
          correctOptionId: 'reading-t1-i1-b',
          correctOptionIds: ['reading-t1-i1-a', 'reading-t1-i1-b'],
          requiredPoints: ['r'],
          sampleAnswers: ['s'],
          minWords: 2,
          maxWords: 9,
        },
      });
    });
    const t = must(must(checkPaperFor(parseCheckTest(json), 'reading')).tasks[0]);
    expect(t).toMatchObject({
      number: 3,
      kind: 'optionBank',
      targetLevel: 'a2',
      targetLevelMax: 'b1',
      clipId: 'clip1',
      maxPlays: 2,
      preReadSeconds: 5,
      prepSeconds: 6,
      responseSeconds: 7,
      choosePromptCount: 2,
      allowBackNavigation: true,
    });
    expect(t.passages[0]).toEqual({ id: 'pa', title: 'T', text: 'x', picture: 'p.png', clipId: 'c', points: ['one'] });
    expect(t.sharedOptions[0]).toEqual({ id: 'so', text: 'S', label: 'L', picture: 'q.png', clipId: 'c2' });
    expect(t.items[0]).toMatchObject({ passageId: 'pa', clipId: 'ic', picture: 'ip.png', selectCount: 2, points: 2.5 });
    expect(must(t.items[0]).answerKey).toMatchObject({ minWords: 2, maxWords: 9, requiredPoints: ['r'] });
  });

  test('an example item has 0 points and is not scored', () => {
    const json = withTask(levelJson(), 'reading', (entry) => {
      (entry['items'] as Json[]).unshift(item('ex', { isExample: true }));
    });
    const t = must(must(checkPaperFor(parseCheckTest(json), 'reading')).tasks[0]);
    expect(t.items.map((i) => [i.id, i.isExample, i.points])).toEqual([
      ['ex', true, 0],
      ['reading-t1-i1', false, 1],
    ]);
    expect(scoredCheckItems(t).map((i) => i.id)).toEqual(['reading-t1-i1']);
  });

  test('the answer of an option bank item may be in the task\'s shared options', () => {
    const json = withTask(levelJson(), 'reading', (entry) => {
      entry['sharedOptions'] = [{ id: 'x', text: 'X' }];
      const first = must((entry['items'] as Json[])[0]);
      first['options'] = [];
      first['answerKey'] = { correctOptionId: 'x' };
    });
    expect(() => parseCheckTest(json)).not.toThrow();
  });

  test('an unknown targetLevel is left out, not refused (as the check feature has always read it)', () => {
    const json = withTask(levelJson(), 'reading', (entry) => {
      entry['targetLevel'] = 'z9';
    });
    expect(must(checkPaperFor(parseCheckTest(json), 'reading')).tasks[0]).not.toHaveProperty('targetLevel');
  });

  test('a non-object row inside a list reads as an empty row and is refused for its missing id', () => {
    expect(() => parseCheckTest(withTask(levelJson(), 'reading', (t) => (t['items'] = [3])))).toThrow(
      TypeError,
    );
  });
});

describe('parseCheckTest, refusing', () => {
  const refused: [string, unknown][] = [
    ['null', null],
    ['a number', 3],
    ['an array', []],
    ['no id', levelJson({ id: undefined })],
    ['an empty id', levelJson({ id: '' })],
    ['a blank id', levelJson({ id: '  ' })],
    ['no languageCode', levelJson({ languageCode: undefined })],
    ['an unknown kind', levelJson({ kind: 'exam' })],
    ['no kind', levelJson({ kind: undefined })],
    ['papers that are not a list', levelJson({ papers: 'x' })],
    ['no papers', levelJson({ papers: [] })],
    ['three papers', levelJson({ papers: (levelJson()['papers'] as unknown[]).slice(1) })],
    ['a skill twice', levelJson({ papers: [0, 0, 1, 2].map((i) => (levelJson()['papers'] as unknown[])[i]) })],
    ['a level check with a paper not worth 250', levelJson({ papers: CHECK_SKILLS.map((s) => paper(s, s === 'reading' ? 100 : 250)) })],
    ['a stage exam with no stage', examJson('a1', undefined, { stage: undefined })],
    ['a stage exam of stage belowA1', examJson('belowA1')],
    ['a stage exam of an unknown stage', examJson('d1')],
    ['a stage exam of an uppercase stage', examJson('A1')],
    ['a stage exam with a paper not worth 25', examJson('b1', [1, 1, 1, 1], { papers: CHECK_SKILLS.map((s) => paper(s, s === 'reading' ? 10 : 25)) })],
    ['an A1 exam with other task counts', examJson('a1', [4, 4, 2, 4])],
    ['an A1 exam with 1, 1, 1, 1 tasks', examJson('a1', [1, 1, 1, 1])],
  ];

  test.each(refused)('%s', (_name, value) => {
    expect(() => parseCheckTest(value)).toThrow(TypeError);
  });

  const badPaper: [string, (p: Json) => void][] = [
    ['an unknown skill', (p) => (p['skill'] = 'dancing')],
    ['no tasks', (p) => (p['tasks'] = [])],
    ['a time limit of 0', (p) => (p['timeLimitSeconds'] = 0)],
    ['a time limit that is not a number', (p) => (p['timeLimitSeconds'] = '600')],
    ['a fractional time limit', (p) => (p['timeLimitSeconds'] = 1.5)],
    ['a negative prep time', (p) => (p['prepSeconds'] = -1)],
    ['no max points', (p) => delete p['maxPoints']],
    ['a max of 0', (p) => (p['maxPoints'] = 0)],
    ['a duplicate task id', (p) => ((p['tasks'] as Json[]).push(task('reading', 'reading-t1')))],
    [
      'an item id used in two tasks',
      (p) => ((p['tasks'] as Json[]).push(task('reading', 'reading-t2', { items: [item('reading-t1-i1')] }))),
    ],
    ['an open task in an objective paper', (p) => {
        must((p['tasks'] as Json[])[0])['kind'] = 'writtenAnswer';
      },
    ],
  ];

  test.each(badPaper)('a reading paper with %s', (_name, change) => {
    expect(() => parseCheckTest(withPaper(levelJson(), 'reading', change))).toThrow(TypeError);
  });

  test('an objective task in a writing or a speaking paper, and an open task of the other skill', () => {
    for (const skill of ['writing', 'speaking'] as const) {
      expect(() =>
        parseCheckTest(withTask(levelJson(), skill, (t) => (t['kind'] = 'threeOptions'))),
      ).toThrow(TypeError);
    }
    expect(() =>
      parseCheckTest(withTask(levelJson(), 'writing', (t) => (t['kind'] = 'spokenAnswer'))),
    ).toThrow(TypeError);
    expect(() =>
      parseCheckTest(withTask(levelJson(), 'speaking', (t) => (t['kind'] = 'writtenAnswer'))),
    ).toThrow(TypeError);
  });

  const badTask: [string, (t: Json) => void][] = [
    ['an unknown kind', (t) => (t['kind'] = 'dance')],
    ['no id', (t) => delete t['id']],
    ['number 0', (t) => (t['number'] = 0)],
    ['no title', (t) => delete t['title']],
    ['an empty instructions text', (t) => (t['instructions'] = '')],
    ['no items', (t) => (t['items'] = [])],
    ['only an example item', (t) => (t['items'] = [item('ex', { isExample: true })])],
    ['items that are not a list', (t) => (t['items'] = {})],
    ['a duplicate item id', (t) => (t['items'] = [item('a'), item('a')])],
    ['a duplicate passage id', (t) => (t['passages'] = [{ id: 'x' }, { id: 'x' }])],
    ['a duplicate shared option id', (t) => (t['sharedOptions'] = [{ id: 'x' }, { id: 'x' }])],
    ['a negative maxPlays', (t) => (t['maxPlays'] = -1)],
    ['a negative prepSeconds', (t) => (t['prepSeconds'] = -1)],
    ['a clipId that is empty', (t) => (t['clipId'] = '')],
    ['a clipId that is not a string', (t) => (t['clipId'] = 3)],
    ['an item naming a passage that is not there', (t) => (t['items'] = [item('a', { passageId: 'nope' })])],
    ['a duplicate option id in an item', (t) => (t['items'] = [item('a', { options: [{ id: 'o' }, { id: 'o' }], answerKey: { correctOptionId: 'o' } })])],
    ['an answer that is not among the options', (t) => (t['items'] = [item('a', { answerKey: { correctOptionId: 'zzz' } })])],
    ['no answer at all', (t) => (t['items'] = [item('a', { answerKey: {} })])],
    ['selectCount 0 on a choice item', (t) => (t['items'] = [item('a', { selectCount: 0 })])],
  ];

  test.each(badTask)('a reading task with %s', (_name, change) => {
    expect(() => parseCheckTest(withTask(levelJson(), 'reading', change))).toThrow(TypeError);
  });

  const badItem: [string, (i: Json) => void][] = [
    ['no id', (i) => delete i['id']],
    ['no prompt', (i) => delete i['prompt']],
    ['an empty prompt', (i) => (i['prompt'] = '')],
    ['negative points', (i) => (i['points'] = -1)],
    ['an example worth points', (i) => ((i['isExample'] = true), (i['points'] = 1))],
    ['a negative selectCount', (i) => (i['selectCount'] = -1)],
    ['a fractional selectCount', (i) => (i['selectCount'] = 1.5)],
    ['minWords above maxWords', (i) => (i['answerKey'] = { correctOptionId: 'reading-t1-i1-a', minWords: 5, maxWords: 2 })],
    ['a negative minWords', (i) => (i['answerKey'] = { correctOptionId: 'reading-t1-i1-a', minWords: -1 })],
    ['a repeated correct option id', (i) => (i['answerKey'] = { correctOptionIds: ['reading-t1-i1-a', 'reading-t1-i1-a'] })],
    ['an option with no id', (i) => (i['options'] = [{ text: 'x' }])],
    ['an option with an empty text', (i) => (i['options'] = [{ id: 'reading-t1-i1-a', text: '' }])],
  ];

  test.each(badItem)('a reading item with %s', (_name, change) => {
    expect(() => parseCheckTest(withItem(levelJson(), change))).toThrow(TypeError);
  });
});

describe('the helpers', () => {
  const parsed = parseCheckTest(levelJson());

  test('checkPaperFor gives the paper or null', () => {
    for (const skill of CHECK_SKILLS) expect(checkPaperFor(parsed, skill)?.skill).toBe(skill);
    const without: CheckTest = { ...parsed, papers: parsed.papers.filter((p) => p.skill !== 'reading') };
    expect(checkPaperFor(without, 'reading')).toBeNull();
  });
});

describe('the course capability', () => {
  const level = parseCheckTest(levelJson());
  const a1 = parseCheckTest(examJson('a1'));
  const b1 = parseCheckTest(examJson('b1', [1, 1, 1, 1]));
  const catalog = plainCourse({
    levelCheck: level,
    checkSoundTestClipId: 'sound',
    stageExam: (stage: CheckLevel) => (stage === 'a1' ? a1 : stage === 'b1' ? b1 : null),
  });

  test('a catalog without it has no check content', () => {
    const course = plainCourse();
    expect(supportsCheckCatalog(course)).toBe(false);
    expect(levelCheckOf(course)).toBeNull();
    expect(checkSoundTestClipIdOf(course)).toBeNull();
    expect(stageExamOf(course, 'a1')).toBeNull();
  });

  test('a catalog that has it gives its content', () => {
    expect(supportsCheckCatalog(catalog)).toBe(true);
    expect(levelCheckOf(catalog)).toBe(level);
    expect(checkSoundTestClipIdOf(catalog)).toBe('sound');
    expect(stageExamOf(catalog, 'a1')).toBe(a1);
    expect(stageExamOf(catalog, 'b1')).toBe(b1);
    expect(stageExamOf(catalog, 'c2')).toBeNull();
  });

  test('belowA1 has no exam, whatever the catalog says', () => {
    const greedy = plainCourse({
      levelCheck: null,
      checkSoundTestClipId: null,
      stageExam: () => a1,
    });
    expect(levelCheckOf(greedy)).toBeNull();
    expect(checkSoundTestClipIdOf(greedy)).toBeNull();
    expect(stageExamOf(greedy, 'belowA1')).toBeNull();
    expect(stageExamOf(greedy, 'a2')).toBe(a1);
  });

  test('a catalog with only some of the members does not have it', () => {
    expect(supportsCheckCatalog(plainCourse({ levelCheck: null }))).toBe(false);
    expect(supportsCheckCatalog(plainCourse({ levelCheck: null, checkSoundTestClipId: null }))).toBe(false);
  });
});
