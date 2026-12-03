// Midnight refresh tests for WordsTab: foreground local-midnight timer and
// background overnight resume via WidgetsBindingObserver.
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

int _local(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime(y, m, d, h, min).millisecondsSinceEpoch;

Rig _midnightRig() {
  final start = _local(2026, 11, 30, 23, 59);
  final midnight = _local(2026, 12, 1, 0, 0).toDouble();
  final course = madeCourse(
    places: [
      place('a', 1, 'Place one', ['s1']),
    ],
    stories: {
      's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
    },
    pairs: ['casa'],
  );
  final rig = Rig(course: course, clock: FakeClock(start));
  rig.played('s1');
  rig.word('casa', ear: 2, dueMs: midnight);
  return rig;
}

void main() {
  testWidgets(
    'foreground midnight rollover refreshes due count, Today bar, and Start review without a store write',
    (tester) async {
      final rig = _midnightRig();
      await pumpTab(tester, rig);

      expect(dueCardCount(tester), '0');
      var chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect(chart.items[0].value, 0);
      expect(chart.items[1].value, 1);
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(1, WordsWording.backTomorrow),
      );

      // Advance clock across local midnight and pump the test timer past it.
      rig.clock.advance(const Duration(minutes: 2));
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();

      expect(dueCardCount(tester), '1');
      chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect(chart.items[0].value, 1);
      expect(chart.items[1].value, 0);
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(reviewDoneText(tester), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'background overnight resume refreshes due count, Today bar, and Start review',
    (tester) async {
      final rig = _midnightRig();
      await pumpTab(tester, rig);

      expect(dueCardCount(tester), '0');
      expect(find.byKey(const Key('words-review-button')), findsNothing);

      // Simulate app sleeping overnight (clock advances without pumping timer).
      rig.clock.advance(const Duration(hours: 8));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(dueCardCount(tester), '1');
      final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect(chart.items[0].value, 1);
      expect(chart.items[1].value, 0);
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(reviewDoneText(tester), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('disposing WordsTab cancels its midnight timer cleanly', (
    tester,
  ) async {
    final rig = _midnightRig();
    await pumpTab(tester, rig);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
