// coqui_platform web/web_book_file_store.dart.
import {
  BOOK_DB_NAME,
  BOOK_DB_STORE,
  BOOK_DB_VERSION,
  BookStorageFullError,
  type BookFileStore,
  type ListableBookFileStore,
} from '@coqui/contracts';
import { checkBookId } from './book-ids';
import { SingleStoreDatabase } from './idb';
import { gateBooks } from './write-gate';

function failure(what: string, name: string | null, message: string | null): Error {
  return new Error(`IndexedDB ${what} failed: ${String(name)}: ${String(message)}`);
}

/**
 * Book bodies in IndexedDB `coqui_books` v1, store `books` (key = book id, value = body).
 * Transactions are atomic, so a failed or aborted put leaves the earlier body.
 */
export function createWebBookFileStore(idb?: IDBFactory): BookFileStore & ListableBookFileStore {
  const db = new SingleStoreDatabase(idb, BOOK_DB_NAME, BOOK_DB_VERSION, BOOK_DB_STORE);
  return gateBooks({
    async writeBook(id: string, content: string) {
      checkBookId(id);
      await db.run({
        mode: 'readwrite',
        action: (store) => store.put(content, id),
        result: () => undefined,
        // web_book_file_store.dart: bookWriteError
        onError: (name, message) =>
          name === 'QuotaExceededError'
            ? new BookStorageFullError(id, message)
            : failure(`write of book "${id}"`, name, message),
      });
    },

    async readBook(id: string) {
      checkBookId(id);
      return db.run({
        mode: 'readonly',
        action: (store) => store.get(id),
        result: (request) => {
          const value: unknown = request.result;
          if (value === undefined || value === null) return null;
          if (typeof value === 'string') return value;
          throw new Error(`Book "${id}" is stored as something that is not text`);
        },
        onError: (name, message) => failure(`read of book "${id}"`, name, message),
      });
    },

    async deleteBook(id: string) {
      checkBookId(id);
      await db.run({
        mode: 'readwrite',
        action: (store) => store.delete(id),
        result: () => undefined,
        onError: (name, message) => failure(`delete of book "${id}"`, name, message),
      });
    },

    bookIds() {
      return db.run({
        mode: 'readonly',
        action: (store) => store.getAllKeys(),
        result: (request) => {
          const keys: unknown = request.result;
          if (!Array.isArray(keys)) throw new Error('IndexedDB did not list the book ids');
          return keys.filter((key): key is string => typeof key === 'string');
        },
        onError: (name, message) => failure('listing of books', name, message),
      });
    },
  });
}
