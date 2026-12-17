import { describe, expect, it } from 'vitest';
import { SubtitleHeardTracker, parseSubtitles } from '../src/index.ts';
import { TestProgressStore, createTestCourseCatalog } from './helpers/fakes.ts';

describe('SubtitleHeardTracker', () => {
  it('credits course words once per finished cue on continuous playback and ignores seeks', () => {
    const progress = new TestProgressStore();
    const course = createTestCourseCatalog({
      repasoPalabras: [{ w: 'hola', en: 'hello' }],
      pairWords: ['amigos'],
    });
    const tracker = new SubtitleHeardTracker({ course, progress });
    const cues = parseSubtitles(
      'WEBVTT\n\n00:00.000 --> 00:02.000\nHola amigos desconocida\n\n00:02.000 --> 00:04.000\nHola otra\n',
    );
    tracker.reset(cues);

    // Anchor at 0.0s
    expect(
      tracker.record({ seq: 1, seconds: 0.0, playing: true, rate: 1, nowMs: 1000 }),
    ).toEqual([]);
    // Advance to 1.2s (still inside cue 0)
    expect(
      tracker.record({ seq: 2, seconds: 1.2, playing: true, rate: 1, nowMs: 2200 }),
    ).toEqual([]);
    // Finish cue 0 at 2.0s -> credits 'hola' and 'amigos' once, flushes progress
    expect(
      tracker.record({ seq: 3, seconds: 2.0, playing: true, rate: 1, nowMs: 3000 }),
    ).toEqual(['hola', 'amigos']);
    expect(progress.word('hola')?.oida).toBe(1);
    expect(progress.word('amigos')?.oida).toBe(1);
    expect(progress.word('desconocida')).toBeNull();
    expect(progress.flushCount).toBe(1);

    // Seek past cue 1 does NOT credit cue 1
    expect(
      tracker.record({ seq: 4, seconds: 4.5, playing: true, rate: 1, nowMs: 3200, seek: true }),
    ).toEqual([]);
    expect(progress.word('hola')?.oida).toBe(1);
    expect(progress.streak).toBe(0);
    expect(progress.minutes).toBe(0);
  });
});
