// book_import.dart: BookFileStore (the file picker types are not ported)
/** Where the bodies of imported books live. `id` is the book's shelf id. */
export interface BookFileStore {
  /**
   * Stores `content`, replacing an earlier body. Rejects with `BookStorageFullError`
   * when there is no room; a failed write leaves the earlier body as it was.
   */
  writeBook(id: string, content: string): Promise<void>;
  /** The stored body or null. A body that cannot be read rejects. */
  readBook(id: string): Promise<string | null>;
  /** Removes the body; resolves when there is none. */
  deleteBook(id: string): Promise<void>;
}

// book_import.dart: BookStorageFullException
export class BookStorageFullError extends Error {
  override readonly name = 'BookStorageFullError';

  constructor(
    readonly id: string,
    /** The platform's own error text, when there is one. */
    readonly detail: string | null = null,
  ) {
    super(`no room for book "${id}"${detail === null ? '' : ` (${detail})`}`);
  }
}
