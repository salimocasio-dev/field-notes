import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// A small voice that meets the documented behaviour: the test decides when a
/// text ends.
class _TestVoice implements PhoneVoice {
  _TestVoice(this.locales);

  final Set<String> locales;
  final said = <String>[];
  Completer<bool>? _running;

  @override
  bool canSpeak(String locale) => locales.contains(locale);

  @override
  Future<bool> speak(String text, {required String locale}) {
    _running?.complete(false);
    if (!canSpeak(locale)) {
      _running = null;
      return Future.value(false);
    }
    said.add(text);
    final done = Completer<bool>();
    _running = done;
    return done.future;
  }

  @override
  Future<void> stop() async {
    _running?.complete(false);
    _running = null;
  }

  /// The text being said reaches its end.
  void finish() {
    _running?.complete(true);
    _running = null;
  }
}

void main() {
  final es = Language.spanish.recognitionLocale;

  group('PhoneVoice', () {
    test('canSpeak answers at once, per locale', () {
      final PhoneVoice voice = _TestVoice({es});
      expect(voice.canSpeak(es), isTrue);
      expect(voice.canSpeak('fr-FR'), isFalse);
    });

    test('speak completes true when the text is said to its end', () async {
      final voice = _TestVoice({es});
      final PhoneVoice asInterface = voice;
      final result = asInterface.speak('hola', locale: es);
      expect(voice.said, ['hola']);
      voice.finish();
      expect(await result, isTrue);
    });

    test('speak completes false when there is no voice', () async {
      final PhoneVoice voice = _TestVoice({});
      expect(await voice.speak('hola', locale: es), isFalse);
    });

    test('stop completes the running speak false', () async {
      final PhoneVoice voice = _TestVoice({es});
      final result = voice.speak('hola', locale: es);
      await voice.stop();
      expect(await result, isFalse);
    });

    test('stop while silent completes', () async {
      final PhoneVoice voice = _TestVoice({es});
      await voice.stop();
    });

    test('a second speak completes the first false and plays on', () async {
      final voice = _TestVoice({es});
      final PhoneVoice asInterface = voice;
      final first = asInterface.speak('hola', locale: es);
      final second = asInterface.speak('adiós', locale: es);
      expect(await first, isFalse);
      expect(voice.said, ['hola', 'adiós']);
      voice.finish();
      expect(await second, isTrue);
    });
  });
}
