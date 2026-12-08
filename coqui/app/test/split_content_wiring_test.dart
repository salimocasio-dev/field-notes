// The split content tree through the app (AppPlatform.fetchSplit): the Spanish course reads lines/es/words.json of
// content/, a site story is read through games/<id>.json, a bundled preview story never asks content/ for itself, and
// a test that does not turn the hook on reads historia/ only.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'previa_test.dart' show memoryPrevia, overlayOf, previewStory;
import 'support/harness.dart';

void main() {
  testWidgets(
    'split on: the course reads words.json and a site story is read through games/<id>.json',
    (tester) async {
      final app = TestApp(tester)..split = true;
      await app.open(stored: seed('curso'));
      expect(app.fetchedSplit, contains('lines/es/words.json'));

      await app.go(const StoryRoute('la-lluvia'));
      await app.until(
        () => app.fetchedSplit.contains('games/la-lluvia.json'),
        what: 'games/la-lluvia.json asked of the split tree',
      );
      expect(app.fetchedSplit, contains('lines/es/la-lluvia.json'));
      expect(app.fetched, isNot(contains('cuentos/la-lluvia.json')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'split on, with the bundled preview: a preview story asks the split tree nothing and still opens',
    (tester) async {
      final app = TestApp(tester)
        ..split = true
        ..previa = memoryPrevia({
          'curso.json': overlayOf({
            'colmado': ['previa-uno'],
          }),
          'cuentos/previa-uno.json': previewStory('la-lluvia', 'previa-uno'),
        });
      await app.open(stored: seed('curso'), location: '/cuento/previa-uno');
      await app.settle(rounds: 15);

      expect(findShellRoute(const StoryRoute('previa-uno')), findsOneWidget);
      expect(findStoryStartButton(), findsOneWidget);
      expect(app.fetchedSplit, contains('lines/es/words.json'));
      expect(app.fetchedSplit.where((p) => p.contains('previa-uno')), isEmpty);
      expect(app.fetched, isNot(contains('cuentos/previa-uno.json')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('split off (the default): the split tree is never asked', (
    tester,
  ) async {
    final app = TestApp(tester);
    await app.open(stored: seed('curso'));
    await app.go(const StoryRoute('la-lluvia'));
    await app.settle(rounds: 15);
    expect(app.fetched, contains('cuentos/la-lluvia.json'));
    expect(app.fetchedSplit, isEmpty);
  });
}
