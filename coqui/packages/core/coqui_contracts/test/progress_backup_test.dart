import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _PlainStore implements KeyValueStore {
  @override
  String? read(String key) => null;

  @override
  Future<void> write(String key, String value) async {}
}

class _ListStore implements KeyValueStore, ListableKeyValueStore {
  final Map<String, String> map = {'a': '1', 'b': '2'};

  @override
  String? read(String key) => map[key];

  @override
  Future<void> write(String key, String value) async => map[key] = value;

  @override
  Iterable<String> keys() => List.of(map.keys);
}

class _PlainBooks implements BookFileStore {
  @override
  Future<void> writeBook(String id, String content) async {}

  @override
  Future<String?> readBook(String id) async => null;

  @override
  Future<void> deleteBook(String id) async {}
}

class _ListBooks extends _PlainBooks implements ListableBookFileStore {
  @override
  Future<List<String>> bookIds() async => ['x', 'y'];
}

class _Saver implements BackupFileSaver {
  _Saver(this.place);
  final String? place;

  @override
  Future<String?> save(String fileName, String text) async => place;
}

BackupSummary _summary({
  DateTime? made,
  String build = '412',
  Map<String, int> words = const {'es': 10, 'it': 3},
  int streak = 4,
  int minutes = 90,
  int books = 2,
  int videos = 5,
}) => BackupSummary(
  made: made ?? DateTime.utc(2026, 12, 8),
  build: build,
  wordsByLanguage: words,
  streakDays: streak,
  totalMinutes: minutes,
  bookCount: books,
  savedVideoCount: videos,
);

void main() {
  test('constants', () {
    expect(kBackupFormat, 'coqui-progress');
    expect(kBackupVersion, 1);
    expect(kBackupKeyPrefix, 'coqui.');
    expect(kBackupExcludedKeys, ['coqui.palabras.v1', 'coqui.hablaprueba.run']);
  });

  test('isBackupKey', () {
    for (final k in [
      'coqui.shared.v1',
      'coqui.es.palabras.v1',
      'coqui.town_es.town_save',
      'coqui.biblioteca.body:abc',
    ]) {
      expect(isBackupKey(k), isTrue, reason: k);
    }
    for (final k in [
      'coqui.palabras.v1',
      'coqui.hablaprueba.run',
      'other.key',
      'coquiX',
      '',
      'Coqui.shared.v1',
    ]) {
      expect(isBackupKey(k), isFalse, reason: k);
    }
  });

  test('backupFileName', () {
    expect(
      backupFileName(DateTime(2026, 12, 8, 14, 3)),
      'coqui-progress-2026-12-08.json',
    );
    expect(
      backupFileName(DateTime(2027, 1, 5)),
      'coqui-progress-2027-01-05.json',
    );
    expect(
      backupFileName(DateTime.utc(2026, 3, 9, 23)),
      'coqui-progress-2026-03-09.json',
    );
  });

  group('KeyValueStoreKeys', () {
    test('plain store does not list', () {
      final KeyValueStore s = _PlainStore();
      expect(s.supportsKeyListing, isFalse);
      expect(() => s.keys(), throwsUnsupportedError);
    });

    test('listable store delegates and snapshots', () {
      final store = _ListStore();
      final KeyValueStore s = store;
      expect(s.supportsKeyListing, isTrue);
      final listed = s.keys();
      expect(listed.toList(), ['a', 'b']);
      store.map.remove('a');
      expect(listed.toList(), ['a', 'b']);
      expect(s.keys().toList(), ['b']);
    });
  });

  group('BookFileStoreIds', () {
    test('plain store does not list', () async {
      final BookFileStore s = _PlainBooks();
      expect(s.supportsBookIdListing, isFalse);
      await expectLater(s.bookIds(), throwsUnsupportedError);
    });

    test('listable store delegates', () async {
      final BookFileStore s = _ListBooks();
      expect(s.supportsBookIdListing, isTrue);
      expect(await s.bookIds(), ['x', 'y']);
    });
  });

  test('BackupFileSaver returns the place, or null on cancel', () async {
    final BackupFileSaver ok = _Saver('Downloads');
    final BackupFileSaver cancel = _Saver(null);
    expect(await ok.save('f.json', '{}'), 'Downloads');
    expect(await cancel.save('f.json', '{}'), isNull);
  });

  group('BackupFileException', () {
    test('reasons in order', () {
      expect(BackupFileReason.values.map((r) => r.name), [
        'notBackup',
        'newerVersion',
        'damaged',
        'writeFailed',
      ]);
    });

    test('equality and hashCode', () {
      const a = BackupFileException(BackupFileReason.damaged, 'x');
      const b = BackupFileException(BackupFileReason.damaged, 'x');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a == const BackupFileException(BackupFileReason.notBackup, 'x'),
        isFalse,
      );
      expect(
        a == const BackupFileException(BackupFileReason.damaged, 'y'),
        isFalse,
      );
      expect(a == const BackupFileException(BackupFileReason.damaged), isFalse);
      expect(
        const BackupFileException(BackupFileReason.damaged),
        const BackupFileException(BackupFileReason.damaged),
      );
    });

    test('toString, is Exception', () {
      expect(
        const BackupFileException(BackupFileReason.damaged).toString(),
        'BackupFileException: damaged',
      );
      expect(
        const BackupFileException(BackupFileReason.writeFailed, 'k').toString(),
        'BackupFileException: writeFailed (k)',
      );
      expect(
        const BackupFileException(BackupFileReason.damaged),
        isA<Exception>(),
      );
    });
  });

  group('BackupSummary', () {
    test('equal across map insertion order', () {
      final a = _summary(words: {'es': 10, 'it': 3});
      final b = _summary(words: {'it': 3, 'es': 10});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('each field matters', () {
      final base = _summary();
      expect(base == _summary(made: DateTime.utc(2026, 12, 9)), isFalse);
      expect(base == _summary(build: 'dev'), isFalse);
      expect(base == _summary(words: {'es': 10}), isFalse);
      expect(base == _summary(streak: 5), isFalse);
      expect(base == _summary(minutes: 91), isFalse);
      expect(base == _summary(books: 3), isFalse);
      expect(base == _summary(videos: 6), isFalse);
    });

    test('wordsByLanguage is unmodifiable and a copy', () {
      final src = {'es': 1};
      final s = _summary(words: src);
      expect(() => s.wordsByLanguage['es'] = 2, throwsUnsupportedError);
      src['es'] = 99;
      src['it'] = 1;
      expect(s.wordsByLanguage, {'es': 1});
    });

    test('toString has every field', () {
      final t = _summary().toString();
      for (final part in [
        '2026-12-08',
        '412',
        'es: 10',
        'it: 3',
        '4',
        '90',
        '2',
        '5',
      ]) {
        expect(t, contains(part));
      }
    });
  });
}
