// Wiring of ImportFilePicker and BookFileStore from AppPlatform (and
// realPlatform / TestApp) into Services.
import 'dart:typed_data';

import 'package:app/src/real_platform.dart';
import 'package:app/src/switches.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  test('realPlatform wires coqui_platform bookFiles and platform-appropriate filePicker', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    final platform = realPlatform(const AppSwitches());

    expect(platform.bookFiles, isA<BookFileStore>());
    expect(platform.bookFiles, isNot(isA<FakeBookFileStore>()));
    if (kIsWeb) {
      expect(platform.filePicker, isA<ImportFilePicker>());
      expect(platform.filePicker, isNot(isA<FakeImportFilePicker>()));
    } else {
      expect(platform.filePicker, isNull);
    }
  });

  testWidgets(
    'TestApp wires FakeImportFilePicker and FakeBookFileStore into Services by default',
    (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      expect(app.services.filePicker, isA<FakeImportFilePicker>());
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, isA<FakeBookFileStore>());
      expect(app.services.bookFiles, same(app.bookFiles));

      final sampleBytes = Uint8List.fromList([1, 2, 3]);
      app.filePicker!.answers.add(
        PickedImportFile(name: 'cuento.txt', bytes: sampleBytes),
      );
      final picked = await app.services.filePicker!.pick(
        allowedExtensions: ['txt'],
      );
      expect(picked, isNotNull);
      expect(picked!.name, 'cuento.txt');
      expect(picked.bytes, sampleBytes);
      expect(app.filePicker!.asked, [
        ['txt'],
      ]);

      await app.services.bookFiles!.writeBook('libro-1', 'Hola');
      expect(await app.services.bookFiles!.readBook('libro-1'), 'Hola');
      expect(app.bookFiles!.books['libro-1'], 'Hola');

      await app.services.bookFiles!.deleteBook('libro-1');
      expect(await app.services.bookFiles!.readBook('libro-1'), isNull);
    },
  );

  testWidgets(
    'CoquiApp forwards custom and null filePicker and bookFiles from AppPlatform to Services',
    (tester) async {
      final customPicker = FakeImportFilePicker();
      final customStore = FakeBookFileStore(quotaBytes: 64);
      final app = TestApp(tester)
        ..filePicker = customPicker
        ..bookFiles = customStore;

      await app.open(stored: seed('curso'));
      expect(app.services.filePicker, same(customPicker));
      expect(app.services.bookFiles, same(customStore));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());

      app
        ..filePicker = null
        ..bookFiles = null;
      await app.open(stored: seed('curso'));
      expect(app.services.filePicker, isNull);
      expect(app.services.bookFiles, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Services keeps filePicker and bookFiles wired across language switches',
    (tester) async {
      final app = TestApp(tester)
        ..loadCourse = (code) async =>
            code == 'ar' ? FakeCourseCatalog.arabic() : FakeCourseCatalog();

      await app.open(stored: seed('curso'));
      expect(app.services.course.language.code, 'es');
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, same(app.bookFiles));

      app.services.progress.setSetting('idioma', 'ar');
      await app.settle(rounds: 15);

      expect(app.services.course.language.code, 'ar');
      expect(app.services.filePicker, same(app.filePicker));
      expect(app.services.bookFiles, same(app.bookFiles));
    },
  );
}
