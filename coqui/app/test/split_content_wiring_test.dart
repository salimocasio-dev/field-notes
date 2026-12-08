// The split content tree through the app (AppPlatform.fetchSplit): the Spanish course reads lines/es/words.json of
// content/, and a test that does not turn the hook on reads historia/ only.
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  testWidgets('split on: the course reads words.json from the split tree', (
    tester,
  ) async {
    final app = TestApp(tester)..split = true;
    await app.open(stored: seed('curso'));
    expect(app.fetchedSplit, contains('lines/es/words.json'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('split off (the default): the split tree is never asked', (
    tester,
  ) async {
    final app = TestApp(tester);
    await app.open(stored: seed('curso'));
    await app.settle(rounds: 15);
    expect(app.fetchedSplit, isEmpty);
  });
}
