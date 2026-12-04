import 'dart:async';

import 'package:coqui_platform/src/speech/phone_voice.dart';
import 'package:flutter_test/flutter_test.dart';

class _V implements SynthesisVoice {
  _V(this.lang, {this.local = true});
  @override
  final String lang;
  @override
  final bool local;
  @override
  String toString() => '$lang${local ? '' : ' (net)'}';
}

class _Said {
  _Said(this.text, this.voice, this.onEnd, this.onError);
  final String text;
  final SynthesisVoice voice;
  final void Function() onEnd;
  final void Function() onError;
}

class _Fake implements Synthesizer {
  List<SynthesisVoice> list = [];
  final changed = <void Function()>[];
  final said = <_Said>[];
  var voicesCalls = 0;
  var cancels = 0;
  var foreignBusy = false;
  var throwAll = false;
  var endOnSpeak = false;
  var endOnCancel = false;
  var errorOnCancel = false;

  void _t() {
    if (throwAll) throw StateError('boom');
  }

  @override
  List<SynthesisVoice> voices() {
    _t();
    voicesCalls++;
    return List.of(list);
  }

  @override
  void onVoicesChanged(void Function() f) {
    _t();
    changed.add(f);
  }

  void fireChanged() {
    for (final f in changed) {
      f();
    }
  }

  @override
  bool get busy {
    _t();
    return foreignBusy || (said.isNotEmpty && !_over);
  }

  var _over = false;

  @override
  void speak(
    String text,
    SynthesisVoice voice, {
    required void Function() onEnd,
    required void Function() onError,
  }) {
    _t();
    _over = false;
    said.add(_Said(text, voice, onEnd, onError));
    if (endOnSpeak) onEnd();
  }

  @override
  void cancel() {
    _t();
    cancels++;
    _over = true;
    foreignBusy = false;
    if (said.isEmpty) return;
    if (endOnCancel) said.last.onEnd();
    if (errorOnCancel) said.last.onError();
  }
}

_H _make(
  List<SynthesisVoice> voices, {
  Duration limit = const Duration(seconds: 30),
}) {
  final f = _Fake()..list = voices;
  return _H(f, SynthesisPhoneVoice(f, limit: (_) => limit));
}

class _H {
  _H(this.fake, this.voice);
  final _Fake fake;
  final SynthesisPhoneVoice voice;
}

String? _pick(List<String> langs, String locale) =>
    chooseVoice([for (final l in langs) _V(l)], locale)?.lang;

void main() {
  group('chooseVoice', () {
    test('only local voices, ever', () {
      final v = chooseVoice([_V('es-US', local: false), _V('es-ES')], 'es-US');
      expect(v?.lang, 'es-ES');
      expect(chooseVoice([_V('es-US', local: false)], 'es-US'), isNull);
    });

    test('the exact tag first', () {
      expect(_pick(['es-MX', 'es-US', 'es-ES'], 'es-US'), 'es-US');
      expect(_pick(['es-US', 'es-ES'], 'es-ES'), 'es-ES');
    });

    test('es-US: the Americas before Spain, whatever the list order', () {
      for (final order in [
        ['es-ES', 'es-AR', 'es', 'es-CO', 'es-PR', 'es-419', 'es-MX'],
        ['es-MX', 'es-419', 'es-PR', 'es-CO', 'es-AR', 'es', 'es-ES'],
      ]) {
        expect(_pick(order, 'es-US'), 'es-MX');
        expect(
          _pick(order.where((l) => l != 'es-MX').toList(), 'es-US'),
          'es-419',
        );
        expect(
          _pick(
            order.where((l) => l != 'es-MX' && l != 'es-419').toList(),
            'es-US',
          ),
          'es-PR',
        );
        expect(
          _pick(
            order
                .where((l) => !['es-MX', 'es-419', 'es-PR'].contains(l))
                .toList(),
            'es-US',
          ),
          'es-CO',
        );
      }
      expect(_pick(['es-ES', 'es', 'es-AR'], 'es-US'), 'es-AR');
      expect(_pick(['es-ES', 'es'], 'es-US'), 'es');
      expect(_pick(['es-ES'], 'es-US'), 'es-ES');
    });

    test('es-PR asks for the same order, its own tag first', () {
      expect(_pick(['es-ES', 'es-MX', 'es-US'], 'es-PR'), 'es-US');
      expect(_pick(['es-ES', 'es-MX', 'es-PR'], 'es-PR'), 'es-PR');
      expect(_pick(['es-ES', 'es-CO', 'es-419'], 'es-PR'), 'es-419');
    });

    test('es-ES prefers es-ES, then the list order', () {
      expect(_pick(['es-MX', 'es-ES'], 'es-ES'), 'es-ES');
      expect(_pick(['es-MX', 'es-US'], 'es-ES'), 'es-MX');
    });

    test('another language is never used', () {
      expect(_pick(['en-US', 'fr-FR'], 'es-US'), isNull);
      expect(_pick(['fr-CA', 'fr-FR'], 'fr-FR'), 'fr-FR');
      expect(_pick(['en-US', 'en-GB'], 'en-GB'), 'en-GB');
      expect(_pick(['ar-EG', 'ar-001'], 'ar-SA'), 'ar-EG');
    });

    test('Android underscore, case and script subtags', () {
      expect(_pick(['es_US'], 'es-US'), 'es_US');
      expect(_pick(['ES_us'], 'es-us'), 'ES_us');
      expect(_pick(['es-Latn-ES', 'es-Latn-MX'], 'es-US'), 'es-Latn-MX');
      expect(_pick(['zh-Hans-CN'], 'zh-CN'), 'zh-Hans-CN');
      expect(_pick(['zh-Hans-CN', 'zh-Hant-TW'], 'zh-TW'), 'zh-Hans-CN');
    });

    test('an empty language or locale never matches', () {
      expect(_pick(['', '_US'], 'es-US'), isNull);
      expect(_pick(['es-US'], ''), isNull);
      expect(_pick(['', 'es-US'], '-US'), isNull);
    });
  });

  group('SynthesisPhoneVoice', () {
    test('canSpeak is false and synchronous until voices are known', () {
      final h = _make([]);
      expect(h.voice.canSpeak('es-US'), isFalse);
      h.fake.list = [_V('es-MX')];
      h.fake.fireChanged();
      expect(h.voice.canSpeak('es-US'), isTrue);
    });

    test('canSpeak and speak ignore network-only voices', () async {
      final h = _make([_V('es-US', local: false)]);
      expect(h.voice.canSpeak('es-US'), isFalse);
      expect(await h.voice.speak('hola', locale: 'es-US'), isFalse);
      expect(h.fake.said, isEmpty);
    });

    test('a network exact match loses to an offline other region', () async {
      final h = _make([_V('es-US', local: false), _V('es-ES')]);
      unawaited(h.voice.speak('hola', locale: 'es-US'));
      expect(h.fake.said.single.voice.lang, 'es-ES');
    });

    test('voiceschanged adds and removes voices', () {
      final h = _make([_V('es-MX')]);
      expect(h.voice.canSpeak('es-US'), isTrue);
      h.fake.list = [_V('fr-FR')];
      expect(
        h.voice.canSpeak('es-US'),
        isTrue,
        reason: 'cached until the event',
      );
      h.fake.fireChanged();
      expect(h.voice.canSpeak('es-US'), isFalse);
      expect(h.voice.canSpeak('fr-FR'), isTrue);
    });

    test('asks again while unknown, never once known', () {
      final h = _make([]);
      final first = h.fake.voicesCalls;
      h.voice.canSpeak('es-US');
      h.voice.canSpeak('es-US');
      expect(h.fake.voicesCalls, first + 2);
      h.fake.list = [_V('es-MX', local: false)];
      expect(h.voice.canSpeak('es-US'), isFalse);
      final known = h.fake.voicesCalls;
      h.voice.canSpeak('es-US');
      h.voice.canSpeak('fr-FR');
      expect(h.fake.voicesCalls, known, reason: 'a network-only list is known');
    });

    test('speak is called synchronously, with the voice and the text', () {
      final h = _make([_V('es-MX')]);
      unawaited(h.voice.speak('hola', locale: 'es-US'));
      expect(h.fake.said, hasLength(1));
      expect(h.fake.said.single.text, 'hola');
      expect(h.fake.said.single.voice.lang, 'es-MX');
      expect(h.fake.cancels, 0, reason: 'no cancel when idle');
    });

    test('natural end completes true, an error false', () async {
      final h = _make([_V('es-MX')]);
      final a = h.voice.speak('hola', locale: 'es-US');
      h.fake.said.last.onEnd();
      expect(await a, isTrue);
      final b = h.voice.speak('adios', locale: 'es-US');
      h.fake.said.last.onError();
      expect(await b, isFalse);
    });

    test(
      'stop completes false and cancels once; silent stop does nothing',
      () async {
        final h = _make([_V('es-MX')]);
        await h.voice.stop();
        expect(h.fake.cancels, 0);
        final a = h.voice.speak('hola', locale: 'es-US');
        await h.voice.stop();
        expect(await a, isFalse);
        expect(h.fake.cancels, 1);
        await h.voice.stop();
        expect(h.fake.cancels, 1);
        final b = h.voice.speak('otra', locale: 'es-US');
        h.fake.said.last.onEnd();
        expect(await b, isTrue);
        await h.voice.stop();
        expect(h.fake.cancels, 1, reason: 'the text was already over');
      },
    );

    test('a replacement: old false, new unaffected by late events', () async {
      final h = _make([_V('es-MX')]);
      final a = h.voice.speak('uno', locale: 'es-US');
      final old = h.fake.said.last;
      final b = h.voice.speak('dos', locale: 'es-US');
      expect(h.fake.cancels, 1);
      expect(await a, isFalse);
      old.onEnd();
      old.onError();
      var done = false;
      unawaited(b.then((_) => done = true));
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);
      h.fake.said.last.onEnd();
      expect(await b, isTrue);
    });

    test('the old turn is false before cancel fires its end', () async {
      for (final mode in ['end', 'error']) {
        final h = _make([_V('es-MX')]);
        h.fake
          ..endOnCancel = mode == 'end'
          ..errorOnCancel = mode == 'error';
        final a = h.voice.speak('uno', locale: 'es-US');
        unawaited(h.voice.speak('dos', locale: 'es-US'));
        expect(await a, isFalse, reason: mode);
        final c = h.voice.speak('tres', locale: 'es-US');
        await h.voice.stop();
        expect(await c, isFalse, reason: mode);
      }
    });

    test('speech this voice did not start is cancelled first', () async {
      final h = _make([_V('es-MX')]);
      h.fake.foreignBusy = true;
      unawaited(h.voice.speak('hola', locale: 'es-US'));
      expect(h.fake.cancels, 1);
      expect(h.fake.said, hasLength(1));
    });

    test('an end inside speak completes true and leaves no timer', () async {
      final h = _make([_V('es-MX')]);
      h.fake.endOnSpeak = true;
      expect(await h.voice.speak('hola', locale: 'es-US'), isTrue);
      await h.voice.stop();
      expect(h.fake.cancels, 0);
    });

    test('blank text and an unknown locale are false', () async {
      final h = _make([_V('es-MX')]);
      expect(await h.voice.speak('  \n', locale: 'es-US'), isFalse);
      expect(await h.voice.speak('hola', locale: 'fr-FR'), isFalse);
      expect(h.fake.said, isEmpty);
    });

    test('blank text still ends the previous turn', () async {
      final h = _make([_V('es-MX')]);
      final a = h.voice.speak('uno', locale: 'es-US');
      expect(await h.voice.speak('', locale: 'es-US'), isFalse);
      expect(await a, isFalse);
      expect(h.fake.cancels, 1);
    });

    test(
      'nothing throws and every future completes when everything throws',
      () async {
        final f = _Fake()
          ..list = [_V('es-MX')]
          ..throwAll = true;
        final v = SynthesisPhoneVoice(
          f,
          limit: (_) => const Duration(seconds: 5),
        );
        expect(v.canSpeak('es-US'), isFalse);
        expect(await v.speak('hola', locale: 'es-US'), isFalse);
        await v.stop();
        f.throwAll = false;
        f.fireChanged();
        expect(v.canSpeak('es-US'), isTrue);
        f.throwAll = true;
        expect(await v.speak('hola', locale: 'es-US'), isFalse);
        await v.stop();
      },
    );

    test('a synchronous throw in speak is false and clears the turn', () async {
      final thrower = _ThrowOnSpeak()..list = [_V('es-MX')];
      final v = SynthesisPhoneVoice(thrower);
      expect(await v.speak('hola', locale: 'es-US'), isFalse);
      await v.stop();
      expect(thrower.cancels, 0);
    });

    test('the watchdog gives up a swallowed text and cancels', () async {
      final h = _make([_V('es-MX')], limit: const Duration(milliseconds: 20));
      final a = h.voice.speak('hola', locale: 'es-US');
      final old = h.fake.said.last;
      expect(await a, isFalse);
      expect(h.fake.cancels, 1);
      old.onEnd();
      await h.voice.stop();
      expect(h.fake.cancels, 1, reason: 'a late end changes nothing');
    });

    test('a settled turn leaves no watchdog behind', () async {
      final h = _make([_V('es-MX')], limit: const Duration(milliseconds: 20));
      final a = h.voice.speak('hola', locale: 'es-US');
      h.fake.said.last.onEnd();
      expect(await a, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(h.fake.cancels, 0);
    });
  });
}

class _ThrowOnSpeak extends _Fake {
  @override
  void speak(
    String text,
    SynthesisVoice voice, {
    required void Function() onEnd,
    required void Function() onError,
  }) => throw StateError('no');
}
