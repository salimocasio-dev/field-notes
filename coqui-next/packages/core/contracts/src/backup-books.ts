// coqui_platform web_book_file_store.dart and io_book_file_store.dart

/** IndexedDB database of imported book bodies. */
export const BOOK_DB_NAME = 'coqui_books';
/** The IndexedDB version the web book store opens. */
export const BOOK_DB_VERSION = 1;
/** Object store: key is the book id, value is the body string. */
export const BOOK_DB_STORE = 'books';
/** The folder of book files on phones, inside the app's support folder. */
export const BOOK_FOLDER_NAME = 'coqui_books';
