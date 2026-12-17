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

/**
 * Calls `onStalled` once when the microphone has not been ready for `stallMs` in a row. A shorter
 * mute does nothing. Returns what removes the listeners and the timer.
 */
export function watchMic(
  stream: MediaStream,
  stallMs: number,
  startTimer: StartTimer,
  onStalled: () => void,
): () => void {
  const tracks = stream.getAudioTracks();
  let cancelTimer = noop;
  let armed = false;
  let stopped = false;
  const check = (): void => {
    if (stopped) return;
    if (micIsReady(stream)) {
      cancelTimer();
      armed = false;
    } else if (!armed) {
      armed = true;
      cancelTimer = startTimer(stallMs, () => {
        armed = false;
        if (!stopped && !micIsReady(stream)) onStalled();
      });
    }
  };
  for (const track of tracks) {
    track.addEventListener('mute', check);
    track.addEventListener('unmute', check);
  }
  check();
  return () => {
    stopped = true;
    for (const track of tracks) {
      track.removeEventListener('mute', check);
      track.removeEventListener('unmute', check);
    }
    cancelTimer();
  };
}
