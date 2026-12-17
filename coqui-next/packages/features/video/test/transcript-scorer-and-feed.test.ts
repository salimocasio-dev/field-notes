import { makeSkillRecord, normalize } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  TranscriptScorer,
  knownWordsFrom,
  learnerCefrLevel,
  levelDistance,
  rankFeed,
  seenWordsFrom,
  type Playlist,
} from '../src/index.ts';

function playlistFixture(id: string, cefrLevel: string, itemCount: number): Playlist {
  return {
    id,
    title: id,
    creator: 'Creator',
    language: 'es',
    cefrLevel,
    accent: 'Spain',
    licenseStatus: 'ccBy',
    creatorContact: 'contact@example.com',
    attribution: 'Creator',
    enabled: true,
    items: Array.from({ length: itemCount }, (_, idx) => ({
      videoId: `vid_${id}_${String(idx)}`,
      title: `Video ${String(idx)}`,
      minutes: 5,
    })),
  };
}

describe('TranscriptScorer, learner helpers, and rankFeed', () => {
  it('scores VTT subtitles without counting headers/timestamps and computes i+1', () => {
    const words = [
      {
        w: 'hola',
        primera: 1,
        oida: 1,
        ear: makeSkillRecord({ bien: 1 }),
        mouth: makeSkillRecord(),
        read: null,
      },
      {
        w: 'amigo',
        primera: 1,
        oida: 1,
        ear: makeSkillRecord(),
        mouth: makeSkillRecord(),
        read: null,
      },
    ];
    const known = knownWordsFrom(words, normalize);
    const seen = seenWordsFrom(words, normalize);
    expect([...known]).toEqual(['hola']);
    expect([...seen]).toEqual(['hola', 'amigo']);

    const scorer = new TranscriptScorer({
      normalize,
      knownWords: known,
      seenWords: seen,
    });
    const vtt =
      'WEBVTT\n\n00:01.000 --> 00:03.000\nHola amigo nuevo.\n\n00:04.000 --> 00:06.000\nHola hola.\n';
    const score = scorer.scoreSubtitles(vtt);
    expect(score.totalTokens).toBe(5);
    expect(score.knownTokens).toBe(3);
    expect(score.iPlusOneSentences).toBe(1);
    expect(score.knownPercent).toBe(60);
    expect(score.inSweetSpot).toBe(false);
    expect(score.distanceFromSweetSpot).toBe(35);
  });

  it('reads learnerCefrLevel without assuming A1 and ranks feed by sweet spot and CEFR distance', () => {
    expect(learnerCefrLevel(null)).toBeNull();
    expect(learnerCefrLevel({ historias: 3 })).toBeNull();
    expect(learnerCefrLevel({ cefr: 'b1' })).toBe('B1');
    expect(learnerCefrLevel({ level: 'a2' })).toBe('A2');
    expect(levelDistance('A1', 'B1')).toBe(2);
    expect(levelDistance('A1', 'unknown')).toBe(6);

    const empty = playlistFixture('empty', 'A1', 0);
    const a1 = playlistFixture('a1', 'A1', 2);
    const b1 = playlistFixture('b1', 'B1', 2);
    const a2 = playlistFixture('a2', 'A2', 2);

    const ranked = rankFeed(
      [
        { playlist: empty, knownPercent: 96 },
        { playlist: a1, knownPercent: 80 },
        { playlist: b1, knownPercent: 96 },
        { playlist: a2 },
      ],
      'A2',
    );
    expect(ranked.map((r) => r.playlist.id)).toEqual(['b1', 'a1', 'a2']);

    const unscored = rankFeed(
      [{ playlist: a1 }, { playlist: b1 }, { playlist: a2 }],
      'B1',
    );
    expect(unscored.map((r) => r.playlist.id)).toEqual(['b1', 'a2', 'a1']);
  });
});
