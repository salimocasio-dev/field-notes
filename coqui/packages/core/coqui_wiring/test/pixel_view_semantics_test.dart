import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpFrame(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: SizedBox(width: 80, height: 80, child: child)),
    ),
  );
  // Web image decoding starts on a zero-duration timer.
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('a labelled interactive picture preserves tap coordinates', (
    tester,
  ) async {
    final taps = <(int, int)>[];
    await _pumpFrame(
      tester,
      PixelView(
        pixels: Uint32List(16),
        width: 4,
        height: 4,
        semanticLabel: 'Interactive picture',
        onTapPixel: (x, y) => taps.add((x, y)),
      ),
    );

    final picture = find.semantics
        .byLabel('Interactive picture')
        .evaluate()
        .single;
    expect(picture.flagsCollection.isImage, isTrue);
    expect(
      picture.getSemanticsData().hasAction(ui.SemanticsAction.tap),
      isFalse,
    );
    final origin = tester.getTopLeft(find.byType(PixelView));
    await tester.tapAt(origin + const Offset(65, 5));
    expect(taps, [(3, 0)]);
  });

  testWidgets('an unlabelled interactive picture retains its tap action', (
    tester,
  ) async {
    final taps = <(int, int)>[];
    await _pumpFrame(
      tester,
      PixelView(
        pixels: Uint32List(16),
        width: 4,
        height: 4,
        onTapPixel: (x, y) => taps.add((x, y)),
      ),
    );

    final picture = find.semantics.byPredicate(
      (node) => node.flagsCollection.isImage,
    );
    tester.semantics.tap(picture);
    expect(taps, [(2, 2)]);
  });

  testWidgets('a labelled read-only picture has transparent image semantics', (
    tester,
  ) async {
    var stageTaps = 0;
    await _pumpFrame(
      tester,
      Semantics(
        label: 'Stage',
        child: GestureDetector(
          onTap: () => stageTaps++,
          child: PixelView(
            pixels: Uint32List(16),
            width: 4,
            height: 4,
            semanticLabel: 'Stage picture',
          ),
        ),
      ),
    );

    final picture = find.semantics.byLabel('Stage picture').evaluate().single;
    final stage = find.semantics.byLabel('Stage').evaluate().single;
    expect(picture.flagsCollection.isImage, isTrue);
    expect(picture.hitTestBehavior, ui.SemanticsHitTestBehavior.transparent);
    expect(
      picture.getSemanticsData().hasAction(ui.SemanticsAction.tap),
      isFalse,
    );
    expect(stage.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(
      stage.hitTestBehavior,
      isNot(ui.SemanticsHitTestBehavior.transparent),
    );

    await tester.tap(find.byType(PixelView));
    expect(stageTaps, 1);
  });

  for (final label in [null, '']) {
    final labelKind = label == null ? 'null' : 'empty';
    testWidgets('a decorative picture with label ($labelKind) is silent', (
      tester,
    ) async {
      await _pumpFrame(
        tester,
        PixelView(
          pixels: Uint32List(16),
          width: 4,
          height: 4,
          semanticLabel: label,
        ),
      );

      final imagesOrActions = find.semantics.byPredicate(
        (node) =>
            node.flagsCollection.isImage ||
            node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
      );
      expect(imagesOrActions.evaluate(), isEmpty);
    });
  }
}
