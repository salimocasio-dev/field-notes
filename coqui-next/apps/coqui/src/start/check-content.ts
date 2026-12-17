import { StageExamLoader, type LoadedStageExam, type ReadText } from '@coqui/content';
import type { ClipInfo } from '@coqui/contracts';
import { parseCheckTest, type CheckPaper, type CheckTest } from '@coqui/feature-check';

// check_content.dart: the level check's and the stage exam's content, read at the start and handed
// to the check part. Spanish only. A test that cannot be read is left out and never fails the app.
// The level check is given only when every one of its papers can be sat: every clip it names is
// recorded, and so is the sound test. Otherwise there is none, and the check part shows its "not
// ready" page: a paper whose clips never play must not run its clock.
// A clip is recorded only when its manifest says so AND its own file is in the build: the build
// lists the recordings it really holds (`BuildFacts.checkRecordings`), by repository path.

/** The languages with a level check and stage exams under `content/check/`. */
const CHECK_LANGUAGES: ReadonlySet<string> = new Set(['es']);
const FORM = 'form1';

const checkPath = (language: string, file: string): string => `content/check/${language}/${file}`;

/** What the app gives the check part. */
export interface CheckContent {
  /** The level check, whole; null unless every paper of it can be sat. */
  readonly levelCheck: CheckTest | null;
  readonly levelSoundTestClipId: string | null;
  /** The A1 exam as its loader read it: a sitting needs every clip it names recorded. */
  readonly stageExam: LoadedStageExam | null;
  readonly stageSoundTestClipId: string | null;
  /** The recorded clips of the kept tests, by clip id; their urls are relative to the app's folder. */
  readonly clips: ReadonlyMap<string, ClipInfo>;
}

export const NO_CHECK_CONTENT: CheckContent = {
  levelCheck: null,
  levelSoundTestClipId: null,
  stageExam: null,
  stageSoundTestClipId: null,
  clips: new Map(),
};

/** The app's clip lookup: the Town's and the course's clip first, then the check's recorded clips. */
export function withCheckClips(
  before: (clipId: string) => ClipInfo | null,
  check: CheckContent,
): (clipId: string) => ClipInfo | null {
  return (clipId) => before(clipId) ?? check.clips.get(clipId) ?? null;
}

function clipIdsOf(paper: CheckPaper): string[] {
  const ids: (string | undefined)[] = [];
  for (const task of paper.tasks) {
    ids.push(task.clipId);
    for (const passage of task.passages) ids.push(passage.clipId);
    for (const option of task.sharedOptions) ids.push(option.clipId);
    for (const item of task.items) {
      ids.push(item.clipId);
      for (const option of item.options) ids.push(option.clipId);
    }
  }
  return ids.filter((id): id is string => id !== undefined);
}

/**
 * `test` with only the papers a learner can sit now, in their order. A paper stays when none of the
 * clips it names is in `missingClipIds` and, if it needs the sound test, the sound test exists and
 * is not missing. The level check is given only when this leaves every paper.
 */
export function playablePapersOnly(
  test: CheckTest,
  missingClipIds: ReadonlySet<string>,
  soundTestClipId: string | null,
): CheckTest {
  const soundOk = soundTestClipId !== null && !missingClipIds.has(soundTestClipId);
  const playable = (paper: CheckPaper): boolean =>
    (soundOk || !paper.requiresAudioCheck) &&
    !clipIdsOf(paper).some((id) => missingClipIds.has(id));
  return { ...test, papers: test.papers.filter(playable) };
}

interface Row {
  readonly [key: string]: unknown;
}

const isRow = (value: unknown): value is Row =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

async function readRow(read: ReadText, path: string): Promise<Row> {
  const value: unknown = JSON.parse(await read(path));
  if (!isRow(value)) throw new TypeError(`${path} is not an object`);
  return value;
}

/** The level check's recorded clips, from its audio manifest. */
function manifestClips(
  manifest: Row,
  scripts: Row | null,
  language: string,
  held: ReadonlySet<string>,
): { clips: Map<string, ClipInfo>; soundTestClipId: string | null } {
  const clips = new Map<string, ClipInfo>();
  let soundTestClipId: string | null = null;
  const topRecorded = manifest['recorded'];
  const spoken = new Map<string, string>();
  const scriptClips = scripts?.['clips'];
  if (Array.isArray(scriptClips)) {
    for (const row of scriptClips as unknown[]) {
      if (isRow(row) && typeof row['clipId'] === 'string' && typeof row['spokenText'] === 'string') {
        spoken.set(row['clipId'], row['spokenText']);
      }
    }
  }
  const rows = manifest['clips'];
  for (const row of Array.isArray(rows) ? (rows as unknown[]) : []) {
    if (!isRow(row) || typeof row['clipId'] !== 'string') continue;
    const { clipId } = row;
    if (row['isSoundTest'] === true || row['level'] === 'sound_test') soundTestClipId ??= clipId;
    const path = row['audioPath'];
    const start = typeof row['startMs'] === 'number' ? row['startMs'] : 0;
    const end = row['endMs'];
    const recorded = (row['recorded'] ?? topRecorded) === true;
    if (!recorded || typeof path !== 'string' || path.trim() === '') continue;
    if (typeof end !== 'number' || end <= start) continue;
    const url = checkPath(language, path.replace(/^\/+/u, ''));
    // The manifest says it is recorded; the build must hold that file too.
    if (!held.has(url)) continue;
    clips.set(clipId, {
      id: clipId,
      who: typeof row['speakerId'] === 'string' ? row['speakerId'] : '',
      text: spoken.get(clipId) ?? '',
      habla: null,
      startMs: start,
      endMs: end,
      url,
    });
  }
  return { clips, soundTestClipId };
}

interface LevelRead {
  readonly test: CheckTest;
  readonly soundTestClipId: string | null;
  readonly clips: ReadonlyMap<string, ClipInfo>;
}

async function readLevelCheck(
  read: ReadText,
  language: string,
  recordings: ReadonlySet<string>,
): Promise<LevelRead | null> {
  try {
    const test = parseCheckTest(await readRow(read, checkPath(language, `level_check_${FORM}.json`)));
    let scripts: Row | null = null;
    try {
      scripts = await readRow(read, checkPath(language, `level_check_${FORM}_scripts.json`));
    } catch {
      // The manifest is still read without scripts.
    }
    // A test the scripts call unrecorded has no manifest to ask for.
    const asked = recordings.size > 0 && scripts?.['recorded'] !== false;
    let clips = new Map<string, ClipInfo>();
    let sound: string | null = null;
    if (asked) {
      try {
        const found = manifestClips(
          await readRow(read, checkPath(language, 'audio_manifest.json')),
          scripts,
          language,
          recordings,
        );
        clips = found.clips;
        sound = found.soundTestClipId;
      } catch {
        // No readable manifest: no clip is recorded.
      }
    }
    // Every clip the test names that is not a playable recorded clip is missing; so is a sound
    // test that is not.
    const missing = new Set<string>();
    for (const paper of test.papers) {
      for (const id of clipIdsOf(paper)) if (!clips.has(id)) missing.add(id);
    }
    if (sound !== null && !clips.has(sound)) missing.add(sound);
    // The check feature needs all four papers, and a paper that cannot be sat must not be offered:
    // one paper that cannot leaves the whole level check out.
    if (
      (sound !== null && missing.has(sound)) ||
      playablePapersOnly(test, missing, sound).papers.length !== test.papers.length
    ) {
      return null;
    }
    return { test, soundTestClipId: sound, clips };
  } catch {
    return null;
  }
}

/** A reader that does not ask for the exam's audio manifest when its scripts say it is unrecorded. */
function examReader(read: ReadText, language: string, recordings: ReadonlySet<string>): ReadText {
  const stem = `stage_exam_a1_${FORM}`;
  const manifest = checkPath(language, `${stem}_audio_manifest.json`);
  const scriptsPath = checkPath(language, `${stem}_scripts.json`);
  return async (path) => {
    if (path !== manifest) return read(path);
    // A build with no recording at all has nothing the manifest could make recorded.
    if (recordings.size === 0) throw new Error(`${path} is not recorded`);
    try {
      if ((await readRow(read, scriptsPath))['recorded'] === false) {
        throw new Error(`${path} is not recorded`);
      }
    } catch (error) {
      if (error instanceof Error && error.message.endsWith('is not recorded')) throw error;
    }
    return read(path);
  };
}

/**
 * `exam` with each clip counted as recorded only when its file is in the build. The loader's result
 * is frozen, so this is a new object: a clip whose file is missing is not recorded, and a sitting
 * that needs it is not ready.
 */
function onlyHeldClips(exam: LoadedStageExam, held: ReadonlySet<string>): LoadedStageExam {
  const clips = Object.fromEntries(
    Object.entries(exam.clips).map(([id, clip]) => [
      id,
      clip.recorded && clip.audioPath !== null && !held.has(clip.audioPath)
        ? { ...clip, recorded: false, audioPath: null }
        : clip,
    ]),
  );
  return {
    ...exam,
    clips,
    missingRecordedClipIds: exam.requiredClipIds.filter((id) => clips[id]?.recorded !== true),
  };
}

async function readExam(
  read: ReadText,
  language: string,
  held: ReadonlySet<string>,
): Promise<LoadedStageExam | null> {
  try {
    const exam = await new StageExamLoader(examReader(read, language, held)).load(language, 'a1', FORM);
    return onlyHeldClips(exam, held);
  } catch {
    return null;
  }
}

export interface CheckContentOptions {
  /**
   * The recordings this build really holds, as repository paths (`content/check/es/audio/….mp3`).
   * A clip is recorded only if its manifest says so and its path is in this list; with none, every
   * clip counts as missing and no manifest is asked for.
   */
  readonly recordings: readonly string[];
}

/** Reads the level check and the A1 exam of `language`; each on its own, a failure leaves only it out. */
export async function loadCheckContent(
  read: ReadText,
  language: string,
  { recordings }: CheckContentOptions,
): Promise<CheckContent> {
  if (!CHECK_LANGUAGES.has(language)) return NO_CHECK_CONTENT;
  const held: ReadonlySet<string> = new Set(recordings);
  const [level, exam] = await Promise.all([
    readLevelCheck(read, language, held),
    readExam(read, language, held),
  ]);
  const clips = new Map<string, ClipInfo>(level?.clips);
  if (exam !== null) {
    for (const clip of Object.values(exam.clips)) {
      if (
        clip.recorded &&
        clip.audioPath !== null &&
        clip.startMs !== null &&
        clip.endMs !== null &&
        !clips.has(clip.clipId)
      ) {
        clips.set(clip.clipId, {
          id: clip.clipId,
          who: '',
          text: clip.spokenText ?? '',
          habla: null,
          startMs: clip.startMs,
          endMs: clip.endMs,
          url: clip.audioPath,
        });
      }
    }
  }
  return {
    levelCheck: level?.test ?? null,
    levelSoundTestClipId: level?.soundTestClipId ?? null,
    stageExam: exam,
    stageSoundTestClipId: exam?.soundTestClipId ?? null,
    clips,
  };
}
