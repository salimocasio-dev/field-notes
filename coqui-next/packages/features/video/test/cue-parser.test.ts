import { describe, expect, it } from 'vitest';
import { parseSubtitles } from '../src/index.ts';

describe('cue-parser', () => {
  it('parses WebVTT and SRT cues, handles BOM, entities, tags, and sorts by start', () => {
    const raw =
      '\uFEFFWEBVTT\r\n\r\n' +
      'NOTE ignore this comment\r\n\r\n' +
      '2\r\n00:05.000 --> 00:07.500 align:start\r\n<i>Hola</i> &amp; adiós\r\n\r\n' +
      '1\r\n00:00:01,200 --> 00:00:03,400\r\n{\\an8}Buenos\ndías&nbsp;amigos\r\n\r\n' +
      '3\r\n00:08.000 --> 00:06.000\r\nClamped end\r\n';

    const cues = parseSubtitles(raw);
    expect(cues).toHaveLength(3);
    expect(cues[0]).toEqual({ startMs: 1200, endMs: 3400, text: 'Buenos días amigos' });
    expect(cues[1]).toEqual({ startMs: 5000, endMs: 7500, text: 'Hola & adiós' });
    expect(cues[2]).toEqual({ startMs: 8000, endMs: 8000, text: 'Clamped end' });
  });

  it('drops empty blocks and never throws on malformed text', () => {
    expect(parseSubtitles('')).toEqual([]);
    expect(parseSubtitles('just plain text without timestamps')).toEqual([]);
    expect(parseSubtitles('00:01.000 --> 00:02.000\n<b>   </b>\n')).toEqual([]);
  });
});
