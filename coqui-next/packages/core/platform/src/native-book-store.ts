// coqui_platform io/io_book_file_store.dart: the names are made here, the file I/O is native.
import { BookStorageFullError, type BookFileStore, type ListableBookFileStore } from '@coqui/contracts';
import { bookFileName, bookIdFromFileName } from './book-ids';
import { errorCode, errorMessage } from './native-error';
import { nativeStoragePlugin, type NativeStoragePlugin } from './plugins';

/** One app-private file per book in the `coqui_books` folder, written atomically. */
export function createNativeBookFileStore(
  plugin: NativeStoragePlugin = nativeStoragePlugin,
): BookFileStore & ListableBookFileStore {
  return {
    async writeBook(id, content) {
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

    async readBook(id) {
      const { content } = await plugin.booksRead({ fileName: bookFileName(id) });
      return content ?? null;
    },

    async deleteBook(id) {
      await plugin.booksDelete({ fileName: bookFileName(id) });
    },

    async bookIds() {
      const { fileNames } = await plugin.booksList();
      return fileNames.map(bookIdFromFileName).filter((id): id is string => id !== null);
    },
  };
}
