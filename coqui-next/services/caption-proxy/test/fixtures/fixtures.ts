/** Synthetic fixtures. Not real YouTube data. */

export const VIDEO_ID = 'abcdEFGH_-1';

export const ES_BASE_URL = 'https://www.youtube.com/api/timedtext?v=abcdEFGH_-1&lang=es';

export function playerJson(baseUrlOverride?: string): unknown {
  return {
    captions: {
      playerCaptionsTracklistRenderer: {
        captionTracks: [
          { languageCode: 'en', baseUrl: 'https://www.youtube.com/api/timedtext?v=abcdEFGH_-1&lang=en' },
          { languageCode: 'es', kind: 'asr', baseUrl: 'https://www.youtube.com/api/timedtext?v=abcdEFGH_-1&lang=es&kind=asr' },
          { languageCode: 'es', baseUrl: baseUrlOverride ?? ES_BASE_URL },
        ],
      },
    },
  };
}

export const json3Fixture: unknown = {
  events: [
    { tStartMs: 0, dDurationMs: 1000, segs: [{ utf8: '[Música]' }] },
    { tStartMs: 500, dDurationMs: 100 },
    { tStartMs: 1000, dDurationMs: 1000, segs: [{ utf8: 'Hola' }, { utf8: ' mundo' }] },
    { tStartMs: 2200, dDurationMs: 1000, segs: [{ utf8: 'Hola mundo' }] },
    { tStartMs: 4000, dDurationMs: 3000, segs: [{ utf8: 'Tom &amp; Jerry&#39;s' }] },
    { tStartMs: 5000, segs: [{ utf8: 'línea uno\nlínea dos' }] },
    { tStartMs: 9000, dDurationMs: 500, segs: [{ utf8: 'a --> b' }] },
  ],
};

export const expectedVtt =
  'WEBVTT\n\n' +
  '00:00:01.000 --> 00:00:03.200\nHola mundo\n\n' +
  '00:00:04.000 --> 00:00:05.000\nTom & Jerry\'s\n\n' +
  '00:00:05.000 --> 00:00:07.500\nlínea uno línea dos\n\n' +
  '00:00:09.000 --> 00:00:09.500\na -> b\n';

export const stageOnlyJson3: unknown = {
  events: [
    { tStartMs: 0, dDurationMs: 1000, segs: [{ utf8: '[Música]' }] },
    { tStartMs: 1000, dDurationMs: 1000, segs: [{ utf8: '♪ ♫' }] },
  ],
};
