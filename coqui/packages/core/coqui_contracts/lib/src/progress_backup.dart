/// The one backup file: the seams that make it, check it, open it and erase
/// everything, and the optional listing capabilities they need.
///
/// Pure Dart. Design: docs/proyecto/40-word-names-and-backup.md, part 2.
library;

import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/book_import.dart';
import 'package:coqui_contracts/src/platform.dart';

/// The `format` every backup file names. A file that does not say this is
/// not a backup file.
const String kBackupFormat = 'coqui-progress';

/// The backup file version this app makes. The app reads this version and
/// older ones, converting them, and refuses a newer one.
const int kBackupVersion = 1;

/// Every saved key that starts with this goes into the backup file, except
/// [kBackupExcludedKeys].
const String kBackupKeyPrefix = 'coqui.';

/// Saved keys that start with [kBackupKeyPrefix] but never go into the backup
/// file:
/// - `coqui.palabras.v1`: the old Spanish copy, which must never come back.
/// - `coqui.hablaprueba.run`: voice-test diagnostics.
const List<String> kBackupExcludedKeys = [
  'coqui.palabras.v1',
  'coqui.hablaprueba.run',
];

/// Whether the saved key [key] goes into the backup file: it starts with
/// [kBackupKeyPrefix] and is not one of [kBackupExcludedKeys].
bool isBackupKey(String key) =>
    key.startsWith(kBackupKeyPrefix) && !kBackupExcludedKeys.contains(key);

/// The name of a backup file made at [made]: `coqui-progress-2026-12-08.json`.
///
/// Uses the year, month and day of [made] exactly as given (month and day
/// padded to two digits, year to four), so a local [made] gives the learner's
/// own day.
String backupFileName(DateTime made) {
  final y = made.year.toString().padLeft(4, '0');
  final m = made.month.toString().padLeft(2, '0');
  final d = made.day.toString().padLeft(2, '0');
  return 'coqui-progress-$y-$m-$d.json';
}

/// Optional interface for a [KeyValueStore] that can list its keys.
///
/// Kept separate from [KeyValueStore] (same pattern as
/// [DeletableKeyValueStore]): adding a member to [KeyValueStore] would break
/// stores implemented in other packages. Read it through
/// [KeyValueStoreKeys.keys].
abstract interface class ListableKeyValueStore {
  /// Every key this store holds a value for, each exactly as
  /// [KeyValueStore.read] takes it (a store over a key prefix lists its keys
  /// without that prefix). The order is not specified.
  ///
  /// A new collection each call: writing or deleting keys afterwards does not
  /// change it, so a caller may delete while it iterates. A store over the
  /// whole storage may list keys other code wrote; callers keep only the keys
  /// they want ([isBackupKey] for the backup file). Throws when the keys
  /// cannot be listed; a failed listing is never reported as empty.
  Iterable<String> keys();
}

/// Key-listing helpers on [KeyValueStore], delegating to
/// [ListableKeyValueStore] when implemented.
extension KeyValueStoreKeys on KeyValueStore {
  /// Whether this store implements [ListableKeyValueStore].
  bool get supportsKeyListing => this is ListableKeyValueStore;

  /// Delegates to [ListableKeyValueStore.keys].
  ///
  /// Throws [UnsupportedError] when this store does not implement
  /// [ListableKeyValueStore]: an empty list would make a backup that quietly
  /// left everything out. Check [supportsKeyListing] first.
  Iterable<String> keys() {
    final s = this;
    if (s is ListableKeyValueStore) {
      return (s as ListableKeyValueStore).keys();
    }
    throw UnsupportedError(
      '$runtimeType does not implement ListableKeyValueStore',
    );
  }
}

/// Optional interface for a [BookFileStore] that can list the ids of the
/// bodies it holds.
///
/// Kept separate from [BookFileStore] (same pattern as
/// [DeletableKeyValueStore]). Read it through [BookFileStoreIds.bookIds].
abstract interface class ListableBookFileStore {
  /// The id of every body [BookFileStore.readBook] would return, in no
  /// particular order. A new list each call. Throws when the ids cannot be
  /// listed; a failed listing is never reported as empty.
  Future<List<String>> bookIds();
}

/// Book-id listing helpers on [BookFileStore], delegating to
/// [ListableBookFileStore] when implemented.
extension BookFileStoreIds on BookFileStore {
  /// Whether this store implements [ListableBookFileStore].
  bool get supportsBookIdListing => this is ListableBookFileStore;

  /// Delegates to [ListableBookFileStore.bookIds], or returns a future that
  /// fails with [UnsupportedError] when this store does not implement it.
  Future<List<String>> bookIds() {
    final s = this;
    return s is ListableBookFileStore
        ? (s as ListableBookFileStore).bookIds()
        : Future<List<String>>.error(
            UnsupportedError(
              '$runtimeType does not implement ListableBookFileStore',
            ),
          );
  }
}

/// Saves a file the learner keeps outside the app: a download on the web; on
/// Android, a folder the learner picks; on iOS, the app's Documents folder,
/// which shows in Files (`coqui_platform`).
abstract interface class BackupFileSaver {
  /// Saves [text] as UTF-8 in a file named [fileName].
  ///
  /// Completes with where it went, in a few words the learner is shown
  /// (`Saved to <place>.`), or with null when the learner cancels. A save that
  /// was asked for but failed throws; it never completes as a cancel.
  Future<String?> save(String fileName, String text);
}

/// Why a backup file was refused, or could not be opened.
enum BackupFileReason {
  /// The text is not a JSON object, or its `format` is not [kBackupFormat].
  notBackup,

  /// Its `version` is newer than [kBackupVersion]: update the app first.
  newerVersion,

  /// It says it is a backup but a part of it fails its check.
  damaged,

  /// A write failed while opening it; the progress from before was put back.
  writeFailed,
}

/// What [ProgressBackup.inspect] and [ProgressBackup.restore] throw when a
/// backup file is refused or could not be opened. Nothing was changed.
class BackupFileException implements Exception {
  const BackupFileException(this.reason, [this.detail]);

  /// Why.
  final BackupFileReason reason;

  /// What failed, for logs; never shown to the learner.
  final String? detail;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BackupFileException &&
          other.reason == reason &&
          other.detail == detail;

  @override
  int get hashCode => Object.hash(reason, detail);

  @override
  String toString() => detail == null
      ? 'BackupFileException: ${reason.name}'
      : 'BackupFileException: ${reason.name} ($detail)';
}

/// What a backup file holds, shown to the learner before they replace their
/// progress with it.
class BackupSummary {
  BackupSummary({
    required this.made,
    required this.build,
    required Map<String, int> wordsByLanguage,
    required this.streakDays,
    required this.totalMinutes,
    required this.bookCount,
    required this.savedVideoCount,
  }) : wordsByLanguage = Map.unmodifiable(wordsByLanguage);

  /// When the file was made.
  final DateTime made;

  /// The build of the app that made it (`412`, or `dev`).
  final String build;

  /// For each `Language.code` with a word file in the backup, how many words
  /// it holds. A language without a word file is left out. Unmodifiable.
  final Map<String, int> wordsByLanguage;

  /// The length of the streak the file holds, in days.
  final int streakDays;

  /// Minutes of study the file holds, all languages together.
  final int totalMinutes;

  /// Books on the Biblioteca shelf the file holds.
  final int bookCount;

  /// Videos the file holds as saved.
  final int savedVideoCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BackupSummary &&
          other.made == made &&
          other.build == build &&
          const MapEquality<String, int>().equals(
            other.wordsByLanguage,
            wordsByLanguage,
          ) &&
          other.streakDays == streakDays &&
          other.totalMinutes == totalMinutes &&
          other.bookCount == bookCount &&
          other.savedVideoCount == savedVideoCount;

  @override
  int get hashCode => Object.hash(
    made,
    build,
    const MapEquality<String, int>().hash(wordsByLanguage),
    streakDays,
    totalMinutes,
    bookCount,
    savedVideoCount,
  );

  @override
  String toString() =>
      'BackupSummary(made: $made, build: $build, '
      'wordsByLanguage: $wordsByLanguage, streakDays: $streakDays, '
      'totalMinutes: $totalMinutes, bookCount: $bookCount, '
      'savedVideoCount: $savedVideoCount)';
}

/// The one backup file of everything the learner made on this device, and
/// "start over". The app implements it (it is the only package that sees
/// every store); screens reach it as the optional `Services.progressBackup`.
abstract interface class ProgressBackup {
  /// Writes out every store and the Town save queue, then returns the backup
  /// file's text: a JSON object with `format` ([kBackupFormat]), `version`
  /// ([kBackupVersion]), `made` (ISO 8601 with offset), `build`, `keys` (every
  /// saved key [isBackupKey] accepts, its text exactly as saved) and `books`
  /// (every book body by id, as stored). Sound clip caches are not included.
  ///
  /// It does not save the file anywhere: pass it to [BackupFileSaver.save]
  /// with [backupFileName]. Throws when a key or book cannot be read; it never
  /// returns a file with parts missing.
  Future<String> makeFile();

  /// Checks [text] as a backup file and says what it holds, without writing
  /// anything.
  ///
  /// Throws [BackupFileException] with [BackupFileReason.notBackup] when
  /// [text] is not a JSON object or its `format` is not [kBackupFormat];
  /// [BackupFileReason.newerVersion] when its `version` is newer than
  /// [kBackupVersion]; [BackupFileReason.damaged] when its `version` is not a
  /// whole number of at least 1, or any part fails its check (each language's
  /// word file, the shared file, each Town save, and the `keys` and `books`
  /// maps).
  BackupSummary inspect(String text);

  /// Replaces all of this device's progress with the backup file [text]: all
  /// or nothing.
  ///
  /// Checks [text] as [inspect] does first, and throws the same
  /// [BackupFileException] before writing anything. It then deletes every key
  /// [isBackupKey] accepts, the old `coqui.palabras.v1` and every book, and
  /// writes the file's keys (reading each back) and books. When any write
  /// fails, every key and book already written from the file is deleted, the
  /// progress kept from before is written back, and it throws
  /// [BackupFileReason.writeFailed]: a key or book the device did not have
  /// before never survives a failed restore. On success the app's stores read
  /// the restored progress, as after a cold start.
  Future<void> restore(String text);

  /// Start over: deletes every saved key that starts with [kBackupKeyPrefix]
  /// (the old `coqui.palabras.v1` and [kBackupExcludedKeys] too) and every
  /// book, in every language. The app's stores then read an empty device, as
  /// at a first start.
  ///
  /// Throws when a key or book could not be deleted; it never reports a
  /// partial erase as done.
  Future<void> eraseAll();
}
