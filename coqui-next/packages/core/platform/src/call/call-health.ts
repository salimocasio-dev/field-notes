// Whether the learner's microphone is really delivering: a track can be live and still muted by its
// source, or turned off. Only track state is read, never how loud anyone is.
import type { StartTimer } from '../audio/timers';

const noop = (): void => undefined;

/** At least one audio track is live, enabled and not muted. */
export function micIsReady(stream: MediaStream): boolean {
  return stream
    .getAudioTracks()
    .some((track) => track.readyState === 'live' && track.enabled && !track.muted);
}

/**
 * True as soon as the microphone is ready; false when `timeoutMs` passes or `signal` aborts first.
 * The track listeners and the timer are removed on every exit.
 */
export function waitForMic(
  stream: MediaStream,
  timeoutMs: number,
  startTimer: StartTimer,
  signal: AbortSignal,
): Promise<boolean> {
  if (micIsReady(stream)) return Promise.resolve(true);
  return new Promise<boolean>((resolve) => {
    const tracks = stream.getAudioTracks();
    let cancelTimer = noop;
    let over = false;
    const finish = (ready: boolean): void => {
      if (over) return;
      over = true;
      for (const track of tracks) track.removeEventListener('unmute', check);
      signal.removeEventListener('abort', aborted);
      cancelTimer();
      resolve(ready);
    };
    function check(): void {
      if (micIsReady(stream)) finish(true);
    }
    function aborted(): void {
      finish(false);
    }
    for (const track of tracks) track.addEventListener('unmute', check);
    signal.addEventListener('abort', aborted, { once: true });
    cancelTimer = startTimer(timeoutMs, () => {
      finish(false);
    });
    if (signal.aborted) finish(false);
  });
}

export interface OutageWatch {
  /** Reads the microphone and the context again: call it when the context changed state. */
  evaluate(): void;
  /** Removes the listeners and the timer. Safe to call twice. */
  cancel(): void;
}

export interface OutageWatchOptions {
  stream: MediaStream;
  contextRunning: () => boolean;
  /** One attempt to bring the context back; called once per outage, never throws. */
  resume: () => void;
  startTimer: StartTimer;
  deadlineMs: number;
  /** The outage is still on at its deadline. */
  onExpired: () => void;
}

/**
 * One watch for one call, from the auth frame on. An outage is every audio track muted or not
 * live, or the context not running; it ends when neither holds. Each continuous outage has one
 * deadline from its start and one `resume` (when the context part begins). A switch between the
 * two causes does not restart either.
 */
export function createOutageWatch(options: OutageWatchOptions): OutageWatch {
  const tracks = options.stream.getAudioTracks();
  let cancelTimer = noop;
  let active = false;
  let resumed = false;
  let stopped = false;
  const down = (): boolean => !micIsReady(options.stream) || !options.contextRunning();
  const evaluate = (): void => {
    if (stopped) return;
    if (!down()) {
      cancelTimer();
      cancelTimer = noop;
      active = false;
      resumed = false;
      return;
    }
    if (!active) {
      active = true;
      cancelTimer = options.startTimer(options.deadlineMs, () => {
        if (stopped || !active) return;
        active = false;
        if (down()) options.onExpired();
      });
    }
    if (!resumed && !options.contextRunning()) {
      resumed = true;
      options.resume();
    }
  };
  for (const track of tracks) {
    track.addEventListener('mute', evaluate);
    track.addEventListener('unmute', evaluate);
  }
  evaluate();
  return {
    evaluate,
    cancel: () => {
      stopped = true;
      for (const track of tracks) {
        track.removeEventListener('mute', evaluate);
        track.removeEventListener('unmute', evaluate);
      }
      cancelTimer();
      cancelTimer = noop;
    },
  };
}
