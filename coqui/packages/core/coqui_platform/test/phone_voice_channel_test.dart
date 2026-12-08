import 'dart:async';

import 'package:coqui_platform/src/io/channel_synthesizer.dart';
import 'package:coqui_platform/src/speech/phone_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel(phoneVoiceChannelName);

Map<String, Object> _v(String id, String lang, bool local) => {
  'id': id,
  'lang': lang,
  'local': local,
};

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final log = <MethodCall>[];
  var voices = <Object?>[];
  Object? Function(MethodCall call)? onSpeak;

  Future<void> native(String method, Object? args) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          phoneVoiceChannelName,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          ),
          (_) {},
        );
    await _tick();
  }

  void mock({bool voicesThrow = false}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          log.add(call);
          switch (call.method) {
            case 'voices':
              if (voicesThrow) throw PlatformException(code: 'x');
              return voices;
            case 'speak':
              return onSpeak == null ? true : onSpeak!(call);
          }
          return null;
        });
  }

  setUp(() {
    log.clear();
    voices = [];
    onSpeak = null;
    mock();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<(ChannelSynthesizer, SynthesisPhoneVoice)> make() async {
    final s = ChannelSynthesizer(_channel);
    final p = SynthesisPhoneVoice(s, limit: (_) => const Duration(seconds: 30));
    await _tick();
    await _tick();
    return (s, p);
  }

  List<MethodCall> calls(String m) => log.where((c) => c.method == m).toList();

  group('voice listing', () {
    test('parses entries and skips malformed ones', () async {
      voices = [
        _v('a', 'es-ES', true),
        'junk',
        {'id': 1, 'lang': 'es', 'local': true},
        {'id': 'b', 'lang': 'es'},
        {'id': 'c', 'lang': 'es', 'local': 'yes'},
        {'id': 'd', 'local': true},
        _v('e', 'es-MX', false),
      ];
      final (s, _) = await make();
      final list = s.voices().cast<ChannelVoice>();
      expect(list.map((v) => v.id), ['a', 'e']);
      expect(list.map((v) => v.local), [true, false]);
    });

    test('a network voice is never chosen, even the exact locale', () async {
      voices = [_v('net', 'es-US', false), _v('es', 'es-ES', true)];
      final (s, _) = await make();
      final chosen = chooseVoice(s.voices(), 'es-US') as ChannelVoice;
      expect(chosen.id, 'es');
    });
  });

  group('Americas preference', () {
    test('es-MX beats es-ES for es-US', () async {
      voices = [_v('spain', 'es-ES', true), _v('mex', 'es-MX', true)];
      final (_, p) = await make();
      expect(p.canSpeak('es-US'), isTrue);
      final f = p.speak('hola', locale: 'es-US');
      await _tick();
      expect(calls('speak').single.arguments['voice'], 'mex');
      await native('done', {'id': 0, 'ok': true});
      expect(await f, isTrue);
    });

    test('a network es-US voice loses to a local es-ES', () async {
      voices = [_v('net', 'es-US', false), _v('spain', 'es-ES', true)];
      final (_, p) = await make();
      unawaited(p.speak('hola', locale: 'es-US'));
      await _tick();
      expect(calls('speak').single.arguments['voice'], 'spain');
    });
  });

  group('voices not known yet', () {
    test('canSpeak is false until the list is known', () async {
      final s = ChannelSynthesizer(_channel);
      final p = SynthesisPhoneVoice(s);
      expect(p.canSpeak('es-US'), isFalse);
      await _tick();
      expect(p.canSpeak('es-US'), isFalse);
      voices = [_v('mex', 'es-MX', true)];
      await native('voicesChanged', null);
      expect(p.canSpeak('es-US'), isTrue);
    });
  });

  group('completion', () {
    setUp(() => voices = [_v('mex', 'es-MX', true)]);

    test('true only after done ok for its id', () async {
      final (s, p) = await make();
      var finished = false;
      final f = p.speak('hola', locale: 'es-MX').then((v) {
        finished = true;
        return v;
      });
      await _tick();
      expect(finished, isFalse);
      expect(s.busy, isTrue);
      await native('done', {'id': 0, 'ok': true});
      expect(await f, isTrue);
      expect(s.busy, isFalse);
    });

    test('done not ok completes false', () async {
      final (_, p) = await make();
      final f = p.speak('hola', locale: 'es-MX');
      await _tick();
      await native('done', {'id': 0, 'ok': false});
      expect(await f, isFalse);
    });

    test('native speak returning false completes false', () async {
      onSpeak = (_) => false;
      final (_, p) = await make();
      expect(await p.speak('hola', locale: 'es-MX'), isFalse);
    });

    test('a done for an unknown id changes nothing', () async {
      final (_, p) = await make();
      var finished = false;
      final f = p.speak('hola', locale: 'es-MX').then((v) {
        finished = true;
        return v;
      });
      await _tick();
      await native('done', {'id': 99, 'ok': true});
      await native('done', 'garbage');
      await native('done', {'id': 'x', 'ok': true});
      expect(finished, isFalse);
      await native('done', {'id': 0, 'ok': true});
      expect(await f, isTrue);
      await native('done', {'id': 0, 'ok': false});
    });
  });

  group('cancellation', () {
    setUp(() => voices = [_v('mex', 'es-MX', true)]);

    test('a second speak ends the first false, stop before speak', () async {
      final (_, p) = await make();
      final first = p.speak('uno', locale: 'es-MX');
      await _tick();
      final second = p.speak('dos', locale: 'es-MX');
      await _tick();
      expect(await first, isFalse);
      final order = log.map((c) => c.method).where((m) => m != 'voices');
      expect(order.toList(), ['speak', 'stop', 'speak']);
      // The stopped text's late callback is dropped.
      await native('done', {'id': 0, 'ok': false});
      await native('done', {'id': 1, 'ok': true});
      expect(await second, isTrue);
    });

    test('stop ends the pending speak and sends stop', () async {
      final (_, p) = await make();
      final f = p.speak('uno', locale: 'es-MX');
      await _tick();
      await p.stop();
      expect(await f, isFalse);
      expect(calls('stop'), hasLength(1));
    });

    test('stop when idle sends nothing', () async {
      final (_, p) = await make();
      await p.stop();
      await _tick();
      expect(calls('stop'), isEmpty);
    });
  });

  group('errors are swallowed', () {
    test('voices throws a PlatformException', () async {
      mock(voicesThrow: true);
      final (_, p) = await make();
      expect(p.canSpeak('es-US'), isFalse);
      expect(await p.speak('hola', locale: 'es-US'), isFalse);
    });

    test('speak and stop throw a PlatformException', () async {
      voices = [_v('mex', 'es-MX', true)];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            if (call.method == 'voices') return voices;
            throw PlatformException(code: 'x');
          });
      final (_, p) = await make();
      expect(await p.speak('hola', locale: 'es-MX'), isFalse);
      final pending = p.speak('hola', locale: 'es-MX');
      await p.stop();
      expect(await pending, isFalse);
      await _tick();
    });

    test('no handler at all', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
      final (_, p) = await make();
      expect(p.canSpeak('es-US'), isFalse);
      expect(await p.speak('hola', locale: 'es-US'), isFalse);
      await p.stop();
    });
  });

  group('loading', () {
    test(
      'an empty list is asked for once; voicesChanged loads again',
      () async {
        final (_, p) = await make();
        for (var i = 0; i < 10; i++) {
          expect(p.canSpeak('es-US'), isFalse);
          await _tick();
        }
        expect(calls('voices'), hasLength(1));
        voices = [_v('mex', 'es-MX', true)];
        await native('voicesChanged', null);
        await _tick();
        expect(calls('voices'), hasLength(2));
        expect(p.canSpeak('es-US'), isTrue);
      },
    );

    test('a reload with the same list does not call listeners', () async {
      voices = [_v('mex', 'es-MX', true)];
      final s = ChannelSynthesizer(_channel);
      var calledCount = 0;
      s.onVoicesChanged(() => calledCount++);
      await _tick();
      await _tick();
      expect(calledCount, 1);
      await native('voicesChanged', null);
      await _tick();
      expect(calls('voices'), hasLength(2));
      expect(calledCount, 1);
      voices = [_v('mex', 'es-MX', true), _v('spain', 'es-ES', true)];
      await native('voicesChanged', null);
      await _tick();
      expect(calledCount, 2);
    });

    test('a failed load is retried by the next voices() call', () async {
      mock(voicesThrow: true);
      final s = ChannelSynthesizer(_channel);
      await _tick();
      await _tick();
      expect(calls('voices'), hasLength(1));
      expect(s.voices(), isEmpty);
      await _tick();
      expect(calls('voices'), hasLength(2));
    });
  });
}
