import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart'
    show BookFileStore, BookStorageFullException;
import 'package:coqui_platform/src/books/book_ids.dart';

// errno values, the same on Linux, Android, macOS and iOS.
const int _enoent = 2; // no such file or directory
const int _enospc = 28; // no space left on device

/// The folder of the book bodies in a phone build.
///
/// Flutter's `Directory.systemTemp` is inside the app's private container on
/// both phones (Android `code_cache`, iOS `tmp`), so its parent is the app's
/// private data folder. This stands in for path_provider, which is not
/// allowlisted (see the request in `coqui/requests/`).
Directory defaultBookDirectory() {
  final app = Directory.systemTemp.parent;
  if (Platform.isAndroid) return Directory('${app.path}/files/coqui_books');
  if (Platform.isIOS) {
    return Directory('${app.path}/Library/Application Support/coqui_books');
  }
  return Directory('${Directory.systemTemp.path}/coqui_books');
}

/// The [BookFileStore] of a phone build: one app-private file per book in
/// [root]. A write goes to a temporary file first and is renamed over the
/// book, so a failed write leaves the earlier body as it was.
class IoBookFileStore implements BookFileStore {
  IoBookFileStore(this.root);

  /// The folder that holds the books.
  final Directory root;

  int _seq = 0;

  String _path(String id) => '${root.path}/${bookFileName(id)}';

  @override
  Future<void> writeBook(String id, String content) async {
    final name = bookFileName(id);
    final tmp =
        '${root.path}/$name.${DateTime.now().microsecondsSinceEpoch}-${_seq++}.tmp';
    try {
      await root.create(recursive: true);
      await File(tmp).writeAsString(content, flush: true);
      await File(tmp).rename('${root.path}/$name');
    } catch (e) {
      try {
        await File(tmp).delete();
      } catch (_) {}
      if (e is FileSystemException && e.osError?.errorCode == _enospc) {
        throw BookStorageFullException(id, e.osError?.message ?? e.message);
      }
      rethrow;
    }
  }

  @override
  Future<String?> readBook(String id) async {
    try {
      return await File(_path(id)).readAsString();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _enoent) return null;
      rethrow;
    }
  }

  @override
  Future<void> deleteBook(String id) async {
    try {
      await File(_path(id)).delete();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _enoent) return;
      rethrow;
    }
  }
}
