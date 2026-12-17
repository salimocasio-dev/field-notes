// @vitest-environment node
import { readdirSync } from 'node:fs';
import { join } from 'node:path';

import type { ReadText } from '@coqui/content';
import type { ClipInfo } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';

import {
  loadCheckContent,
  NO_CHECK_CONTENT,
  playablePapersOnly,
  withCheckClips,
} from '../src/start/check-content.ts';
import { readRepo, repoRoot } from './helpers.ts';

const AUDIO = 'content/check/es/audio';
/** The repository's own recordings, as the build lists them. */
const REPO = readdirSync(join(repoRoot, AUDIO))
  .filter((name) => name.endsWith('.mp3'))
  .sort()
  .map((name) => `${AUDIO}/${name}`);
const SOUND_TEST = `${AUDIO}/lc_es_sound_test.mp3`;

const without =
  (...paths: string[]): ReadText =>
  (path) =>
    paths.some((one) => path.endsWith(one)) ? Promise.reject(new Error(`${path}: 404`)) : readRepo(path);

describe('the check content', () => {
  it('reads the level check and its recorded clips from the repository', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: REPO });
    expect(content.levelCheck?.papers.length).toBeGreaterThan(0);
    expect(content.levelSoundTestClipId).not.toBeNull();
    const clip = content.clips.get(content.levelSoundTestClipId ?? '');
    expect(clip?.url.startsWith('content/check/es/audio/')).toBe(true);
    expect((clip?.endMs ?? 0) > (clip?.startMs ?? 0)).toBe(true);
  });

  it('hands the exam over as its loader read it, whole', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: REPO });
    expect(content.stageExam).not.toBeNull();
  });

  it('gives no level check when the build holds no recordings: every clip of it counts as missing', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: [] });
    // Its listening and speaking papers need recordings, so there is no level check to sit.
    expect(content.levelCheck).toBeNull();
    expect(content.levelSoundTestClipId).toBeNull();
    const levelClips = [...content.clips.values()].filter((clip) => clip.url.startsWith('content/check/es/audio/'));
    expect(levelClips).toEqual([]);
    // The exam is read on its own.
    expect(content.stageExam).not.toBeNull();
  });

  it('holds 14 recordings, the sound test among them', () => {
    expect(REPO).toHaveLength(14);
    expect(REPO).toContain(SOUND_TEST);
  });

  it('offers the whole level check when all 14 of its recordings are in the build', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: REPO });
    expect(content.levelCheck?.papers).toHaveLength(4);
    expect(content.levelSoundTestClipId).toBe('lc_es_sound_test');
    expect([...content.clips.values()].filter((clip) => clip.url.startsWith(`${AUDIO}/`))).toHaveLength(14);
  });

  it('gives no level check when only the sound test is in the build', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: [SOUND_TEST] });
    expect(content.levelCheck).toBeNull();
  });

  it('gives no level check when the sound test alone is missing', async () => {
    const content = await loadCheckContent(readRepo, 'es', {
      recordings: REPO.filter((path) => path !== SOUND_TEST),
    });
    expect(content.levelCheck).toBeNull();
  });

  it.each(REPO)('gives no level check when %s is the one recording missing', async (path) => {
    const content = await loadCheckContent(readRepo, 'es', {
      recordings: REPO.filter((one) => one !== path),
    });
    expect(content.levelCheck).toBeNull();
  });

  it('counts a clip as recorded only when its manifest says so and its own file is in the build', async () => {
    // A file of another name does not stand in for a clip of this one.
    const content = await loadCheckContent(readRepo, 'es', {
      recordings: [...REPO.slice(1), `${AUDIO}/another.mp3`],
    });
    expect(content.levelCheck).toBeNull();
    // Nothing of a level check that is not given is kept.
    expect(content.clips.has('lc_es_f1_l1')).toBe(false);
  });

  it('takes the recordings of the exam from the same list', async () => {
    const scripts = JSON.parse(await readRepo('content/check/es/stage_exam_a1_form1_scripts.json')) as {
      testId: string;
      clips: { clipId: string; taskId: string | null; paperSkill: string; level: string }[];
    };
    const manifest = JSON.stringify({
      schemaVersion: 1,
      testId: scripts.testId,
      languageCode: 'es',
      recorded: true,
      clips: scripts.clips.map(({ clipId, taskId, paperSkill, level }) => ({
        clipId,
        taskId,
        paperSkill,
        level,
        audioPath: `audio/${clipId}.mp3`,
        startMs: 0,
        endMs: 1000,
        recorded: true,
      })),
    });
    // The exam as it is once recorded: its scripts say so, and its manifest names every file.
    const recordedScripts = JSON.stringify({ ...scripts, recorded: true });
    const read: ReadText = async (path) => {
      if (path.endsWith('stage_exam_a1_form1_audio_manifest.json')) return manifest;
      if (path.endsWith('stage_exam_a1_form1_scripts.json')) return recordedScripts;
      return readRepo(path);
    };
    const all = scripts.clips.map(({ clipId }) => `${AUDIO}/${clipId}.mp3`);

    const whole = await loadCheckContent(read, 'es', { recordings: all });
    expect(whole.stageExam?.missingRecordedClipIds).toEqual([]);
    for (const clipId of scripts.clips.map((clip) => clip.clipId)) expect(whole.clips.has(clipId)).toBe(true);

    // The manifest says recorded, but one file is not in the build: the exam is not ready.
    const gone = scripts.clips.find((clip) => clip.paperSkill === 'listening')?.clipId ?? '';
    const partial = await loadCheckContent(read, 'es', {
      recordings: all.filter((path) => path !== `${AUDIO}/${gone}.mp3`),
    });
    expect(partial.stageExam?.missingRecordedClipIds).toContain(gone);
    expect(partial.stageExam?.clips[gone]?.recorded).toBe(false);
    expect(partial.stageExam?.clips[gone]?.audioPath).toBeNull();
    expect(partial.clips.has(gone)).toBe(false);

    // With no recordings at all none of it is recorded, and the manifest is not even asked for.
    const asked: string[] = [];
    const none = await loadCheckContent(
      (path) => {
        asked.push(path);
        // The scripts as the repository has them: nothing is recorded yet.
        return path.endsWith('stage_exam_a1_form1_audio_manifest.json') ? Promise.resolve(manifest) : readRepo(path);
      },
      'es',
      { recordings: [] },
    );
    expect(none.stageExam?.missingRecordedClipIds.length).toBe(whole.stageExam?.requiredClipIds.length);
    expect(asked.some((path) => path.endsWith('audio_manifest.json'))).toBe(false);
  });

  it('leaves out only what it cannot read', async () => {
    const noLevel = await loadCheckContent(without('level_check_form1.json'), 'es', { recordings: REPO });
    expect(noLevel.levelCheck).toBeNull();
    expect(noLevel.stageExam).not.toBeNull();
    const noExam = await loadCheckContent(without('stage_exam_a1_form1.json'), 'es', { recordings: REPO });
    expect(noExam.stageExam).toBeNull();
    expect(noExam.stageSoundTestClipId).toBeNull();
    expect(noExam.levelCheck).not.toBeNull();
    const noManifest = await loadCheckContent(without('audio_manifest.json'), 'es', { recordings: REPO });
    expect(noManifest.levelCheck).toBeNull();
    expect(noManifest.levelSoundTestClipId).toBeNull();
    expect([...noManifest.clips.values()].some((clip) => clip.url.includes('/audio/'))).toBe(false);
    expect(noManifest.stageExam).not.toBeNull();
  });

  it('has none for a language without a level check', async () => {
    expect(await loadCheckContent(readRepo, 'fr', { recordings: REPO })).toBe(NO_CHECK_CONTENT);
  });
});

describe('the papers that can be sat', () => {
  it('keeps those with no missing clip and with a sound test if they need one', async () => {
    const full = await loadCheckContent(readRepo, 'es', { recordings: REPO });
    const test = full.levelCheck;
    if (test === null) throw new Error('no level check');
    const all = new Set<string>();
    expect(playablePapersOnly(test, all, full.levelSoundTestClipId).papers).toEqual(test.papers);
    // A missing sound test takes out every paper that needs it.
    const noSound = playablePapersOnly(test, all, null);
    expect(noSound.papers).toEqual(test.papers.filter((paper) => !paper.requiresAudioCheck));
    // A paper's own missing clip takes out that paper alone.
    const listening = test.papers.find((paper) => paper.requiresAudioCheck);
    const clipId = [...full.clips.keys()].find((id) => id !== full.levelSoundTestClipId);
    if (listening === undefined || clipId === undefined) throw new Error('no listening paper');
    const rest = playablePapersOnly(test, new Set([clipId]), full.levelSoundTestClipId);
    expect(rest.papers.length).toBeLessThan(test.papers.length);
    expect(rest.papers.every((paper) => test.papers.includes(paper))).toBe(true);
  });
});

describe('the clip lookup', () => {
  const clip = (id: string, url: string): ClipInfo => ({
    id,
    who: '',
    text: '',
    habla: null,
    startMs: 0,
    endMs: 1,
    url,
  });

  it('asks the Town and the course first, and the check last', () => {
    const lookup = withCheckClips(
      (id) => (id === 'a' ? clip('a', 'town/a.mp3') : null),
      { ...NO_CHECK_CONTENT, clips: new Map([['a', clip('a', 'check/a.mp3')], ['b', clip('b', 'check/b.mp3')]]) },
    );
    expect(lookup('a')?.url).toBe('town/a.mp3');
    expect(lookup('b')?.url).toBe('check/b.mp3');
    expect(lookup('c')).toBeNull();
  });
});
