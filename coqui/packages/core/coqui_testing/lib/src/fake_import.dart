import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Scripted [ImportFilePicker] fake for tests.
///
/// What it does: answers each [pick] with the next entry of [answers], in
/// order. A `null` entry is the learner cancelling. Every `allowedExtensions`
/// list it is given is copied into [asked], in call order. When [answers] is
/// empty, [pick] throws a [StateError]; the call is still recorded in [asked].
/// [answers] is public and mutable, so tests can queue more after construction.
///
/// What it does not do: no real platform picker, and it does not filter by
/// extension; it returns whatever is queued.
class FakeImportFilePicker implements ImportFilePicker {
  FakeImportFilePicker([Iterable<PickedImportFile?> answers = const []])
    : answers = List.of(answers);

  /// The queued answers, next first. A `null` entry is the learner cancelling.
  final List<PickedImportFile?> answers;

  /// The `allowedExtensions` of every [pick] call, in call order (copies).
  final List<List<String>> asked = [];

  @override
  Future<PickedImportFile?> pick({
    required List<String> allowedExtensions,
  }) async {
    asked.add(List.unmodifiable(allowedExtensions));
    if (answers.isEmpty) {
      throw StateError('FakeImportFilePicker: no answer queued for pick');
    }
    return answers.removeAt(0);
  }
}

/// In-memory [BookFileStore] fake for tests.
///
/// What it does: keeps book bodies in a map by id. When [quotaBytes] is set,
/// the UTF-8 byte length of all stored bodies together may not pass it; a
/// [writeBook] that would pass it throws [BookStorageFullException] and leaves
/// everything stored as it was. A body being replaced under the same id does
/// not count against the new write. [readError] and [deleteError], when set,
/// are thrown by [readBook] and [deleteBook] for ids that have a body.
///
/// What it does not do: no persistence and no real device storage. Injected
/// failures apply only to ids that have a body, matching the contract: a
/// missing body reads as null and deletes normally. Books seeded through the
/// constructor are not checked against the quota.
class FakeBookFileStore implements BookFileStore {
  FakeBookFileStore({
    this.quotaBytes,
    Map<String, String>? books,
    this.readError,
    this.deleteError,
  }) : _books = Map.of(books ?? const {});

  final Map<String, String> _books;

  /// The most UTF-8 bytes all bodies together may use; null means no limit.
  int? quotaBytes;

  /// Thrown by [readBook] for an id that has a body, when not null.
  Object? readError;

  /// Thrown by [deleteBook] for an id that has a body, when not null.
  Object? deleteError;

  /// A snapshot of the stored bodies by id, for inspection.
  Map<String, String> get books => Map.unmodifiable(_books);

  /// Total UTF-8 bytes of all stored bodies.
  int get bytesUsed =>
      _books.values.fold(0, (sum, body) => sum + utf8.encode(body).length);

  @override
  Future<void> writeBook(String id, String content) async {
    var used = utf8.encode(content).length;
    for (final entry in _books.entries) {
      if (entry.key != id) used += utf8.encode(entry.value).length;
    }
    final quota = quotaBytes;
    if (quota != null && used > quota) {
      throw BookStorageFullException(id, 'quota of $quota bytes');
    }
    _books[id] = content;
  }

  @override
  Future<String?> readBook(String id) async {
    final body = _books[id];
    if (body == null) return null;
    if (readError != null) throw readError!;
    return body;
  }

  @override
  Future<void> deleteBook(String id) async {
    if (!_books.containsKey(id)) return;
    if (deleteError != null) throw deleteError!;
    _books.remove(id);
  }
}
