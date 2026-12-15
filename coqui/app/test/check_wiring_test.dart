// The new level check and the stage exam through the app: the Me tab and home open the check module's start screen (the
// old picture quiz is gone), and back, on a phone and on the web, returns to where it was opened.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/browser_history.dart';
import 'support/harness.dart';

const _startBack = Key('check-start-back');
const _unavailableBack = Key('check-unavailable-back');

Future<TestApp> _open(WidgetTester tester) async {
  final app = TestApp(tester)..split = true;
  await app.open(stored: seed('curso'));
  return app;
}

void main() {
  group('the level check', () {
    testWidgets('from the Me tab: the start screen, its skills, and back', (
      tester,
    ) async {
      final app = await _open(tester);
      await app.openTab('me');
      final entry = find.byKey(const Key('yo-level-check'));
      await tester.ensureVisible(entry);
      await app.tap(entry);
      await app.settle(rounds: 10);
      expect(findShellRoute(const LevelCheckRoute()), findsOneWidget);
      expect(find.byKey(_startBack), findsOneWidget);
      expect(find.byKey(_unavailableBack), findsNothing);
      expect(find.byKey(const Key('skill-card-reading')), findsOneWidget);
      expect(find.byKey(const Key('skill-card-listening')), findsOneWidget);
      expect(app.fetchedSplit, contains('check/es/level_check_form1.json'));
      expect(app.fetchedSplit, contains('check/es/stage_exam_a1_form1.json'));
      expect(tester.takeException(), isNull);

      // listening: while the level check's scripts say `"recorded": false` its card says it is coming soon; once the
      // recordings are in (`true`) the card opens the check flow
      final listeningRecorded =
          (jsonDecode(
            repoFile('content/check/es/level_check_form1_scripts.json'),
          ) as Map<String, dynamic>)['recorded'] ==
          true;
      await tester.ensureVisible(find.byKey(const Key('skill-card-listening')));
      await app.tap(find.byKey(const Key('skill-card-listening')));
      await app.settle(rounds: 5);
      if (listeningRecorded) {
        expect(find.textContaining('is coming soon'), findsNothing);
        expect(find.byKey(_startBack), findsNothing);
        expect(find.byKey(const Key('check-runner-close')), findsOneWidget);
        // the listening paper opens on its sound test, whose close goes straight back to the start screen: it has no
        // leave confirmation (that is for a skill that has begun)
        await app.tap(find.byKey(const Key('check-runner-close')));
        await app.settle(rounds: 10);
        expect(find.byKey(const Key('check-leave-confirm')), findsNothing);
        expect(find.byKey(_startBack), findsOneWidget);
        expect(find.textContaining('is coming soon'), findsNothing);
      } else {
        expect(find.textContaining('is coming soon'), findsOneWidget);
        await app.tap(find.text('Got it'));
        await app.settle(rounds: 5);
        expect(find.textContaining('is coming soon'), findsNothing);
      }

      // reading opens its runner, which has no start screen's back
      await tester.ensureVisible(find.byKey(const Key('skill-card-reading')));
      await app.tap(find.byKey(const Key('skill-card-reading')));
      await app.settle(rounds: 10);
      expect(find.byKey(_startBack), findsNothing);
      expect(find.byKey(const Key('check-runner-close')), findsOneWidget);
      await app.tap(find.byKey(const Key('check-runner-close')));
      await app.settle(rounds: 5);
      await app.tap(find.byKey(const Key('check-leave-confirm')));
      await app.settle(rounds: 10);
      expect(find.byKey(_startBack), findsOneWidget);

      // the phone's back
      expect(await tester.binding.handlePopRoute(), isTrue);
      await app.settle(rounds: 5);
      expect(findShellRoute(const LevelCheckRoute()), findsNothing);
      expect(app.selectedTab, 'me');

      // the screen's own back button
      await tester.ensureVisible(entry);
      await app.tap(entry);
      await app.settle(rounds: 10);
      await app.tap(find.byKey(_startBack));
      await app.settle(rounds: 5);
      expect(findShellRoute(const LevelCheckRoute()), findsNothing);
      expect(app.tabBarShown, isTrue);
      expect(app.selectedTab, 'me');
    });

    testWidgets('from home: back returns home', (tester) async {
      final app = await _open(tester);
      await app.openTab('map');
      await app.go(const LevelCheckRoute());
      expect(find.byKey(_startBack), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await app.settle(rounds: 5);
      expect(app.selectedTab, 'map');
      expect(app.townShown, isTrue);

      await app.go(const LevelCheckRoute());
      await app.tap(find.byKey(_startBack));
      await app.settle(rounds: 5);
      expect(app.selectedTab, 'map');
      expect(app.townShown, isTrue);
    });

    testWidgets('on the web, back is the browser history', (tester) async {
      final app = TestApp(tester)..split = true;
      final history = FakeBrowserHistory(tester);
      app.historyBack = history.back;
      await app.open(stored: seed('curso'));
      await app.openTab('me');
      final entry = find.byKey(const Key('yo-level-check'));
      await tester.ensureVisible(entry);
      await app.tap(entry);
      await app.settle(rounds: 10);
      expect(history.stack, ['/tab/me', '/nivel']);
      await app.tap(find.byKey(_startBack));
      await app.settle(rounds: 10);
      await app.advance(1000);
      await app.settle(rounds: 5);
      expect(history.stack, ['/tab/me']);
      expect(app.selectedTab, 'me');
    });
  });

  group('the stage exam route', () {
    testWidgets('/examen/a1 opens its not-ready screen; back returns', (
      tester,
    ) async {
      final app = await _open(tester);
      await app.openTab('me');
      await app.go(const StageExamRoute(CheckLevel.a1));
      expect(
        findShellRoute(const StageExamRoute(CheckLevel.a1)),
        findsOneWidget,
      );
      expect(find.byKey(_unavailableBack), findsOneWidget);
      expect(find.textContaining('not ready'), findsWidgets);
      expect(tester.takeException(), isNull);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await app.settle(rounds: 5);
      expect(findShellRoute(const StageExamRoute(CheckLevel.a1)), findsNothing);
      expect(app.selectedTab, 'me');
    });

    testWidgets('opened by its address', (tester) async {
      final app = TestApp(tester)..split = true;
      await app.open(stored: seed('curso'), location: '/examen/a1');
      expect(
        findShellRoute(const StageExamRoute(CheckLevel.a1)),
        findsOneWidget,
      );
    });
  });
}
