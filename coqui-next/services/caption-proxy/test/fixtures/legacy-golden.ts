// Responses of the legacy Flutter caption worker for the parity scenarios in
// `test/legacy-parity.test.ts`, recorded from
// coqui/packages/features/feature_video/tool/caption_worker/worker.js at git blob
// b278b9a942f77c478516be22140d6f93e77e268b. The scenario fakes live in that test.

export interface LegacyOutcome {
  readonly status: number;
  readonly contentType: string | null;
  readonly body: string;
}

export const LEGACY_OUTCOMES: Readonly<Record<string, LegacyOutcome>> = {
  "ok fixture": {
    status: 200,
    contentType: "text/vtt; charset=utf-8",
    body: "WEBVTT\n\n00:00:01.000 --> 00:00:03.200\nHola mundo\n\n00:00:04.000 --> 00:00:05.000\nTom & Jerry's\n\n00:00:05.000 --> 00:00:07.500\nlínea uno línea dos\n\n00:00:09.000 --> 00:00:09.500\na -> b\n",
  },
  "bad id": {
    status: 400,
    contentType: "text/plain;charset=UTF-8",
    body: "Invalid video id",
  },
  "bad lang": {
    status: 200,
    contentType: "text/vtt; charset=utf-8",
    body: "WEBVTT\n\n00:00:01.000 --> 00:00:03.200\nHola mundo\n\n00:00:04.000 --> 00:00:05.000\nTom & Jerry's\n\n00:00:05.000 --> 00:00:07.500\nlínea uno línea dos\n\n00:00:09.000 --> 00:00:09.500\na -> b\n",
  },
  "no tracks": {
    status: 404,
    contentType: "text/plain;charset=UTF-8",
    body: "No captions available",
  },
  "player 502": {
    status: 502,
    contentType: "text/plain;charset=UTF-8",
    body: "Upstream player lookup failed",
  },
  "caption 502": {
    status: 502,
    contentType: "text/plain;charset=UTF-8",
    body: "Upstream caption fetch failed",
  },
  "stage-only 404": {
    status: 404,
    contentType: "text/plain;charset=UTF-8",
    body: "No timed captions found",
  },
};
