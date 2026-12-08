import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart'
    show BookFileStore, BookStorageFullException, ListableBookFileStore;
import 'package:coqui_platform/src/books/book_ids.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

// errno values, the same on Linux, Android, macOS and iOS.
const int _enoent = 2; // no such file or directory
const int _enospc = 28; // no space left on device

/// The folder of the book bodies in a phone build: `coqui_books` inside the
/// app's private application support folder, from path_provider.
///
/// That is `files/coqui_books` on Android and
/// `Library/Application Support/coqui_books` on iOS, the same folders as
/// before path_provider was used, so books already stored are still found.
/// path_provider creates the support folder when it is missing.
Future<Directory> defaultBookDirectory({
  @visibleForTesting
  Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory,
}) async {
  final support = await supportDirectory();
  return Directory('${support.path}/coqui_books');
}

/// The [BookFileStore] of a phone build: one app-private file per book in
/// the books folder. A write goes to a temporary file first and is renamed
/// over the book, so a failed write leaves the earlier body as it was.
class IoBookFileStore implements BookFileStore, ListableBookFileStore {
  /// A store over the folder [root], known now.
  IoBookFileStore(Directory root) : this.resolving(() async => root);

  /// A store whose folder is looked up at the first use. The folder is kept
  /// once it is found; a failed lookup is tried again at the next call.
  IoBookFileStore.resolving(Future<Directory> Function() resolve)
    : _resolve = resolve;

  final Future<Directory> Function() _resolve;
  Directory? _root;

  int _seq = 0;

  Future<Directory> _folder() async => _root ??= await _resolve();

  @override
  Future<void> writeBook(String id, String content) async {
    final name = bookFileName(id);
    String? tmp;
    try {
      final root = await _folder();
      tmp =
          '${root.path}/$name.${DateTime.now().microsecondsSinceEpoch}-${_seq++}.tmp';
      await root.create(recursive: true);
      await File(tmp).writeAsString(content, flush: true);
      await File(tmp).rename('${root.path}/$name');
    } catch (e) {
      if (tmp != null) {
        try {
          await File(tmp).delete();
        } catch (_) {}
      }
      if (e is FileSystemException && e.osError?.errorCode == _enospc) {
        throw BookStorageFullException(id, e.osError?.message ?? e.message);
      }
      rethrow;
    }
  }

  @override
  Future<String?> readBook(String id) async {
    final name = bookFileName(id);
    final root = await _folder();
    try {
      return await File('${root.path}/$name').readAsString();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _enoent) return null;
      rethrow;
    }
  }

  @override
  Future<void> deleteBook(String id) async {
    final name = bookFileName(id);
    final root = await _folder();
    try {
      await File('${root.path}/$name').delete();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _enoent) return;
      rethrow;
    }
  }

  @override
  Future<List<String>> bookIds() async {
    final root = await _folder();
    if (!await root.exists()) return [];
    final ids = <String>[];
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! File) continue;
      final id = bookIdFromFileName(
        entry.path.split(Platform.pathSeparator).last,
      );
      if (id != null) ids.add(id);
    }
    return ids;
  }
}
