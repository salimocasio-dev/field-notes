import type { StorageLock } from '@coqui/platform';

// The name `ProgressStorage` takes its own exclusive Web Lock under. The app's runs and exports
// must queue behind the same lock, so the name is the package's.
const LOCK_NAME = 'coqui.progress-storage';

// One per page, so that every run on a phone without Web Locks takes its turn in the same line.
let tail: Promise<unknown> = Promise.resolve();
const pageQueue: StorageLock = <T>(work: () => Promise<T>): Promise<T> => {
  const run = tail.then(work);
  tail = run.catch(() => undefined);
  return run;
};

/**
 * The one lock every `ProgressStorage` of this app works under, or `undefined` in a browser
 * without Web Locks, where the package's own rule stays (such a browser restores nothing).
 * `navigator.locks` is read when this is called, as the package does.
 */
export function appStorageLock(native: boolean): StorageLock | undefined {
  const locks = (globalThis as { navigator?: { locks?: LockManager } }).navigator?.locks;
  if (locks === undefined) return native ? pageQueue : undefined;
  return <T>(work: () => Promise<T>): Promise<T> =>
    locks.request(LOCK_NAME, { mode: 'exclusive' }, () => work());
}

/**
 * A lock for a snapshot: under `lock` when there is one, it reads the journal first and refuses
 * when a restore's record is there. The check and the snapshot are one step under the same lock,
 * so no recovery can clear the record in between.
 */
export function refusingWhileRestoring(
  lock: StorageLock | undefined,
  journal: { readonly read: () => Promise<unknown> },
): StorageLock {
  const checked = async <T>(work: () => Promise<T>): Promise<T> => {
    if ((await journal.read()) !== null) {
      throw new Error('no file was made: another restore is, or was, under way');
    }
    return work();
  };
  return <T>(work: () => Promise<T>): Promise<T> =>
    lock === undefined ? checked(work) : lock(() => checked(work));
}
