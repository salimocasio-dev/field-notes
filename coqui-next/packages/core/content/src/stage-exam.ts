import {
  freezeJson, isObject, list, nonempty, object, readJson, readOptionalJson,
  relativePath, segment, strings, type Fields, type ReadText,
} from './read-text';

const SKILLS = ['reading', 'listening', 'writing', 'speaking'] as const;
type ExamSkill = (typeof SKILLS)[number];

export interface StageExamClip {
  readonly clipId: string;
  readonly taskId: string | null;
  readonly spokenText: string | null;
  readonly recorded: boolean;
  readonly audioPath: string | null;
  readonly startMs: number | null;
  readonly endMs: number | null;
  readonly isSoundTest: boolean;
}

export interface LoadedStageExam {
  readonly test: Fields;
  readonly scripts: Fields;
  readonly audioManifest: Fields | null;
  readonly clips: Readonly<Record<string, StageExamClip>>;
  readonly soundTestClipId: string | null;
  readonly requiredClipIds: readonly string[];
  readonly missingRecordedClipIds: readonly string[];
  readonly picturePaths: Readonly<Record<string, string>>;
}

interface TaskLink {
  readonly skill: ExamSkill;
  readonly items: ReadonlyMap<string, Fields>;
}

interface ClipLink {
  readonly taskId: string;
  readonly itemId: string | null;
}

function entries(value: unknown, path: string): readonly Fields[] {
  return list(value, path).map((row) => object(row, path));
}

function keyed(value: unknown, path: string): Map<string, Fields> {
  const byId = new Map<string, Fields>();
  for (const row of entries(value ?? [], path)) {
    const id = nonempty(row['id'], `${path}.id`);
    if (byId.has(id)) throw new TypeError(`${path} has duplicate ID ${id}`);
    byId.set(id, row);
  }
  return byId;
}

function integer(value: unknown, min: number, path: string): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < min) {
    throw new TypeError(`${path} must be an integer >= ${String(min)}`);
  }
  return value;
}

function collectExamLinks(test: Fields, stage: string) {
  const tasks = new Map<string, TaskLink>();
  const references = new Map<string, ClipLink>();
  const pictures = new Map<string, string>();
  let requiresAudioCheck = false;
  const visit = (row: Fields, taskId: string, itemId: string | null = null): void => {
    const clip = row['clipId'];
    if (clip !== undefined && clip !== null) {
      const id = segment(clip, `${taskId}.clipId`);
      const prior = references.get(id);
      if (prior !== undefined && (prior.taskId !== taskId || prior.itemId !== itemId)) {
        throw new TypeError(`Clip ${id} belongs to multiple exam items or tasks`);
      }
      references.set(id, { taskId, itemId });
    }
    const picture = row['picture'];
    if (picture !== undefined && picture !== null) {
      const path = relativePath(picture, 'exam picture');
      if (!/^word_assets\/[a-z0-9][a-z0-9_-]*\.png$/u.test(path)) {
        throw new TypeError(`Invalid exam picture: ${path}`);
      }
      pictures.set(path, `historia/libros/${path}`);
    }
  };

  const papers = entries(test['papers'], 'exam papers');
  if (papers.length !== SKILLS.length) throw new TypeError('Stage exam requires four papers');
  for (const [index, skill] of SKILLS.entries()) {
    const paper = papers[index];
    if (paper === undefined || paper['skill'] !== skill) throw new TypeError(`Missing exam paper ${skill}`);
    integer(paper['timeLimitSeconds'], 1, `${skill}.timeLimitSeconds`);
    requiresAudioCheck ||= paper['requiresAudioCheck'] === true;
    const taskRows = entries(paper['tasks'], `${skill}.tasks`);
    if (stage === 'a1' && taskRows.length !== [4, 4, 2, 3][index]) {
      throw new TypeError(`Incorrect DELE A1 task count in ${skill}`);
    }
    let points = 0;
    let scored = 0;
    const objective = skill === 'reading' || skill === 'listening';
    for (const task of taskRows) {
      const taskId = segment(task['id'], 'exam task ID');
      if (tasks.has(taskId)) throw new TypeError(`Duplicate task ID ${taskId}`);
      const items = keyed(task['items'], `${taskId}.items`);
      const passages = keyed(task['passages'], `${taskId}.passages`);
      const sharedOptions = keyed(task['sharedOptions'], `${taskId}.sharedOptions`);
      tasks.set(taskId, { skill, items });
      visit(task, taskId);
      for (const row of [...passages.values(), ...sharedOptions.values()]) visit(row, taskId);
      for (const [itemId, item] of items) {
        visit(item, taskId, itemId);
        const passage = item['passageId'];
        if (passage != null) {
          const passageId = nonempty(passage, `${itemId}.passageId`);
          if (!passages.has(passageId)) throw new TypeError(`Unknown passage ${passageId} in ${itemId}`);
        }
        const options = keyed(item['options'], `${itemId}.options`);
        for (const option of options.values()) visit(option, taskId);
        const answer = object(item['answerKey'], `${itemId}.answerKey`);
        const ids = new Set([
          ...(answer['correctOptionId'] == null ? [] : [nonempty(answer['correctOptionId'], 'correct option')]),
          ...strings(answer['correctOptionIds'] ?? [], 'correct options'),
        ]);
        if (objective && ids.size === 0) throw new TypeError(`Missing answer option in ${itemId}`);
        for (const id of ids) {
          const available = options.size > 0 ? options : sharedOptions;
          if (!available.has(id)) throw new TypeError(`Unknown answer option ${id} in ${itemId}`);
        }
        const example = item['isExample'] === true;
        const itemPoints = item['points'] ?? (example ? 0 : 1);
        if (typeof itemPoints !== 'number' || !Number.isFinite(itemPoints) || itemPoints < 0) {
          throw new TypeError(`${itemId}.points must be non-negative`);
        }
        if (example && itemPoints !== 0) throw new TypeError(`Scored example in ${itemId}`);
        points += itemPoints;
        if (!example && itemPoints > 0) scored++;
      }
    }
    if (objective && (points !== paper['maxPoints'] || (stage === 'a1' && scored !== 25))) {
      throw new TypeError(`Incorrect scored total in ${skill}`);
    }
  }
  return { tasks, references, pictures, requiresAudioCheck };
}

function clipRows(file: Fields, name: string): readonly Fields[] {
  const rows = file['clips'];
  if (!isObject(rows)) return entries(rows, `${name}.clips`);
  return Object.entries(rows).map(([clipId, value]) => {
    const row = object(value, `${name}.clips.${clipId}`);
    if (row['clipId'] != null && row['clipId'] !== clipId) {
      throw new TypeError(`Mismatched clip ID in ${name}.clips.${clipId}`);
    }
    return { ...row, clipId };
  });
}

function clipIndex(file: Fields, name: string, test: Fields, links: ReturnType<typeof collectExamLinks>) {
  if (file['schemaVersion'] !== 1 || file['testId'] !== test['id'] || file['languageCode'] !== test['languageCode']) {
    throw new TypeError(`${name} does not match this stage exam`);
  }
  const index = new Map<string, Fields>();
  for (const row of clipRows(file, name)) {
    const id = segment(row['clipId'], `${name}.clipId`);
    if (index.has(id)) throw new TypeError(`Duplicate clip ${id} in ${name}`);
    const ref = links.references.get(id);
    const sound = row['isSoundTest'] === true || row['paperSkill'] === 'sound_test' || row['level'] === 'sound_test';
    const taskId = row['taskId'] ?? ref?.taskId;
    if (sound) {
      if (taskId != null) throw new TypeError(`Sound test clip ${id} references a task`);
    } else {
      const task = links.tasks.get(nonempty(taskId, `${id}.taskId`));
      if (task === undefined || (ref !== undefined && ref.taskId !== taskId) ||
          (row['paperSkill'] != null && row['paperSkill'] !== task.skill)) {
        throw new TypeError(`Invalid task link for ${id}`);
      }
      const itemId = row['itemId'];
      if (itemId != null && (!task.items.has(nonempty(itemId, `${id}.itemId`)) ||
        (ref !== undefined && ref.itemId !== itemId))) {
        throw new TypeError(`Invalid item link for ${id}`);
      }
    }
    index.set(id, row);
  }
  return index;
}

export class StageExamLoader {
  readonly #read: ReadText;

  constructor(readText: ReadText) {
    this.#read = readText;
  }

  async load(language: string, stage = 'a1', form = 'form1'): Promise<LoadedStageExam> {
    segment(language, 'exam language');
    segment(stage, 'exam stage');
    segment(form, 'exam form');
    const stem = `content/check/${language}/stage_exam_${stage}_${form}`;
    const [testValue, scriptValue, manifestValue] = await Promise.all([
      readJson(this.#read, `${stem}.json`),
      readJson(this.#read, `${stem}_scripts.json`),
      readOptionalJson(this.#read, `${stem}_audio_manifest.json`),
    ]);
    const test = object(testValue, 'stage exam');
    const scripts = object(scriptValue, 'exam scripts');
    const audioManifest = manifestValue === undefined ? null : object(manifestValue, 'exam audio manifest');
    if (test['kind'] !== 'stageExam' || test['languageCode'] !== language || test['stage'] !== stage) {
      throw new TypeError('Exam format, language or stage mismatch');
    }
    segment(test['id'], 'stage exam ID');
    const links = collectExamLinks(test, stage);
    const scriptClips = clipIndex(scripts, 'exam scripts', test, links);
    const manifestClips = audioManifest === null ? new Map<string, Fields>()
      : clipIndex(audioManifest, 'exam audio manifest', test, links);
    const clips = new Map<string, StageExamClip>();
    let soundTestClipId: string | null = null;
    for (const id of new Set([...scriptClips.keys(), ...manifestClips.keys()])) {
      const script = scriptClips.get(id);
      const manifest = manifestClips.get(id);
      const row = { ...script, ...manifest };
      const taskId = row['taskId'] ?? links.references.get(id)?.taskId;
      const isSoundTest = row['isSoundTest'] === true || row['paperSkill'] === 'sound_test' || row['level'] === 'sound_test';
      if (isSoundTest) {
        if (soundTestClipId !== null) throw new TypeError('Duplicate exam sound test');
        soundTestClipId = id;
      }
      const path = row['audioPath'] == null ? null : relativePath(row['audioPath'], `${id}.audioPath`);
      const recorded = manifest === undefined
        ? (script?.['recorded'] ?? scripts['recorded']) === true
        : (manifest['recorded'] ?? audioManifest?.['recorded']) === true;
      const start = row['startMs'] == null ? null : integer(row['startMs'], 0, `${id}.startMs`);
      const end = row['endMs'] == null ? null : integer(row['endMs'], 1, `${id}.endMs`);
      if (recorded && (path === null || end === null || end <= (start ?? 0))) {
        throw new TypeError(`Recorded exam clip ${id} needs an audio path and valid timing`);
      }
      const spoken = script?.['spokenText'] ?? row['spokenText'];
      if (script?.['spokenText'] != null && manifest?.['spokenText'] != null &&
          script['spokenText'] !== manifest['spokenText']) {
        throw new TypeError(`Recorded exam clip ${id} has mismatched spoken text`);
      }
      clips.set(id, {
        clipId: id, taskId: typeof taskId === 'string' ? taskId : null,
        spokenText: spoken == null ? null : nonempty(spoken, `${id}.spokenText`),
        recorded, audioPath: recorded && path !== null ? `content/check/${language}/${path}` : null,
        startMs: start, endMs: end, isSoundTest,
      });
    }
    for (const id of links.references.keys()) {
      if (!clips.has(id)) throw new TypeError(`Missing exam clip ${id}`);
    }
    if (links.requiresAudioCheck && soundTestClipId === null) throw new TypeError('Missing exam sound test');
    const requiredClipIds = [
      ...(links.requiresAudioCheck && soundTestClipId !== null ? [soundTestClipId] : []),
      ...links.references.keys(),
    ];
    return freezeJson({
      test, scripts, audioManifest, clips: Object.fromEntries(clips), soundTestClipId,
      requiredClipIds, missingRecordedClipIds: requiredClipIds.filter((id) => clips.get(id)?.recorded !== true),
      picturePaths: Object.fromEntries(links.pictures),
    });
  }
}
