// The one backup file: made from real progress, checked without writing, opened all or nothing, and start over.
import 'dart:convert';

import 'package:app/src/progress_backup.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/listable_stores.dart';

const String _bookId = 'biblioteca-1765200000000-0';
const String _legacy = 'coqui.palabras.v1';
const String _townSaveKey = 'coqui.town_es.town_save';

final Language _french = Language(
  code: 'fr',
  englishName: 'French',
  nativeName: 'Français',
  recognitionLocale: 'fr-FR',
  direction: LanguageDirection.ltr,
  script: 'Latn',
  partnerName: 'Danny',
  callAgentId: spanishCallAgentId,
  micWords: const {
    'ready': 'Touchez et parlez',
    'listening': 'Je vous écoute',
    'thinking': 'Un instant',
    'theySpeak': 'Écoutez',
    'right': 'Très bien',
    'notYet': 'Encore',
  },
  tabNames: const {
    'library': 'Bibliothèque',
    'words': 'Mots',
    'map': 'Carte',
    'speak': 'Parler',
    'me': 'Moi',
  },
);

String _townSave() => jsonEncode(
  TownSave(
    townDay: 3,
    timeBlock: TownTimeBlock.morning,
    currentBuildingId: 'family_house',
    currentRoomId: 'family_living',
    money: 20,
    slumpLevel: 0,
    appearance: CharacterAppearance(
      bodyId: 'kid_default',
      skinToneId: 'tone_2',
      hairId: 'hair_1',
      hairColorId: 'black',
      accentColorId: 'coral',
    ),
    worldFlags: const {'characterCreated': true},
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-12-08',
  ).toJson(),
);

/// A device with real progress: words in es and fr, a streak and minutes, a Town save, a book with its place, a saved
/// video and a playlist, and the keys a backup leaves out.
class _Device {
  _Device({String bookId = _bookId, bool extras = true}) {
    final stores = ProgressStores(kv, clock);
    stores.forLanguage(Language.spanish)
      ..heard('hola', save: true)
      ..heard('adiós', save: true)
      ..addMinutes(7.5);
    stores.forLanguage(_french).heard('bonjour', save: true);
    stores.dispose();
    kv.values.addAll({
      'coqui.biblioteca.texts': jsonEncode([
        {'id': bookId, 'title': 'Un libro'},
      ]),
      'coqui.biblioteca.place:$bookId': '{"p":3}',
      'coqui.video.saved': jsonEncode([
        {'id': 'v1', 'kind': 'video'},
        {'id': 'p1', 'kind': 'playlist'},
      ]),
      _townSaveKey: _townSave(),
      if (extras) ...{
        _legacy: '{"palabras":{}}',
        'coqui.hablaprueba.run': '{"run":1}',
        'flutter.x': 'y',
      },
    });
    books.writeBook(bookId, '{"body":"Texto"}');
    kv.resetCounts();
    books.resetCounts();
  }

  final FakeClock clock = FakeClock(
    DateTime.utc(2026, 12, 8, 18).millisecondsSinceEpoch,
  );
  final ListableFakeKeyValueStore kv = ListableFakeKeyValueStore();
  final ListableFakeBookFileStore books = ListableFakeBookFileStore();
  final List<String> calls = [];

  late final AppProgressBackup backup = AppProgressBackup(
    keys: kv,
    books: books,
    build: '412',
    clock: clock,
    flush: () async => calls.add('flush'),
    onRestored: () => calls.add('restored'),
    onErased: () => calls.add('erased'),
  );

  Map<String, String> get keySnapshot => Map.of(kv.values);
  Map<String, String> get bookSnapshot => Map.of(books.books);

  int get writes =>
      kv.writes.length +
      kv.deletes.length +
      books.bookWrites.length +
      books.bookDeletes.length;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'round trip: make, erase, restore leaves every key and book equal',
    () async {
      final d = _Device();
      await _settle();
      final keys = d.keySnapshot;
      final books = d.bookSnapshot;

      final text = await d.backup.makeFile();
      final file = jsonDecode(text) as Map<String, dynamic>;
      expect(file['format'], 'coqui-progress');
      expect(file['version'], 1);
      expect(file['build'], '412');
      expect(
        file['made'],
        matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d$')),
      );
      final made = DateTime.parse(file['made'] as String);
      expect(made.millisecondsSinceEpoch, d.clock.now);
      final fileKeys = (file['keys'] as Map).cast<String, String>();
      expect(fileKeys.keys, isNot(contains(_legacy)));
      expect(fileKeys.keys, isNot(contains('coqui.hablaprueba.run')));
      expect(fileKeys.keys, isNot(contains('flutter.x')));
      expect(
        fileKeys.keys,
        containsAll([
          'coqui.es.palabras.v1',
          'coqui.fr.palabras.v1',
          'coqui.shared.v1',
          _townSaveKey,
        ]),
      );
      expect(file['books'], {_bookId: books[_bookId]});
      expect(d.calls, ['flush']);

      await d.backup.eraseAll();
      expect(d.kv.values.keys.toList(), ['flutter.x']);
      expect(d.books.books, isEmpty);
      expect(d.calls, ['flush', 'flush', 'erased']);

      await d.backup.restore(text);
      expect(d.calls, ['flush', 'flush', 'erased', 'flush', 'restored']);
      for (final e in fileKeys.entries) {
        expect(d.kv.values[e.key], keys[e.key], reason: e.key);
      }
      expect(d.kv.values.keys, isNot(contains(_legacy)));
      expect(d.books.books, books);
    },
  );

  test('inspect says what the file holds', () async {
    final d = _Device();
    final text = await d.backup.makeFile();
    final summary = d.backup.inspect(text);
    expect(summary.made, DateTime.parse(jsonDecode(text)['made'] as String));
    expect(summary.build, '412');
    expect(summary.wordsByLanguage, {'es': 2, 'fr': 1});
    expect(summary.streakDays, 1);
    expect(summary.totalMinutes, 7);
    expect(summary.bookCount, 1);
    expect(summary.savedVideoCount, 1);
  });

  group('refuses a file, and writes nothing', () {
    Future<Map<String, dynamic>> base(_Device d) async =>
        jsonDecode(await d.backup.makeFile()) as Map<String, dynamic>;
    Map<String, dynamic> keysOf(Map<String, dynamic> f) =>
        f['keys'] as Map<String, dynamic>;

    final cases =
        <
          String,
          (BackupFileReason, Object? Function(Map<String, dynamic> file))
        >{
          'null': (BackupFileReason.notBackup, (_) => null),
          '{}': (BackupFileReason.notBackup, (_) => <String, dynamic>{}),
          '[]': (BackupFileReason.notBackup, (_) => <dynamic>[]),
          'another format': (
            BackupFileReason.notBackup,
            (_) => {'format': 'x'},
          ),
          'version 2': (
            BackupFileReason.newerVersion,
            (f) => f..['version'] = 2,
          ),
          'version 0': (BackupFileReason.damaged, (f) => f..['version'] = 0),
          'version "1"': (
            BackupFileReason.damaged,
            (f) => f..['version'] = '1',
          ),
          'made missing': (BackupFileReason.damaged, (f) => f..remove('made')),
          'build a number': (BackupFileReason.damaged, (f) => f..['build'] = 4),
          'keys missing': (BackupFileReason.damaged, (f) => f..remove('keys')),
          'books missing': (
            BackupFileReason.damaged,
            (f) => f..remove('books'),
          ),
          'a language file with no words': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)['coqui.es.palabras.v1'] = '{"palabras":null}';
              return f;
            },
          ),
          'a shared file with no days': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)['coqui.shared.v1'] = '{"dias":null}';
              return f;
            },
          ),
          'an unreadable Town save': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)[_townSaveKey] = '{"schemaVersion":99}';
              return f;
            },
          ),
          'the old Spanish key': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)[_legacy] = '{}';
              return f;
            },
          ),
          'a key that is not ours': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)['flutter.x'] = 'y';
              return f;
            },
          ),
          'a key value that is not text': (
            BackupFileReason.damaged,
            (f) {
              keysOf(f)['coqui.leer.settings'] = 5;
              return f;
            },
          ),
          'a book body that is not text': (
            BackupFileReason.damaged,
            (f) {
              (f['books'] as Map<String, dynamic>)[_bookId] = 5;
              return f;
            },
          ),
          'a book with an empty id': (
            BackupFileReason.damaged,
            (f) {
              (f['books'] as Map<String, dynamic>)[''] = 'x';
              return f;
            },
          ),
        };

    for (final entry in cases.entries) {
      test(entry.key, () async {
        final d = _Device();
        final text = jsonEncode(entry.value.$2(await base(d)));
        final keys = d.keySnapshot;
        final books = d.bookSnapshot;
        final flushes = d.calls.length;

        expect(
          () => d.backup.inspect(text),
          throwsA(
            isA<BackupFileException>().having(
              (e) => e.reason,
              'reason',
              entry.value.$1,
            ),
          ),
        );
        await expectLater(
          d.backup.restore(text),
          throwsA(
            isA<BackupFileException>().having(
              (e) => e.reason,
              'reason',
              entry.value.$1,
            ),
          ),
        );
        expect(d.kv.values, keys);
        expect(d.books.books, books);
        expect(d.writes, 0);
        expect(d.calls.length, flushes);
      });
    }

    test('not json', () async {
      final d = _Device();
      final keys = d.keySnapshot;
      expect(
        () => d.backup.inspect('not json'),
        throwsA(
          isA<BackupFileException>().having(
            (e) => e.reason,
            'reason',
            BackupFileReason.notBackup,
          ),
        ),
      );
      await expectLater(
        d.backup.restore('not json'),
        throwsA(
          isA<BackupFileException>().having(
            (e) => e.reason,
            'reason',
            BackupFileReason.notBackup,
          ),
        ),
      );
      expect(d.kv.values, keys);
      expect(d.writes, 0);
    });
  });

  group('a write that fails', () {
    Future<(_Device, String)> deviceAndFile() async {
      // the file comes from other progress: a key and two books this device does not have
      final other = _Device(bookId: 'b1', extras: false);
      other.kv.values['coqui.leer.settings'] = '{"size":2}';
      await other.books.writeBook('b2', '{"body":"Dos"}');
      final text = await other.backup.makeFile();
      final d = _Device(bookId: 'b0');
      return (d, text);
    }

    test('halfway puts back exactly the old progress', () async {
      final (d, text) = await deviceAndFile();
      final keys = d.keySnapshot;
      final books = d.bookSnapshot;
      d.books.failWriteOf.add('b2');

      await expectLater(
        d.backup.restore(text),
        throwsA(
          isA<BackupFileException>().having(
            (e) => e.reason,
            'reason',
            BackupFileReason.writeFailed,
          ),
        ),
      );

      expect(d.kv.values, keys);
      expect(d.kv.values.keys, isNot(contains('coqui.leer.settings')));
      expect(d.books.books, books);
      expect(d.books.books.keys, ['b0']);
      expect(d.calls, isNot(contains('restored')));
    });

    test('a key that does not read back as written puts back exactly the old progress', () async {
      final (d, text) = await deviceAndFile();
      final keys = d.keySnapshot;
      final books = d.bookSnapshot;
      d.kv.garbleNextWriteOf.add('coqui.leer.settings');

      await expectLater(
        d.backup.restore(text),
        throwsA(
          isA<BackupFileException>().having(
            (e) => e.reason,
            'reason',
            BackupFileReason.writeFailed,
          ),
        ),
      );

      expect(d.kv.values, keys);
      expect(d.books.books, books);
      expect(d.calls, isNot(contains('restored')));
    });
  });

  test(
    'after start over and a restart, no Spanish progress comes back',
    () async {
      final d = _Device();
      await d.backup.eraseAll();

      final stores = ProgressStores(d.kv, d.clock);
      addTearDown(stores.dispose);
      expect(stores.hasProgress('es'), isFalse);
      expect(stores.languagesWithProgress, isEmpty);
      expect(d.kv.values.keys, isNot(contains(_legacy)));
      expect(d.kv.values.keys.where((k) => k.startsWith('coqui.')), isEmpty);
      expect(d.kv.values['flutter.x'], 'y');
    },
  );

  test('a delete that fails is not reported as done', () async {
    final d = _Device();
    d.kv.failDeleteOf.add('coqui.shared.v1');

    await expectLater(d.backup.eraseAll(), throwsStateError);
    expect(d.calls, ['flush']);
  });

  test('stores that cannot list or delete are refused', () {
    final d = _Device();
    expect(
      () => AppProgressBackup(
        keys: FakeKeyValueStore(),
        books: d.books,
        build: 'x',
        clock: d.clock,
        flush: () async {},
        onRestored: () {},
        onErased: () {},
      ),
      throwsArgumentError,
    );
    expect(
      () => AppProgressBackup(
        keys: d.kv,
        books: FakeBookFileStore(),
        build: 'x',
        clock: d.clock,
        flush: () async {},
        onRestored: () {},
        onErased: () {},
      ),
      throwsArgumentError,
    );
  });
}
