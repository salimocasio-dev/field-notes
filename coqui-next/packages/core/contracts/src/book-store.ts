// book_import.dart: PickedImportFile, ImportFilePicker and BookFileStore
// (`Uint8List` is `Uint8Array`; `byteSize` is `bytes.length`).

// book_import.dart: PickedImportFile
/** A file the learner chose to import into the Biblioteca. `bytes` is kept as given, not copied. */
export interface PickedImportFile {
  /**
   * The file's name with its extension (`El faro.txt`). Some platforms put a path in front;
   * callers use the part after the last `/` or `\`.
   */
  readonly name: string;
  /** The file's contents. */
  readonly bytes: Uint8Array;
}

// book_import.dart: ImportFilePicker
/** The platform's file picker for Biblioteca imports (`@coqui/platform`). */
export interface ImportFilePicker {
  /**
   * Opens the picker for files whose extension is one of `allowedExtensions` (lower case,
   * without the dot: `['epub', 'txt', 'docx']`). Resolves with the chosen file, or with
   * null when the learner cancels. A file that was chosen but could not be read rejects;
   * it never resolves as a cancel. Some platforms only suggest the filter, so callers
   * still check the extension of the file that comes back.
   */
  pick(options: { readonly allowedExtensions: readonly string[] }): Promise<PickedImportFile | null>;
}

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
