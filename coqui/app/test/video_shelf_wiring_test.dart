import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  group('CoquiApp video shelf and external links', () {
    testWidgets('Services has a video shelf that reads', (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      final source = app.services.videoShelf;
      expect(source, isNotNull);
      expect(source!.shelf, isA<VideoShelfData>());
    });

    testWidgets('the platform opener is passed through as it is', (
      tester,
    ) async {
      final opened = <Uri>[];
      Future<bool> opener(Uri url) async {
        opened.add(url);
        return true;
      }

      final app = TestApp(tester)..openExternalUrl = opener;
      await app.open(stored: seed('curso'));

      expect(app.services.openExternalUrl, same(opener));
      final url = Uri.parse('https://www.youtube.com/');
      expect(await app.services.openExternalUrl!(url), isTrue);
      expect(opened, [url]);
    });

    testWidgets('with no opener, Services has none', (tester) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));

      expect(app.services.openExternalUrl, isNull);
    });
  });
}
