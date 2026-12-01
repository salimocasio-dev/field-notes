// Pictures of a frame-2 scene's story screen (page 26, section 1) on the small phone and the testers' iPhone: three
// cards in the band, the mic over the band, and both, the mic over the stage. The scene is the fake one, the text is in
// the test font. Made again with `flutter test --update-goldens test/frame2_golden_test.dart`.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/frame2_scene.dart';
import 'support/frame2_story.dart';
import 'support/screen_harness.dart';

/// A picture passes when no more than 0.5% of its pixels differ: macOS and Linux smooth the edges of the screen's
/// own shapes differently.
class _NearComparator extends LocalFileComparator {
  _NearComparator(super.testFile);

  static const double most = .005;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (result.passed || result.diffPercent <= most) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

typedef _Phone = ({
  String name,
  Size size,
  double ratio,
  double top,
  double bottom,
});

const List<_Phone> _phones = [
  (name: 'small', size: Size(360, 640), ratio: 2, top: 24, bottom: 0),
  (name: 'iphone', size: Size(390, 844), ratio: 3, top: 47, bottom: 34),
];

typedef _State = ({String name, Object beat, bool Function(Screen s) reached});

final List<_State> _states = [
  (
    name: 'cards',
    beat: cardsBeat,
    // the question has been said: its words are still under the frame
    reached: (s) =>
        s.runner.hasAnswerCards && s.runner.pendingNow?.tEnd != null,
  ),
  (name: 'mic', beat: turnBeat, reached: (s) => s.runner.HAB.est == 'ready'),
  (
    name: 'cards_mic',
    beat: cardsAndTurnBeat,
    reached: (s) => s.runner.hasAnswerCards && s.runner.HAB.est == 'ready',
  ),
];

void main() {
  late GoldenFileComparator before;

  setUpAll(() {
    before = goldenFileComparator;
    goldenFileComparator = _NearComparator(
      (before as LocalFileComparator).basedir.resolve(
        'frame2_golden_test.dart',
      ),
    );
  });

  tearDownAll(() => goldenFileComparator = before);

  for (final phone in _phones) {
    for (final state in _states) {
      testWidgets('${phone.name}: ${state.name}', (tester) async {
        tester.view.padding = FakeViewPadding(
          top: phone.top * phone.ratio,
          bottom: phone.bottom * phone.ratio,
        );
        final key = GlobalKey();
        final s = await openScreen(
          tester,
          id: frame2StoryId,
          course: Frame2Course([state.beat]),
          scenes: (String _, Rng _) async => frame2StoryScene(),
          options: const StoryOptions(micStub: ['none'], allOpen: true),
          size: phone.size,
          ratio: phone.ratio,
          boundaryKey: key,
        );
        await tester.tap(find.byKey(const Key('story-start-disc')));
        await s.until(() => state.reached(s), what: state.name);
        // what fades in is there, and the mic has the colours of its state
        await s.advance(600);
        expect(state.reached(s), isTrue);
        // the picture is decoded off the test's clock; the story stands still
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        final image = await tester.runAsync<ui.Image>(
          () =>
              (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
                  .toImage(pixelRatio: phone.ratio),
        );
        await expectLater(
          image,
          matchesGoldenFile('goldens/frame2_${phone.name}_${state.name}.png'),
        );
        image!.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 30));
      });
    }
  }
}
