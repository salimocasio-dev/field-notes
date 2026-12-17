import { RestoreFailedError } from '@coqui/platform';

// Why this exists: a restore or an erase first captures the old progress so that it can roll back.
// If another window of the app saves something while that runs, a rollback would put the old
// progress back over it and the save would be lost. So a restore runs only while no other window
// has a live run. Each run holds the Web Lock `coqui.run` (shared) for as long as it lives; a
// restore takes it exclusively, after telling the other windows to save and step aside.
//
// Lock order is always `coqui.run` first, then `coqui.progress-storage` (the package's). Exports
// take only the second, so nothing can wait in a circle.

const RUN_LOCK = 'coqui.run';

/** How long a restore waits for the other windows before it changes nothing. */
export const STEP_ASIDE_MS = 10_000;

/** The other windows of this app in the same browser. */
export interface WindowChannel {
  /** Tells every other window, not this one, to step aside. */
  announce(): void;
  /** Hears another window's announcement. Returns the unsubscribe. */
  listen(listener: () => void): () => void;
}

export interface Presence {
  /** Resolves when this run holds its place. A restore under way in another window comes first. */
  join(): Promise<void>;
  /**
   * Runs `work` while no other window has a live run, and gives this run's place back after it,
   * whatever the result. Rejects with `RestoreFailedError(true, ...)`, `work` not run, when the
   * others do not step aside in time. Calls queue one after another.
   */
  alone<T>(work: () => Promise<T>): Promise<T>;
  /** Gives the place up for good. Last thing a run does. */
  leave(): void;
}

export interface PresenceOptions {
  /** Browser only. A phone has one page. */
  readonly windows: WindowChannel | undefined;
  /**
   * Another window has a restore waiting for this run's place: end the run, or keep it. Called
   * only for a request that still stands, and while this run holds its place.
   */
  readonly onStepAside: () => void | Promise<void>;
  readonly timeoutMs?: number;
}

const NOBODY: Presence = {
  join: () => Promise.resolve(),
  alone: (work) => work(),
  leave: () => undefined,
};

/** `navigator.locks` is read when this is called, as the package does. */
export function createPresence({
  windows,
  onStepAside,
  timeoutMs = STEP_ASIDE_MS,
}: PresenceOptions): Presence {
  const locks = (globalThis as { navigator?: { locks?: LockManager } }).navigator?.locks;
  // Without Web Locks the package refuses a restore in a browser, and that stays.
  if (windows === undefined || locks === undefined) return NOBODY;

  let giveBack: (() => void) | null = null;
  // Settles when the browser has taken the shared lock back.
  let released: Promise<unknown> = Promise.resolve();
  let closed = false;
  let line: Promise<unknown> = Promise.resolve();

  const take = (): Promise<void> =>
    new Promise<void>((held, failed) => {
      const request = locks.request(RUN_LOCK, { mode: 'shared' }, () => {
        held();
        // Granted after `leave`: give it straight back.
        if (closed) return undefined;
        return new Promise<void>((done) => {
          giveBack = done;
        });
      });
      released = request.catch(() => undefined);
      request.catch(failed);
    });
  /** Lets the shared lock go. The returned promise settles when the browser has it back. */
  const drop = (): Promise<unknown> => {
    const done = giveBack;
    giveBack = null;
    done?.();
    return released;
  };

  /** Whether an exclusive request for the place is waiting now. If that cannot be told: yes. */
  const requested = (): Promise<boolean> =>
    locks.query().then(
      (snapshot) =>
        (snapshot.pending ?? []).some((l) => l.name === RUN_LOCK && l.mode === 'exclusive'),
      () => true,
    );

  // A message that comes while this run holds no place is not about it: before the lock is
  // granted the restore is queued ahead and this run waits behind it. A message that comes after
  // the restore gave up or finished is about nothing: only a request that still stands counts.
  const stopListening = windows.listen(() => {
    if (giveBack === null) return;
    void requested().then((standing) => {
      if (standing && giveBack !== null && !closed) return onStepAside();
      return undefined;
    });
  });

  const exclusively = async <T>(work: () => Promise<T>): Promise<T> => {
    // The place must be really free before the request: this window is not one of the others.
    await drop();
    const abort = new AbortController();
    let begun = false;
    let ended = false;
    const timer = setTimeout(() => {
      abort.abort();
    }, timeoutMs);
    try {
      const request = locks
        .request(RUN_LOCK, { mode: 'exclusive', signal: abort.signal }, () => {
          // From here nothing can cancel the work.
          begun = true;
          clearTimeout(timer);
          return work();
        })
        .catch((error: unknown) => {
          if (begun) throw error;
          throw new RestoreFailedError(true, 'another window is still open');
        });
      // Only once the request is queued: a window that stepped aside and started again must find
      // it ahead of its own new place.
      void locks
        .query()
        .then(
          // Granted at once (no other window): there is nobody to tell.
          (snapshot) =>
            (snapshot.pending ?? []).some((l) => l.name === RUN_LOCK && l.mode === 'exclusive'),
          () => true,
        )
        .then((queued) => {
          if (queued && !begun && !ended) windows.announce();
        });
      return await request;
    } finally {
      ended = true;
      clearTimeout(timer);
      // Before this settles, so that the run is never without a place when it goes on.
      if (!closed) await take().catch(() => undefined);
    }
  };

  return {
    join: take,
    alone: (work) => {
      const next = line.then(() => exclusively(work));
      line = next.catch(() => undefined);
      return next;
    },
    leave: () => {
      closed = true;
      stopListening();
      void drop();
    },
  };
}
