/**
 * How long a spoken line stays on screen when its sound could not be played.
 *
 * A line normally lasts as long as its recording. When the recording is missing, fails to load, or
 * the device will not play it, nothing holds the line: the script would run on at once and a whole
 * conversation would flash past unread. So a line with no sound is held for a readable time
 * instead: a floor every line gets, more for a longer line, and a ceiling so the learner is never
 * left waiting.
 */
export const SILENT_LINE_MIN_MS = 1600;
export const SILENT_LINE_MAX_MS = 4500;
const SILENT_LINE_BASE_MS = 600;
const SILENT_LINE_PER_WORD_MS = 350;

/** The readable time for a line of this text, in ms. A line with no text gets the floor. */
export function readableLineMs(text: string | null): number {
  const words = text === null ? 0 : text.split(/\s+/u).filter((word) => word !== '').length;
  const byLength = SILENT_LINE_BASE_MS + words * SILENT_LINE_PER_WORD_MS;
  return Math.min(SILENT_LINE_MAX_MS, Math.max(SILENT_LINE_MIN_MS, byLength));
}

/**
 * How much longer a line whose sound did not play must stay up. `shownForMs` is how long it has
 * been on screen already (a recording that failed late has used some of the time). With reduced
 * motion the screen does not hold anything back, so the wait is zero.
 */
export function silentLineHoldMs(
  text: string | null,
  shownForMs: number,
  reducedMotion: boolean,
): number {
  if (reducedMotion) return 0;
  const shown = Number.isFinite(shownForMs) && shownForMs > 0 ? shownForMs : 0;
  return Math.max(0, Math.round(readableLineMs(text) - shown));
}
