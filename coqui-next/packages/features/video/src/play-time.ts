/**
 * Counts the time a video really plays: only while the player says it is
 * playing (not paused, not buffering, not ended).
 */
export class PlayTimeCounter {
  private readonly nowMs: () => number;
  private since: number | null = null;
  private pendingMs = 0;
  private countedMs = 0;

  constructor(nowMs: () => number) {
    this.nowMs = nowMs;
  }

  /** Whether the clock is running. */
  get running(): boolean {
    return this.since !== null;
  }

  /** Starts the clock (playing) or stops it (anything else). */
  setPlaying(playing: boolean): void {
    if (playing) {
      this.since ??= this.nowMs();
    } else {
      this.tally();
      this.since = null;
    }
  }

  /** Every ms played since this counter was made, including the running stretch. */
  get playedMs(): number {
    if (this.since === null) return this.countedMs;
    const run = this.nowMs() - this.since;
    return this.countedMs + (run > 0 ? run : 0);
  }

  /**
   * The minutes played since the last call, and starts that count again.
   * The clock keeps running if the video still plays.
   */
  takeMinutes(): number {
    this.tally();
    const minutes = this.pendingMs / 60_000;
    this.pendingMs = 0;
    return minutes;
  }

  private tally(): void {
    if (this.since === null) return;
    const now = this.nowMs();
    const run = now - this.since;
    if (run > 0) {
      this.pendingMs += run;
      this.countedMs += run;
    }
    this.since = now;
  }
}
