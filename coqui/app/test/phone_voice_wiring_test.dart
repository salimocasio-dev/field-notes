import 'package:app/src/deferred_modules.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/shell.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show FeatureModule;
import 'package:feature_review/feature_review.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

// The live Repaso module behind its deferred wrapper (the libraries load at once outside the web).
Future<ReviewModule> _review(Iterable<FeatureModule> modules) async {
  final wrapper = modules.whereType<DeferredModule>().singleWhere(
    (m) => m.id == 'review',
  );
  await wrapper.load();
  return wrapper.real as ReviewModule;
}

List<FeatureModule> _modules({PhoneVoice? phoneVoice}) => coquiModules(
  bookImageUrl: (path) => 'https://example.com/$path',
  phoneVoice: phoneVoice,
);

void main() {
  group('coquiModules phone voice', () {
    test('Repaso gets the one voice', () async {
      final fake = FakePhoneVoice(supportedLocales: ['es-US']);
      final review = await _review(_modules(phoneVoice: fake));

      expect(review.canSpeakText!('es-US'), isTrue);
      expect(review.canSpeakText!('fr-FR'), isFalse);

      final said = review.speakText!('zapato', locale: 'es-US');
      expect(fake.spoken, [(text: 'zapato', locale: 'es-US')]);

      await review.stopSpeaking!();
      expect(fake.stops, 1);
      expect(await said, isFalse);
    });

    test('with no voice, Repaso has no speaking callbacks', () async {
      final review = await _review(_modules());

      expect(review.speakText, isNull);
      expect(review.stopSpeaking, isNull);
      expect(review.canSpeakText, isNull);
    });
  });

  group('CoquiApp phone voice', () {
    testWidgets('one voice reaches Services and the live ReviewModule', (
      tester,
    ) async {
      final fake = FakePhoneVoice(supportedLocales: ['es-US']);
      final app = TestApp(tester)..phoneVoice = fake;
      await app.open(stored: seed('curso'));
      await app.openTab('words');

      expect(app.services.phoneVoice, same(fake));

      final shell = tester.widget<AppShell>(find.byType(AppShell));
      final review = await _review(shell.modules);
      expect(review.canSpeakText!('es-US'), isTrue);
      final before = fake.spoken.length;
      review.speakText!('zapato', locale: 'es-US');
      expect(fake.spoken.length, before + 1);
      expect(fake.spoken.last, (text: 'zapato', locale: 'es-US'));
    });

    testWidgets('with no voice, Services and the live ReviewModule have none', (
      tester,
    ) async {
      final app = TestApp(tester);
      await app.open(stored: seed('curso'));
      await app.openTab('words');

      expect(app.services.phoneVoice, isNull);

      final shell = tester.widget<AppShell>(find.byType(AppShell));
      final review = await _review(shell.modules);
      expect(review.speakText, isNull);
      expect(review.stopSpeaking, isNull);
      expect(review.canSpeakText, isNull);
    });
  });
}
