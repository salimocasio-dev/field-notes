/** One subtitle line: shown from `startMs` to `endMs`. */
export interface Cue {
  readonly startMs: number;
  readonly endMs: number;
  /** The words, tags removed. Multiple lines joined with single spaces. */
  readonly text: string;
}

const BLOCK_BREAK = /\n[ \t]*\n/;
const STAMP = String.raw`(?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3}`;
const TIMING = new RegExp(`^\\s*(${STAMP})\\s*-->\\s*(${STAMP})`);
const TAG = /<[^>]*>/g;
const ASS_TAG = /\{\\[^}]*\}/g;
const SPACES = /\s+/g;

function parseDurationMs(raw: string): number | null {
  const parts = raw.split(':');
  const lastRaw = parts[parts.length - 1];
  const minutesRaw = parts[parts.length - 2];
  if (lastRaw === undefined || minutesRaw === undefined) return null;
  const last = lastRaw.split(/[.,]/);
  const secStr = last[0];
  const msStr = last[1];
  if (secStr === undefined || msStr === undefined) return null;
  const seconds = Number.parseInt(secStr, 10);
  const millis = Number.parseInt(msStr.padEnd(3, '0'), 10);
  const minutes = Number.parseInt(minutesRaw, 10);
  const hours = parts.length === 3 ? Number.parseInt(parts[0] ?? '', 10) : 0;
  if (
    !Number.isFinite(seconds) ||
    !Number.isFinite(millis) ||
    !Number.isFinite(minutes) ||
    !Number.isFinite(hours) ||
    !/^\d+$/.test(secStr) ||
    !/^\d+$/.test(msStr) ||
    !/^\d+$/.test(minutesRaw) ||
    (parts.length === 3 && !/^\d+$/.test(parts[0] ?? ''))
  ) {
    return null;
  }
  return ((hours * 60 + minutes) * 60 + seconds) * 1000 + millis;
}

function cueAt(lines: readonly string[], at: number): Cue | null {
  const timingLine = lines[at];
  if (timingLine === undefined) return null;
  const match = TIMING.exec(timingLine);
  if (match === null) return null;
  const startRaw = match[1];
  const endRaw = match[2];
  if (startRaw === undefined || endRaw === undefined) return null;
  const startMs = parseDurationMs(startRaw);
  const endMs = parseDurationMs(endRaw);
  if (startMs === null || endMs === null) return null;
  const text = lines
    .slice(at + 1)
    .join(' ')
    .replace(TAG, '')
    .replace(ASS_TAG, '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&')
    .replaceAll('\u00A0', ' ')
    .replace(SPACES, ' ')
    .trim();
  if (text === '') return null;
  return { startMs, endMs: endMs < startMs ? startMs : endMs, text };
}

function parseBlock(block: string): Cue | null {
  const lines = block.split('\n');
  const first = lines.find((line) => line.trim() !== '') ?? '';
  const head = first.trimStart();
  if (head.startsWith('NOTE') || head.startsWith('STYLE') || head.startsWith('REGION')) {
    return null;
  }
  const at = lines.findIndex((line) => TIMING.test(line));
  return at < 0 ? null : cueAt(lines, at);
}

/**
 * Parses WebVTT or SRT text into cues, sorted by start time.
 * Never throws: text that holds no cue gives an empty array.
 */
export function parseSubtitles(raw: string): readonly Cue[] {
  try {
    const text = raw
      .replace(/^\uFEFF/, '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
    const cues: { readonly cue: Cue; readonly order: number }[] = [];
    for (const block of text.split(BLOCK_BREAK)) {
      const cue = parseBlock(block);
      if (cue !== null) {
        cues.push({ cue, order: cues.length });
      }
    }
    cues.sort((a, b) => {
      const diff = a.cue.startMs - b.cue.startMs;
      return diff !== 0 ? diff : a.order - b.order;
    });
    return cues.map((entry) => entry.cue);
  } catch {
    return [];
  }
}
