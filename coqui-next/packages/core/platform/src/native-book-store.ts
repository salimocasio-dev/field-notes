// coqui_platform io/io_book_file_store.dart: the names are made here, the file I/O is native.
import { BookStorageFullError, type BookFileStore, type ListableBookFileStore } from '@coqui/contracts';
import { bookFileName, bookIdFromFileName } from './book-ids';
import { errorCode, errorMessage } from './native-error';
import { nativeStoragePlugin, type NativeStoragePlugin } from './plugins';
import { gateBooks } from './write-gate';

// What `writeAtomically` (AtomicFiles.kt, .swift) leaves behind: `<book>.<milliseconds>-<n>.tmp`.
const STAGING_NAME = /^[0-9a-f]+\.book\.[0-9]+-[0-9]+\.tmp$/;

/** What an interrupted write can leave behind. IndexedDB has no such thing. */
export interface StagingBookFileStore {
  /** The file names of half-written books. */
  stagingNames?(): Promise<string[]>;
  deleteStaging?(name: string): Promise<void>;
}

/** One app-private file per book in the `coqui_books` folder, written atomically. */
export function createNativeBookFileStore(
  plugin: NativeStoragePlugin = nativeStoragePlugin,
): BookFileStore & ListableBookFileStore & Required<StagingBookFileStore> {
  return gateBooks({
    async writeBook(id: string, content: string) {
      const fileName = bookFileName(id);
      try {
        await plugin.booksWrite({ fileName, content });
      } catch (error) {
        if (errorCode(error) === 'STORAGE_FULL') {
          throw new BookStorageFullError(id, errorMessage(error));
        }
        throw error;
      }
    },

    async readBook(id: string) {
      const { content } = await plugin.booksRead({ fileName: bookFileName(id) });
      return content ?? null;
    },

    async deleteBook(id: string) {
      await plugin.booksDelete({ fileName: bookFileName(id) });
    },

    async bookIds() {
      const { fileNames } = await plugin.booksList();
      return fileNames.map(bookIdFromFileName).filter((id): id is string => id !== null);
    },

    async stagingNames() {
      return (await plugin.booksList()).stagingNames.filter((name) => STAGING_NAME.test(name));
    },

    async deleteStaging(name: string) {
      await plugin.booksDeleteStaging({ fileName: name });
    },
  });
}
