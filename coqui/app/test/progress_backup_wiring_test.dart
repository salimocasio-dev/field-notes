// The backup file in the app: where Services gets it, and the cold start that follows a restore and a start over.
import 'dart:convert';

import 'package:app/src/addresses.dart';
import 'package:app/src/progress_backup.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/harness.dart';
import 'support/listable_stores.dart';

/// A backup file of progress that is not the one on the device: other words and a book the device does not have.
Future<String> _otherProgressFile() async {
  final clock = FakeClock(seedNow);
  final kv = ListableFakeKeyValueStore();
  final stores = ProgressStores(kv, clock);
  stores.forLanguage(Language.spanish)
    ..heard('gracias', save: true)
    ..heard('perro', save: true);
  stores.dispose();
  final books = ListableFakeBookFileStore();
  await books.writeBook('b-other', '{"body":"Otro"}');
  return AppProgressBackup(
    keys: kv,
    books: books,
    build: '7',
    clock: clock,
    flush: () async {},
    onRestored: () {},
    onErased: () {},
  ).makeFile();
}

String _path(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(WelcomeGate)))
        .routeInformationProvider
        .value
        .uri
        .path;

void main() {
  group('Services.progressBackup and backupFileSaver', () {
    testWidgets('listable stores: the backup and the saver are given', (
      tester,
    ) async {
      final saver = FakeBackupFileSaver();
      final app = TestApp(tester)
        ..listableProgress = true
        ..bookFiles = ListableFakeBookFileStore()
        ..backupFileSaver = saver;
      await app.open(stored: seed('curso'));

      expect(app.services.progressBackup, isA<AppProgressBackup>());
      expect(app.services.backupFileSaver, same(saver));
    });

    testWidgets('stores that cannot list: no backup', (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      expect(app.services.progressBackup, isNull);
      expect(app.services.backupFileSaver, isNull);
    });

    testWidgets('a book store that cannot list: no backup', (tester) async {
      final app = TestApp(tester)..listableProgress = true;
      await app.open(stored: seed('curso'));

      expect(app.services.progressBackup, isNull);
    });
  });

  group('the cold start', () {
    testWidgets(
      'a restore starts the app again on the Town, on the file\'s progress',
      (tester) async {
        final file = await _otherProgressFile();
        final app = TestApp(tester)
          ..listableProgress = true
          ..bookFiles = ListableFakeBookFileStore();
        await app.open(stored: seed('curso'));
        expect(app.spaces.kv.values.keys, contains(progressKey));
        final fileKeys = ((jsonDecode(file) as Map)['keys'] as Map)
            .cast<String, String>();

        await app.services.progressBackup!.restore(file);
        await app.settle(rounds: 20);

        expect(_path(tester), townPath);
        expect(app.townShown, isTrue);
        for (final e in fileKeys.entries) {
          expect(app.spaces.kv.values[e.key], e.value, reason: e.key);
        }
        expect(app.spaces.kv.values.keys, isNot(contains(progressKey)));
        expect(app.bookFiles!.books.keys, ['b-other']);
      },
    );

    testWidgets(
      'start over starts the app again on the welcome, with no progress',
      (tester) async {
        final app = TestApp(tester)
          ..listableProgress = true
          ..bookFiles = ListableFakeBookFileStore();
        await app.open(stored: seed('curso'));

        await app.services.progressBackup!.eraseAll();
        await app.settle(rounds: 20);

        expect(_path(tester), townPath);
        expect(find.byKey(const Key('welcome-next-button')), findsOneWidget);
        expect(app.spaces.kv.values.keys, isNot(contains(progressKey)));
        final stores = ProgressStores(app.spaces.kv, app.clock);
        addTearDown(stores.dispose);
        expect(stores.hasProgress('es'), isFalse);
        expect(stores.languagesWithProgress, isEmpty);
      },
    );
  });
}
