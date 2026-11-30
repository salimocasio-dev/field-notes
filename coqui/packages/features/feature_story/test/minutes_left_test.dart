// The minutes of a story the learner leaves before its end count in "minutes listened" (once), on purpose unlike
// juego.js `salir`, which dropped them. A story that was never started adds nothing; a story that is not recorded
// (`recordsProgress: false`) adds nothing either.
import 'package:coqui_testing/coqui_testing.dart' show FakeProgressStore;
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screen_harness.dart';

void main() {
  FakeProgressStore store(Screen s) => s.services.progress as FakeProgressStore;

  /// Taps the start disc and lets 90 s of the story go by; returns the story's time at the start.
  Future<int> startAndPlay(WidgetTester tester, Screen s) async {
    await tester.tap(find.byKey(const Key('story-start-disc')));
    final t0 = s.runner.timers.now;
    await s.advance(90000);
    expect(s.runner.view.screen, isNot(StoryScreenState.end));
    return t0;
  }

  testWidgets('leaving with the X before the end adds the minutes played', (
    tester,
  ) async {
    final s = await openScreen(tester);
    final t0 = await startAndPlay(tester, s);
    final before = store(s).minutes;
    expect(before, 0);

    await tester.tap(find.byKey(const Key('story-close-button')));
    await tester.pump();

    final played = (s.runner.timers.now - t0) / 60000;
    expect(played, greaterThan(0));
    expect(store(s).minutes - before, closeTo(played, 1e-9));
    expect(store(s).played('la-lluvia'), isFalse);
    expect(s.nav.backs, 1);
  });

  testWidgets('leaving twice counts the minutes once', (tester) async {
    final s = await openScreen(tester);
    await startAndPlay(tester, s);
    s.runner.leave();
    final after = store(s).minutes;
    expect(after, greaterThan(0));
    await s.advance(5000);
    s.runner.leave();
    expect(store(s).minutes, after);
  });

  testWidgets('closing the screen mid-story counts the minutes', (
    tester,
  ) async {
    final s = await openScreen(tester);
    final t0 = await startAndPlay(tester, s);
    final now = s.runner.timers.now;
    await tester.pumpWidget(const SizedBox());
    expect(store(s).minutes, closeTo((now - t0) / 60000, 1e-9));
    expect(store(s).minutes, greaterThan(0));
  });

  testWidgets('a story never started adds nothing when left', (tester) async {
    final s = await openScreen(tester);
    await s.advance(3000);
    s.runner.leave();
    await tester.pumpWidget(const SizedBox());
    expect(store(s).minutes, 0);
  });

  testWidgets('recordsProgress: false adds nothing when left', (tester) async {
    final s = await openScreen(
      tester,
      options: const StoryOptions(recordsProgress: false),
    );
    await startAndPlay(tester, s);
    s.runner.leave();
    expect(store(s).minutes, 0);
  });
}
