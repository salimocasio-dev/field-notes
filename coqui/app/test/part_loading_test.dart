// A first open of a deferred tab: the part's loading dots are on screen on every frame, from the cover through the
// deferred screen's own, until the real tab is there.
import 'dart:async';

import 'package:app/src/app.dart';
import 'package:app/src/modules.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

const _frame = Duration(milliseconds: 16);

/// The opacity [element] is painted with: its own and every ancestor's.
double _painted(Element element) {
  var opacity = 1.0;
  bool apply(Element e) {
    final w = e.widget;
    if (w is Opacity) opacity *= w.opacity;
    if (w is FadeTransition) opacity *= w.opacity.value;
    return true;
  }

  apply(element);
  element.visitAncestorElements(apply);
  return opacity;
}

/// The loading dots that can be seen, offstage surfaces aside.
Iterable<Element> _seenDots() => find
    .descendant(
      of: find.byKey(shellLoadingDotsKey),
      matching: find.byType(DecoratedBox),
    )
    .evaluate()
    .where((e) => _painted(e) > 0);

/// The centre y of every dots row that has a dot to be seen.
Set<double> _dotRowCentres() => {
  for (final dot in _seenDots())
    () {
      final box = dot.renderObject! as RenderBox;
      return box.localToGlobal(box.size.center(Offset.zero)).dy;
    }(),
};

void main() {
  for (final (tab, still) in const [
    ('words', false),
    ('library', false),
    ('words', true),
  ]) {
    testWidgets('#/tab/$tab is never blank while it loads'
        '${still ? ', reduced motion' : ''}', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final course = Completer<CourseCatalog>();
      final library = Completer<void>();
      debugHoldDeferred = () => library.future;
      addTearDown(() => debugHoldDeferred = null);
      final app = TestApp(tester)
        ..spaces = Spaces({progressKey: seed('curso')})
        ..speech = FakeSpeechListener()
        ..call = FakeCallSession()
        ..loadCourse = (_) => course.future;
      addTearDown(app.call.dispose);

      await tester.pumpWidget(
        CoquiApp(platform: app.platform(), initialLocation: '/tab/$tab'),
      );
      // the start's own surface goes as soon as the storage is open
      await tester.pump();

      var frames = 0;
      // where the dots have stood, over every frame watched
      final centres = <double>{};
      Future<void> watch(int count) async {
        for (var i = 0; i < count; i++) {
          final now = _dotRowCentres();
          expect(now, isNotEmpty, reason: 'frame $frames');
          expect(now, hasLength(1), reason: 'two rows of dots, frame $frames');
          centres.addAll(now);
          expect(
            centres,
            hasLength(1),
            reason: 'the dots moved, frame $frames',
          );
          expect(find.text(loadingCourseLine), findsNothing);
          frames++;
          await tester.pump(_frame);
        }
      }

      // the parts are held: the cover
      await watch(40);
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);
      expect(find.bySemanticsLabel(loadingPartLabel), findsOneWidget);
      final real = FakeCourseCatalog();
      await tester.runAsync(real.load);
      course.complete(real);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      // the cover fades over the deferred screen, whose library is held
      await tester.pump();
      await watch(40);
      expect(find.byKey(shellPartLoadingKey), findsOneWidget);

      library.complete();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(_frame);
      expect(find.byKey(shellPartLoadingKey), findsNothing);
      expect(findShellTab(tab), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}
