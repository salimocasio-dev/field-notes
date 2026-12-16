/** json3 caption payload to clean WebVTT. Behavioural port of the Flutter worker. */

export const STAGE_ONLY_RE = /^(?:\[[^\]]*\]|\([^)]*\)|♪|♫|\s)+$/;

const DEFAULT_DURATION_MS = 2500;
const MERGE_GAP_MS = 300;
const MIN_CUE_MS = 250;

interface Cue {
  startMs: number;
  endMs: number;
  text: string;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

// worker.js: decodeEntities
export function decodeEntities(text: string): string {
  return text
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&');
}

// worker.js: cleanCueText
export function cleanCueText(raw: string): string {
  return decodeEntities(raw)
    .replace(/\r\n|\r|\n/g, ' ')
    .replace(/-->/g, '->')
    .replace(/\s+/g, ' ')
    .trim();
}

// worker.js: formatTs
export function formatTs(ms: number): string {
  const clamped = Math.max(0, Math.round(ms));
  const hours = Math.floor(clamped / 3600000);
  const minutes = Math.floor((clamped % 3600000) / 60000);
  const seconds = Math.floor((clamped % 60000) / 1000);
  const millis = clamped % 1000;
  return (
    String(hours).padStart(2, '0') +
    ':' +
    String(minutes).padStart(2, '0') +
    ':' +
    String(seconds).padStart(2, '0') +
    '.' +
    String(millis).padStart(3, '0')
  );
}

function eventText(segs: readonly unknown[]): string {
  return segs
    .map((s) => (isRecord(s) && typeof s['utf8'] === 'string' ? s['utf8'] : ''))
    .join('');
}

// worker.js: json3ToWebVtt
export function json3ToWebVtt(data: unknown): string {
  if (!isRecord(data) || !Array.isArray(data['events'])) return '';
  const rawCues: Cue[] = [];
  for (const ev of data['events'] as unknown[]) {
    if (!isRecord(ev)) continue;
    const tStart = ev['tStartMs'];
    const segs = ev['segs'];
    if (typeof tStart !== 'number' || !Array.isArray(segs)) continue;
    const text = cleanCueText(eventText(segs as unknown[]));
    if (!text || STAGE_ONLY_RE.test(text)) continue;
    const startMs = Math.max(0, Math.round(tStart));
    const dur = ev['dDurationMs'];
    const durMs =
      typeof dur === 'number' && dur > 0 ? Math.round(dur) : DEFAULT_DURATION_MS;
    rawCues.push({ startMs, endMs: startMs + durMs, text });
  }
  if (rawCues.length === 0) return '';

  rawCues.sort((a, b) => a.startMs - b.startMs);
  const merged: Cue[] = [];
  for (const cue of rawCues) {
    const prev = merged[merged.length - 1];
    if (prev && prev.text === cue.text && cue.startMs - prev.endMs <= MERGE_GAP_MS) {
      prev.endMs = Math.max(prev.endMs, cue.endMs);
    } else {
      merged.push({ ...cue });
    }
  }

  const lines: string[] = ['WEBVTT', ''];
  for (let i = 0; i < merged.length; i++) {
    const cue = merged[i];
    if (!cue) continue;
    let endMs = cue.endMs;
    const next = merged[i + 1];
    if (next) {
      const nextStart = next.startMs;
      if (nextStart > cue.startMs && endMs > nextStart) {
        endMs = nextStart;
      }
    }
    if (endMs <= cue.startMs) endMs = cue.startMs + MIN_CUE_MS;
    lines.push(`${formatTs(cue.startMs)} --> ${formatTs(endMs)}`);
    lines.push(cue.text);
    lines.push('');
  }
  return lines.join('\n');
}
