import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/import_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:feature_library/src/youtube_link_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show Rig, settle;

Future<void> _pumpImport(
  WidgetTester tester,
  Services services, {
  Size size = const Size(390, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(MaterialApp(home: ImportScreen(services: services)));
  await settle(tester);
}

Future<void> _openLinkScreen(WidgetTester tester) async {
  await tester.tap(find.text(LibraryWording.youTubeTile));
  await settle(tester);
  expect(find.byType(YouTubeLinkScreen), findsOneWidget);
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

Future<void> _watch(WidgetTester tester) async {
  await tester.tap(find.text(LibraryWording.youTubeWatchButton));
  await settle(tester);
}

void main() {
  group('YouTube video tile', () {
    for (final link in [
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'https://youtu.be/dQw4w9WgXcQ',
      'https://youtube.com/shorts/dQw4w9WgXcQ',
    ]) {
      testWidgets('opens the video for $link', (tester) async {
        final rig = Rig();
        await _pumpImport(tester, rig.services);
        await _openLinkScreen(tester);
        await _type(tester, link);
        await _watch(tester);

        expect(rig.nav.routes, [const VideoRoute('dQw4w9WgXcQ')]);
        expect(find.byType(YouTubeLinkScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    for (final link in [
      'https://vimeo.com/76979871',
      'https://www.youtube.com/channel/UC123',
      'hola',
      'https://example.com/watch?v=dQw4w9WgXcQ',
    ]) {
      testWidgets('refuses $link with one plain line', (tester) async {
        final rig = Rig();
        await _pumpImport(tester, rig.services);
        await _openLinkScreen(tester);
        await _type(tester, link);
        await _watch(tester);

        expect(find.text(LibraryWording.errorYouTubeLink), findsOneWidget);
        expect(rig.nav.routes, isEmpty);
        expect(find.byType(YouTubeLinkScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('typing after a refusal hides the line', (tester) async {
      final rig = Rig();
      await _pumpImport(tester, rig.services);
      await _openLinkScreen(tester);
      await _type(tester, 'hola');
      await _watch(tester);
      expect(find.text(LibraryWording.errorYouTubeLink), findsOneWidget);

      await _type(tester, 'hola!');
      expect(find.text(LibraryWording.errorYouTubeLink), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final text in ['', '   ']) {
      testWidgets('Watch is disabled for "$text"', (tester) async {
        final rig = Rig();
        await _pumpImport(tester, rig.services);
        await _openLinkScreen(tester);
        if (text.isNotEmpty) await _type(tester, text);
        await _watch(tester);

        expect(find.text(LibraryWording.errorYouTubeLink), findsNothing);
        expect(rig.nav.routes, isEmpty);
        expect(find.byType(YouTubeLinkScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the go action on the keyboard also opens the video', (
      tester,
    ) async {
      final rig = Rig();
      await _pumpImport(tester, rig.services);
      await _openLinkScreen(tester);
      await tester.showKeyboard(find.byType(TextField));
      await _type(tester, 'https://youtu.be/dQw4w9WgXcQ');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await settle(tester);

      expect(rig.nav.routes, [const VideoRoute('dQw4w9WgXcQ')]);
      expect(find.byType(YouTubeLinkScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the close button returns without navigating', (tester) async {
      final rig = Rig();
      await _pumpImport(tester, rig.services);
      await _openLinkScreen(tester);
      // The close button is the first press target on the link screen.
      await tester.tap(
        find
            .descendant(
              of: find.byType(YouTubeLinkScreen),
              matching: find.byType(Pressable),
            )
            .first,
      );
      await settle(tester);

      expect(find.byType(YouTubeLinkScreen), findsNothing);
      expect(find.byType(ImportScreen), findsOneWidget);
      expect(rig.nav.routes, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
