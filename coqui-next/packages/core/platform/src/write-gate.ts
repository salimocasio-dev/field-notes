// The names of what only this package may do to a `CoquiStorage`. Not exported from index.ts, so
// nothing outside can refuse or allow the app's writes.

/** `storage[suspendWrites](reason)`: every `SpaceStore.write` and `delete` rejects. */
export const suspendWrites = Symbol('suspendWrites');

/** `storage[resumeWrites]()`: writes go through again. */
export const resumeWrites = Symbol('resumeWrites');

/** `storage[recoveryProgress]`: the progress store a restore writes through while suspended. */
export const recoveryProgress = Symbol('recoveryProgress');
