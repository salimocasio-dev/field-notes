import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FakePhoneVoice', () {
    test(
      'starts with no supported locales and records rejected calls',
      () async {
        final voice = FakePhoneVoice();

        expect(voice.canSpeak('es-US'), isFalse);
        expect(await voice.speak('hola', locale: 'es-US'), isFalse);
        expect(voice.spoken, [(text: 'hola', locale: 'es-US')]);
        expect(voice.stops, 0);
      },
    );

    test('uses an owned, mutable set of exact locale names', () {
      final locales = ['es-US', 'es-US'];
      final voice = FakePhoneVoice(supportedLocales: locales);
      locales.add('ar');

      expect(voice.supportedLocales, {'es-US'});
      expect(voice.canSpeak('es-US'), isTrue);
      expect(voice.canSpeak('es'), isFalse);
      expect(voice.canSpeak('es-us'), isFalse);
      expect(voice.canSpeak('ar'), isFalse);

      voice.supportedLocales.remove('es-US');
      voice.supportedLocales.add('en-US');
      expect(voice.canSpeak('es-US'), isFalse);
      expect(voice.canSpeak('en-US'), isTrue);
      expect(locales, ['es-US', 'es-US', 'ar']);
    });

    test('holds each supported call until the test finishes it', () async {
      final voice = FakePhoneVoice(supportedLocales: ['es-US', 'en-US']);
      final results = <bool>[];

      final first = voice.speak('hola', locale: 'es-US').then(results.add);
      await Future<void>.value();
      expect(results, isEmpty);
      voice.finish();
      await first;
      expect(results, [true]);

      final second = voice.speak('hello', locale: 'en-US').then(results.add);
      await Future<void>.value();
      expect(results, [true]);
      voice.finish();
      voice.finish();
      await second;
      expect(results, [true, true]);
      expect(voice.spoken, [
        (text: 'hola', locale: 'es-US'),
        (text: 'hello', locale: 'en-US'),
      ]);
      expect(voice.stops, 0);
    });

    test('a supported replacement cancels the previous utterance', () async {
      final voice = FakePhoneVoice(supportedLocales: ['es-US']);

      final first = voice.speak('hola', locale: 'es-US');
      final second = voice.speak('adiós', locale: 'es-US');

      expect(await first, isFalse);
      voice.finish();
      expect(await second, isTrue);
      expect(voice.spoken, [
        (text: 'hola', locale: 'es-US'),
        (text: 'adiós', locale: 'es-US'),
      ]);
      expect(voice.stops, 0);
    });

    test(
      'an unsupported replacement also cancels the prior utterance',
      () async {
        final voice = FakePhoneVoice(supportedLocales: ['es-US']);

        final first = voice.speak('hola', locale: 'es-US');
        final second = voice.speak('hello', locale: 'en-US');

        expect(await first, isFalse);
        expect(await second, isFalse);
        voice.finish();
        expect(voice.spoken, [
          (text: 'hola', locale: 'es-US'),
          (text: 'hello', locale: 'en-US'),
        ]);
        expect(voice.stops, 0);
      },
    );

    test('stops active speech and counts repeated idle stops', () async {
      final voice = FakePhoneVoice(supportedLocales: ['es-US']);
      voice.finish();
      await voice.stop();

      final utterance = voice.speak('hola', locale: 'es-US');
      await voice.stop();
      voice.finish();
      await voice.stop();

      expect(await utterance, isFalse);
      expect(voice.stops, 3);
      expect(voice.spoken, [(text: 'hola', locale: 'es-US')]);
    });
  });

  test('fakeServices defaults to null and forwards the supplied voice', () {
    final voice = FakePhoneVoice();

    expect(fakeServices().phoneVoice, isNull);
    expect(fakeServices(phoneVoice: voice).phoneVoice, same(voice));
  });
}
