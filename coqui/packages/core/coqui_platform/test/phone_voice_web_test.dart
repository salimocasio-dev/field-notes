@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:coqui_platform/coqui_platform.dart';
import 'package:flutter_test/flutter_test.dart';

// The interop part, in Chrome: `flutter test --platform chrome`. The page's speechSynthesis and
// SpeechSynthesisUtterance are replaced by stubs, and the public createPhoneVoice() is driven.

const _stub = r'''
(function () {
  const state = { voices: [], listeners: [], spoken: [], cancels: 0,
    speaking: false, pending: false, throwOnSpeak: false };
  class Utt {
    constructor(text) { this.text = text; this.voice = null; this.lang = ''; this.onend = null; this.onerror = null; }
  }
  const synth = {
    getVoices() { return state.voices; },
    addEventListener(t, f) { if (t === 'voiceschanged') state.listeners.push(f); },
    speak(u) { if (state.throwOnSpeak) throw new Error('no'); state.spoken.push(u); state.speaking = true; },
    cancel() { state.cancels++; state.speaking = false; },
    get speaking() { return state.speaking; },
    get pending() { return state.pending; },
  };
  state.synth = synth;
  state.Utt = Utt;
  window.__tts = state;
})();
''';

JSAny? _eval(String code) =>
    globalContext.callMethod<JSAny?>('eval'.toJS, code.toJS);

// The originals (own or inherited) are saved before the stubs go in, and put back after.
void _restore() {
  _eval('''
(function () {
  for (const name of ['speechSynthesis', 'SpeechSynthesisUtterance']) {
    delete window[name];
    const d = window.__ttsSaved && window.__ttsSaved[name];
    if (d) Object.defineProperty(window, name, d);
  }
  delete window.__ttsSaved;
  delete window.__tts;
})()
''');
}

void _install() {
  _eval(_stub);
  _eval('''
(function () {
  window.__ttsSaved = {};
  const set = (name, value) => {
    const d = Object.getOwnPropertyDescriptor(window, name);
    if (d) window.__ttsSaved[name] = d;
    Object.defineProperty(window, name, {configurable: true, writable: true, value});
  };
  set('speechSynthesis', window.__tts.synth);
  set('SpeechSynthesisUtterance', window.__tts.Utt);
})()
''');
}

// A stubbed global that reads as missing, whatever the real browser has.
void _remove(String name) => _eval(
  'Object.defineProperty(window, "$name", {configurable: true, writable: true, value: undefined})',
);

void _voices(List<(String, Object?)> list) {
  final js = list
      .map(
        (v) =>
            '{lang: ${_lit(v.$1)}, localService: ${_lit(v.$2)}, name: ${_lit(v.$1)}}',
      )
      .join(',');
  _eval('window.__tts.voices = [$js]');
}

String _lit(Object? v) => v is String ? '"$v"' : '$v';

void _fire() => _eval('window.__tts.listeners.forEach(f => f({}))');

int _spokenCount() =>
    (_eval('window.__tts.spoken.length') as JSNumber).toDartInt;

int _cancels() => (_eval('window.__tts.cancels') as JSNumber).toDartInt;

String _spokenField(int i, String f) =>
    (_eval('window.__tts.spoken[$i].$f') as JSString).toDart;

void _end(int i) => _eval('''
(function () { const u = window.__tts.spoken[$i]; window.__tts.speaking = false; u.onend && u.onend({}); })()
''');

void _error(int i) => _eval('''
(function () { const u = window.__tts.spoken[$i]; window.__tts.speaking = false; u.onerror && u.onerror({}); })()
''');

void main() {
  setUp(_install);
  tearDown(_restore);

  test('a missing speechSynthesis gives null', () {
    _remove('speechSynthesis');
    expect(createPhoneVoice(), isNull);
  });

  test('a missing SpeechSynthesisUtterance gives null', () {
    _remove('SpeechSynthesisUtterance');
    expect(createPhoneVoice(), isNull);
  });

  test('only voices with localService exactly true count', () {
    _voices([('es-US', false), ('es-MX', 'true'), ('es-AR', 1)]);
    final v = createPhoneVoice()!;
    expect(v.canSpeak('es-US'), isFalse);
    _voices([('es-US', false), ('es-ES', true)]);
    _fire();
    expect(v.canSpeak('es-US'), isTrue);
  });

  test('a bad voice entry does not lose the others', () {
    _eval(
      'window.__tts.voices = [null, 7, {lang: 5, localService: true}, '
      '{lang: "es-MX", localService: true}]',
    );
    final v = createPhoneVoice()!;
    expect(v.canSpeak('es-US'), isTrue);
    expect(v.canSpeak('fr-FR'), isFalse);
  });

  test('es-US takes es-MX before es-ES, and the utterance is set up', () async {
    _voices([('es-ES', true), ('es-MX', true)]);
    final v = createPhoneVoice()!;
    final said = v.speak('hola', locale: 'es-US');
    expect(_spokenCount(), 1);
    expect(_spokenField(0, 'text'), 'hola');
    expect(_spokenField(0, 'lang'), 'es-MX');
    expect(_spokenField(0, 'voice.lang'), 'es-MX');
    _end(0);
    expect(await said, isTrue);
  });

  test('voiceschanged refreshes the list', () {
    final v = createPhoneVoice()!;
    expect(v.canSpeak('es-US'), isFalse);
    _voices([('es-MX', true)]);
    _fire();
    expect(v.canSpeak('es-US'), isTrue);
  });

  test('an error completes false', () async {
    _voices([('es-MX', true)]);
    final v = createPhoneVoice()!;
    final said = v.speak('hola', locale: 'es-US');
    _error(0);
    expect(await said, isFalse);
  });

  test('stop completes false and cancels', () async {
    _voices([('es-MX', true)]);
    final v = createPhoneVoice()!;
    final said = v.speak('hola', locale: 'es-US');
    await v.stop();
    expect(await said, isFalse);
    expect(_cancels(), 1);
  });

  test(
    'a replacement ends the old one false; its late end is ignored',
    () async {
      _voices([('es-MX', true)]);
      final v = createPhoneVoice()!;
      final a = v.speak('uno', locale: 'es-US');
      final b = v.speak('dos', locale: 'es-US');
      expect(await a, isFalse);
      expect(_cancels(), 1);
      expect(_spokenCount(), 2);
      _end(0);
      _end(1);
      expect(await b, isTrue);
    },
  );

  test('a throwing speak completes false', () async {
    _voices([('es-MX', true)]);
    _eval('window.__tts.throwOnSpeak = true');
    final v = createPhoneVoice()!;
    expect(await v.speak('hola', locale: 'es-US'), isFalse);
  });
}
