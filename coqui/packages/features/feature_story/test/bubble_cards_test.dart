// Speech bubbles never cover the answer cards: Uno, dos, tres at Luis's line "¡Uno, dos, tres! ¡Carmen, camina!
// ¡Coquí, espera!" (c12_cf_camina_espera), played on the real story, the real camino scene and the real screen at a phone
// size. With cards up the whole line is in the caption and no bubble is drawn; with no cards up Luis's bubble is where it
// always was.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/screen/scene_frame.dart' show registryScenes;
import 'package:feature_story/src/screen/story_bubble.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/disk_course.dart';
import 'support/screen_harness.dart';

const _storyId = 'uno-dos-tres';
const _cardsLine = 'c12_cf_camina_espera';
const _freeLine = 'c12_vamos_jugar';
const _size = Size(390, 844);
const _dpr = 3.0;

Future<void> _loadNocheFonts() async {
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(
              File('../../core/coqui_ui/$path').readAsBytesSync(),
            ),
          ),
        );
      }
      await loader.load();
    }
  }
}

void main() {
  late DiskCourse course;
  late Map<String, dynamic> story;

  setUpAll(() async {
    course = DiskCourse(findRoot());
    await course.load();
    story = await course.story(_storyId);
  });

  String clipText(String id) =>
      ((story['clips'] as Map)[id] as Map)['text'] as String;

  /// The real story on the real camino scene (the registry's), at a phone size, captions on, to the start disc. The draws are fixed so
  /// the last round says [_cardsLine].
  Future<Screen> open(WidgetTester tester, GlobalKey key) async {
    return openScreen(
      tester,
      id: _storyId,
      course: course,
      options: const StoryOptions(
        forced: {'ob': 'cf', 'cb': 'camina', 'lb': 'espera'},
      ),
      size: _size,
      ratio: _dpr,
      scenes: registryScenes,
      boundaryKey: key,
    );
  }

  List<String> played(Screen s) => (s.services.clips as FakeClipPlayer).played;

  Future<void> startAndReach(Screen s, WidgetTester tester, String id) async {
    await tester.tap(find.byKey(const Key('story-start-disc')));
    // answer each question rightly 700 ms after it is asked, but stop the moment the line is said (before its answer)
    var t = 0;
    while (!played(s).contains(id)) {
      if (t > 300000) fail('$id never came');
      final r = s.runner, pn = r.pendingNow;
      if (pn != null &&
          pn.asked &&
          pn.tEnd != null &&
          !pn.busy &&
          r.speaking == 0 &&
          r.HAB.est == '') {
        for (var i = 0; i < 35 && !played(s).contains(id); i++) {
          await s.advance(20);
          t += 20;
        }
        if (played(s).contains(id)) break;
        if (identical(r.pendingNow, pn) && !pn.done) {
          r.tapThing(
            pn.kind == 'decide' && pn.pick != null ? pn.pick! : pn.live.first,
            100,
            100,
          );
          await tester.pump();
        }
      } else {
        await s.advance(20);
        t += 20;
      }
    }
    await tester.pump();
    await tester.pump();
  }

  /// Closes the screen and lets the clip that is playing end, so no timer is left over.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('with no cards up, Luis speaks in a bubble as always', (
    tester,
  ) async {
    final s = await open(tester, GlobalKey());
    await startAndReach(s, tester, _freeLine);
    expect(s.runner.W['resp'], isNull);
    expect(s.runner.bubText, isNotEmpty);
    expect(find.byType(StoryBubbleBody), findsOneWidget);
    await close(tester);
  });

  testWidgets(
    'with cards up, Luis\'s line is in the caption and no bubble is drawn',
    (tester) async {
      final s = await open(tester, GlobalKey());
      await startAndReach(s, tester, _cardsLine);
      expect(s.runner.W['resp'], isA<List>());
      expect(s.runner.W['resp'] as List, isNotEmpty);
      expect(s.runner.cap, clipText(_cardsLine));
      expect(s.runner.bubText, '');
      expect(find.byType(StoryBubbleBody), findsNothing);
      await close(tester);
    },
  );

  if (Platform.environment['COQUI_CAPTURE_SHOTS'] == '1') {
    testWidgets('capture Uno, dos, tres at the cards line', (tester) async {
      await _loadNocheFonts();
      final key = GlobalKey();
      final s = await open(tester, key);
      await startAndReach(s, tester, _cardsLine);
      // the picture shows the cards from its first frame, about 300 ms after the line starts; then let the caption settle
      await s.advance(300);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      final bytes = await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: _dpr);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      final dir = Directory('test/screenshots')..createSync(recursive: true);
      File('${dir.path}/story_cards_uno_dos_tres_390x844.png')
          .writeAsBytesSync(bytes!);
      await close(tester);
    });
  }
}
