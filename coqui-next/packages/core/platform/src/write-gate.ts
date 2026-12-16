// The names of what only this package may do to its stores, and the gate its book stores share.
// Not exported from index.ts, so nothing outside can refuse or allow the app's writes.
import type { BookFileStore } from '@coqui/contracts';

/** `store[suspendWrites](reason)`: every ordinary write and delete rejects. */
export const suspendWrites = Symbol('suspendWrites');

/** `store[resumeWrites]()`: writes go through again. */
export const resumeWrites = Symbol('resumeWrites');

/** `storage[recoveryProgress]`: the progress store a restore writes through while suspended. */
export const recoveryProgress = Symbol('recoveryProgress');

/** `books[recoveryBooks]`: the writes and deletes a restore makes while suspended. */
export const recoveryBooks = Symbol('recoveryBooks');

export type BookWrites = Pick<BookFileStore, 'writeBook' | 'deleteBook'>;

/** A book store of this package. */
export interface GatedBooks {
  [suspendWrites](reason: string): void;
  [resumeWrites](): void;
  readonly [recoveryBooks]: BookWrites;
}

export function isGatedBooks<T extends object>(books: T): books is T & GatedBooks {
  return recoveryBooks in books;
}

/** `books` with `writeBook` and `deleteBook` refused while suspended. */
export function gateBooks<T extends BookWrites>(books: T): T & GatedBooks {
  let suspended: string | null = null;
  const change = (action: () => Promise<void>): Promise<void> =>
    suspended === null
      ? action()
      : Promise.reject(new Error(`writes are suspended: ${suspended}`));
  return {
    ...books,
    writeBook: (id, content) => change(() => books.writeBook(id, content)),
    deleteBook: (id) => change(() => books.deleteBook(id)),
    [suspendWrites]: (reason) => {
      suspended = reason;
    },
    [resumeWrites]: () => {
      suspended = null;
    },
    [recoveryBooks]: books,
  };
}
