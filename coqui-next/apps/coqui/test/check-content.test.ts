// @vitest-environment node
import type { ReadText } from '@coqui/content';
import type { ClipInfo } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';

import {
  loadCheckContent,
  NO_CHECK_CONTENT,
  playablePapersOnly,
  withCheckClips,
} from '../src/start/check-content.ts';
import { readRepo } from './helpers.ts';

const without =
  (...paths: string[]): ReadText =>
  (path) =>
    paths.some((one) => path.endsWith(one)) ? Promise.reject(new Error(`${path}: 404`)) : readRepo(path);

describe('the check content', () => {
  it('reads the level check and its recorded clips from the repository', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: true });
    expect(content.levelCheck?.papers.length).toBeGreaterThan(0);
    expect(content.levelSoundTestClipId).not.toBeNull();
    const clip = content.clips.get(content.levelSoundTestClipId ?? '');
    expect(clip?.url.startsWith('content/check/es/audio/')).toBe(true);
    expect((clip?.endMs ?? 0) > (clip?.startMs ?? 0)).toBe(true);
  });

  it('hands the exam over as its loader read it, whole', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: true });
    expect(content.stageExam).not.toBeNull();
  });

  it('counts every clip of the level check as missing when the build holds no recordings', async () => {
    const content = await loadCheckContent(readRepo, 'es', { recordings: false });
    // The papers that need no recording can still be sat; no clip of the check is offered.
    expect(content.levelCheck).not.toBeNull();
    expect(content.levelSoundTestClipId).toBeNull();
    const levelClips = [...content.clips.values()].filter((clip) => clip.url.startsWith('content/check/es/audio/'));
    expect(levelClips).toEqual([]);
  });

  it('leaves out only what it cannot read', async () => {
    const noLevel = await loadCheckContent(without('level_check_form1.json'), 'es', { recordings: true });
    expect(noLevel.levelCheck).toBeNull();
    expect(noLevel.stageExam).not.toBeNull();
    const noExam = await loadCheckContent(without('stage_exam_a1_form1.json'), 'es', { recordings: true });
    expect(noExam.stageExam).toBeNull();
    expect(noExam.stageSoundTestClipId).toBeNull();
    expect(noExam.levelCheck).not.toBeNull();
    const noManifest = await loadCheckContent(without('audio_manifest.json'), 'es', { recordings: true });
    expect(noManifest.levelSoundTestClipId).toBeNull();
    expect([...noManifest.clips.values()].some((clip) => clip.url.includes('/audio/'))).toBe(false);
    expect(noManifest.stageExam).not.toBeNull();
  });

  it('has none for a language without a level check', async () => {
    expect(await loadCheckContent(readRepo, 'fr', { recordings: true })).toBe(NO_CHECK_CONTENT);
  });
});

describe('the papers that can be sat', () => {
  it('keeps those with no missing clip and with a sound test if they need one', async () => {
    const full = await loadCheckContent(readRepo, 'es', { recordings: true });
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
