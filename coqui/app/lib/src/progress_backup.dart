/// The one backup file of everything the learner made on this device, opening it all or nothing, and start over.
/// Design: docs/proyecto/40-word-names-and-backup.md, part 2.
library;

import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';

final RegExp _languageFileKey = RegExp(r'^coqui\.([^.\s]+)\.palabras\.v1$');
final RegExp _townSaveKey = RegExp(r'^coqui\.town_[^.\s]+\.town_save$');

/// The old Spanish copy: never in a file, kept only so a failed restore puts it back.
const String _legacyPalabrasKey = 'coqui.palabras.v1';

/// The app's [ProgressBackup] on the progress space (every `coqui.` key of the storage) and the book store.
///
/// After [restore] and [eraseAll] the app's stores still hold the old state: the app starts again ([onRestored],
/// [onErased]).
class AppProgressBackup implements ProgressBackup {
  /// [keys] must be listable and deletable, and [books] listable; otherwise an [ArgumentError].
  AppProgressBackup({
    required KeyValueStore keys,
    required BookFileStore books,
    required this.build,
    required this.clock,
    required this.flush,
    required this.onRestored,
    required this.onErased,
  }) : _keys = keys,
       _books = books {
    if (keys is! ListableKeyValueStore || keys is! DeletableKeyValueStore) {
      throw ArgumentError.value(keys, 'keys', 'must be listable and deletable');
    }
    if (books is! ListableBookFileStore) {
      throw ArgumentError.value(books, 'books', 'must be listable');
    }
  }

  final KeyValueStore _keys;
  final BookFileStore _books;

  /// The build written into every file (`412`, or `dev`).
  final String build;
  final Clock clock;

  /// Writes out every store and the Town save queue.
  final Future<void> Function() flush;

  /// Called once a restore has written everything: the app starts again on the restored progress.
  final void Function() onRestored;

  /// Called once everything is erased: the app starts again on an empty device.
  final void Function() onErased;

  @override
  Future<String> makeFile() async {
    await flush();
    final keys = <String, String>{};
    for (final k in _sorted(_keys.keys().where(isBackupKey))) {
      final v = _keys.read(k);
      if (v != null) keys[k] = v;
    }
    final books = <String, String>{};
    for (final id in _sorted(await _books.bookIds())) {
      final body = await _books.readBook(id);
      if (body == null) {
        throw StateError('Book $id is listed but has no body.');
      }
      books[id] = body;
    }
    return jsonEncode({
      'format': kBackupFormat,
      'version': kBackupVersion,
      'made': _isoWithOffset(
        DateTime.fromMillisecondsSinceEpoch(clock.nowMs()),
      ),
      'build': build,
      'keys': keys,
      'books': books,
    });
  }

  @override
  BackupSummary inspect(String text) {
    Never damaged(String detail) =>
        throw BackupFileException(BackupFileReason.damaged, detail);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw BackupFileException(BackupFileReason.notBackup, e.message);
    }
    if (decoded is! Map || decoded['format'] != kBackupFormat) {
      throw const BackupFileException(
        BackupFileReason.notBackup,
        'not a backup file',
      );
    }
    final version = decoded['version'];
    if (version is! int || version < 1) damaged('version: $version');
    if (version > kBackupVersion) {
      throw BackupFileException(
        BackupFileReason.newerVersion,
        'version $version',
      );
    }
    final madeText = decoded['made'];
    final made = madeText is String ? DateTime.tryParse(madeText) : null;
    if (made == null) damaged('made');
    final build = decoded['build'];
    if (build is! String) damaged('build');
    final keys = decoded['keys'];
    if (keys is! Map) damaged('keys');
    for (final e in keys.entries) {
      final k = e.key;
      if (k is! String || !isBackupKey(k)) damaged('key $k');
      if (e.value is! String) damaged('value of $k');
    }
    final books = decoded['books'];
    if (books is! Map) damaged('books');
    for (final e in books.entries) {
      final id = e.key;
      if (id is! String || id.isEmpty) damaged('book id $id');
      if (e.value is! String) damaged('body of book $id');
    }
    final words = <String, int>{};
    for (final e in keys.entries) {
      final k = e.key as String;
      final v = e.value as String;
      final language = _languageFileKey.firstMatch(k)?.group(1);
      if (language != null) {
        final why = PalabrasStore.checkFile(v);
        if (why != null) damaged('$k: $why');
        words[language] = _wordCount(v);
      } else if (k == PalabrasStore.sharedStorageKey) {
        final why = SharedProgress.checkFile(v);
        if (why != null) damaged('$k: $why');
      } else if (_townSaveKey.hasMatch(k)) {
        try {
          final save = jsonDecode(v);
          if (save is! Map) throw const FormatException('not an object');
          TownSave.fromJson(save.cast<String, dynamic>());
        } on Object catch (e) {
          damaged('$k: $e');
        }
      }
    }
    var streakDays = 0;
    var totalMinutes = 0;
    final shared = keys[PalabrasStore.sharedStorageKey];
    if (shared is String) {
      final stores = ProgressStores(
        _MemoryStore({PalabrasStore.sharedStorageKey: shared}),
        clock,
      );
      try {
        streakDays = stores.streak;
        totalMinutes = stores.minutes.floor();
      } finally {
        stores.dispose();
      }
    }
    return BackupSummary(
      made: made,
      build: build,
      wordsByLanguage: words,
      streakDays: streakDays,
      totalMinutes: totalMinutes,
      bookCount: _countEntries(keys['coqui.biblioteca.texts']),
      savedVideoCount: _countEntries(
        keys['coqui.video.saved'],
        skip: (m) => m['kind'] == 'playlist',
      ),
    );
  }

  @override
  Future<void> restore(String text) async {
    inspect(text);
    final decoded = jsonDecode(text) as Map;
    final fileKeys = (decoded['keys'] as Map).cast<String, String>();
    final fileBooks = (decoded['books'] as Map).cast<String, String>();
    await flush();

    final keptKeys = <String, String>{};
    final keptBooks = <String, String>{};
    try {
      for (final k in _keys.keys()) {
        if (!isBackupKey(k) && k != _legacyPalabrasKey) continue;
        final v = _keys.read(k);
        if (v != null) keptKeys[k] = v;
      }
      for (final id in await _books.bookIds()) {
        final body = await _books.readBook(id);
        if (body == null) {
          throw StateError('Book $id is listed but has no body.');
        }
        keptBooks[id] = body;
      }
    } on Object catch (e) {
      throw BackupFileException(
        BackupFileReason.writeFailed,
        'could not keep the current progress: $e',
      );
    }

    final writtenKeys = <String>[];
    final writtenBooks = <String>[];
    try {
      for (final k in keptKeys.keys) {
        await _keys.delete(k);
      }
      for (final id in keptBooks.keys) {
        await _books.deleteBook(id);
      }
      for (final e in fileKeys.entries) {
        writtenKeys.add(e.key);
        await _keys.write(e.key, e.value);
        if (_keys.read(e.key) != e.value) {
          throw StateError('${e.key} did not read back as written');
        }
      }
      for (final e in fileBooks.entries) {
        writtenBooks.add(e.key);
        await _books.writeBook(e.key, e.value);
      }
    } on Object catch (e) {
      for (final k in writtenKeys) {
        await _quietly(() => _keys.delete(k));
      }
      for (final id in writtenBooks) {
        await _quietly(() => _books.deleteBook(id));
      }
      for (final entry in keptKeys.entries) {
        await _quietly(() => _keys.write(entry.key, entry.value));
      }
      for (final entry in keptBooks.entries) {
        await _quietly(() => _books.writeBook(entry.key, entry.value));
      }
      throw BackupFileException(BackupFileReason.writeFailed, '$e');
    }
    onRestored();
  }

  @override
  Future<void> eraseAll() async {
    await flush();
    for (final k in _keys.keys()) {
      if (k.startsWith(kBackupKeyPrefix)) await _keys.delete(k);
    }
    for (final id in await _books.bookIds()) {
      await _books.deleteBook(id);
    }
    onErased();
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object {
    // best effort: the rest of the put-back still runs
  }
}

List<String> _sorted(Iterable<String> items) => items.toList()..sort();

int _wordCount(String fileText) {
  final words = (jsonDecode(fileText) as Map)['palabras'];
  return words is Map ? words.length : 0;
}

/// The entries of the JSON list in [text] that are maps with a non-empty string `id`, and not [skip]ped.
int _countEntries(Object? text, {bool Function(Map m)? skip}) {
  if (text is! String) return 0;
  try {
    final list = jsonDecode(text);
    if (list is! List) return 0;
    var n = 0;
    for (final item in list) {
      if (item is! Map) continue;
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      if (skip != null && skip(item)) continue;
      n++;
    }
    return n;
  } on Object {
    return 0;
  }
}

/// `2026-12-08T14:03:00-04:00`: local time, seconds, and the offset as `+HH:MM` or `-HH:MM`.
String _isoWithOffset(DateTime local) {
  String two(int n) => n.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  final sign = offset.isNegative ? '-' : '+';
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}T${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
}

/// A throwaway store holding only what a file carries, to read its streak and minutes.
class _MemoryStore implements KeyValueStore {
  _MemoryStore(this._values);

  final Map<String, String> _values;

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}
