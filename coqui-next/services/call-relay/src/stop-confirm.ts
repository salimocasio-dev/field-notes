import type { Scheduler } from './ports.ts';

// Observes whatever stop() returned. The handlers are attached first, so a later rejection is
// always observed. `onConfirmed` runs only if the value settles normally before the timer fires;
// if the timer cannot be armed, nothing is ever settled early.
export function observeStop(
  value: unknown,
  scheduler: Scheduler,
  timeoutMs: number,
  onConfirmed: () => void,
): void {
  const box: { timer: unknown; finished: boolean } = { timer: undefined, finished: false };
  const finish = (ok: boolean): void => {
    if (box.finished) return;
    box.finished = true;
    const timer = box.timer;
    if (timer !== undefined && timer !== null) {
      try {
        scheduler.clearTimer(timer);
      } catch {
        box.timer = undefined;
      }
    }
    if (ok) onConfirmed();
  };
  let observed: Promise<unknown>;
  try {
    observed = Promise.resolve(value);
  } catch {
    box.finished = true;
    return;
  }
  observed.then(
    () => {
      finish(true);
    },
    () => {
      finish(false);
    },
  );
  try {
    box.timer = scheduler.setTimer(timeoutMs, () => {
      finish(false);
    });
  } catch {
    box.finished = true;
  }
}
