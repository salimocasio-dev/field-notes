import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_library/src/import_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show Rig, settle;

void main() {
  testWidgets('the YouTube video tile hands off to VideosRoute', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final rig = Rig();
    await tester.pumpWidget(
      MaterialApp(home: ImportScreen(services: rig.services)),
    );
    await settle(tester);

    await tester.tap(find.text(LibraryWording.youTubeTile));
    await settle(tester);

    expect(rig.nav.routes, [const VideosRoute()]);
    // No YouTube screen of the Library's own is pushed over the importer.
    expect(find.byType(ImportScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
