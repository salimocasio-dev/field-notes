import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

void main() {
  group('ExternalUrlOpener', () {
    test(
      'receives the Uri and returns true when the system took the link',
      () async {
        Uri? seen;
        Future<bool> impl(Uri url) async {
          seen = url;
          return true;
        }

        final ExternalUrlOpener open = impl;
        final url = Uri.parse('https://www.youtube.com/watch?v=abcdefghijk');
        expect(await open(url), isTrue);
        expect(seen, url);
      },
    );

    test('returns false when the system could not open the link', () async {
      Uri? seen;
      Future<bool> impl(Uri url) async {
        seen = url;
        return false;
      }

      final ExternalUrlOpener open = impl;
      final url = Uri.parse('https://example.com/');
      expect(await open(url), isFalse);
      expect(seen, url);
    });
  });
}
