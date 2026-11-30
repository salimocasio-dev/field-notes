import 'dart:typed_data';

/// A file the learner chose to import into the Biblioteca: its name as the
/// picker reported it, and its whole contents.
///
/// [bytes] is kept as given, not copied.
class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  /// The file's name with its extension (`El faro.txt`). Some platforms put a
  /// path in front; callers use the part after the last `/` or `\`.
  final String name;

  /// The file's contents.
  final Uint8List bytes;

  /// The file's size in bytes.
  int get byteSize => bytes.length;
}

/// The platform's file picker for Biblioteca imports: the browser's
/// `<input type="file">` on web, the system document picker on iOS and
/// Android (both in `coqui_platform`).
abstract interface class ImportFilePicker {
  /// Opens the picker for files whose extension is one of [allowedExtensions]
  /// (lower case, without the dot: `['epub', 'txt', 'docx']`). Completes with
  /// the chosen file, or with null when the learner cancels.
  ///
  /// A file that was chosen but could not be read throws; it never completes
  /// as a cancel. Some platforms only suggest the filter, so callers still
  /// check the extension of the file that comes back.
  Future<PickedImportFile?> pick({required List<String> allowedExtensions});
}

/// Where the bodies of imported books live: IndexedDB on web, app-private
/// files on iOS and Android (`coqui_platform`), so a long book is not bound by
/// the few megabytes a `KeyValueStore` space holds.
///
/// An id is the book's shelf id (`ReadingText.id` in `feature_library`).
abstract interface class BookFileStore {
  /// Stores [content] under [id], replacing any body stored there before.
  ///
  /// Completes once the body can be read back with [readBook]. Throws
  /// [BookStorageFullException] when the device has no room for it; a write
  /// is never dropped silently. When a write fails, the body stored before,
  /// if any, is left as it was: a failed write never loses or half-writes it.
  Future<void> writeBook(String id, String content);

  /// The body stored under [id], or null when there is none. A body that is
  /// there but cannot be read throws; it is never reported as missing.
  Future<String?> readBook(String id);

  /// Removes the body stored under [id]. Completes normally when there is no
  /// body under [id]. Throws when a body is there and could not be removed; a
  /// failed removal is never reported as done.
  Future<void> deleteBook(String id);
}

/// What [BookFileStore.writeBook] throws when the device has no room for the
/// body: the browser's storage quota, or a full disk.
class BookStorageFullException implements Exception {
  const BookStorageFullException(this.id, [this.message]);

  /// The id of the book that did not fit.
  final String id;

  /// The platform's own error text, when there is one.
  final String? message;

  @override
  String toString() => message == null
      ? 'BookStorageFullException: no room for book "$id"'
      : 'BookStorageFullException: no room for book "$id" ($message)';
}
