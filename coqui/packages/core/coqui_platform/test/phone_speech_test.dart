@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:coqui_platform/src/io/phone_speech.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _FakeSpeechPlugin implements SpeechPlugin {
  bool permission = true;
  bool initResult = true;
  SpeechErrorListener? onError;
  SpeechStatusListener? onStatus;
  final List<Duration?> listenForCalls = [];
  final List<Duration?> pauseForCalls = [];
  final List<SpeechListenOptions?> listenCalls = [];
  bool throwOnDevice = false;
  bool throwAlways = false;
  String? errorOnDeviceMsg;
  String? errorAlwaysMsg;
  bool emitDoneAfterOnDeviceError = false;
  SpeechRecognitionResult? nextResult;

  @override
  Future<bool> get hasPermission async => permission;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
  }) async {
    this.onError = onError;
    this.onStatus = onStatus;
    return initResult;
  }

  @override
  Future<void> listen({
    SpeechResultListener? onResult,
    Duration? listenFor,
    Duration? pauseFor,
    SpeechListenOptions? listenOptions,
  }) async {
    listenForCalls.add(listenFor);
    pauseForCalls.add(pauseFor);
    listenCalls.add(listenOptions);
    if (throwAlways) {
      throw ListenFailedException('failed');
    }
    if (throwOnDevice && listenOptions?.onDevice == true) {
      throw ListenFailedException('on device failed');
    }
    if (errorAlwaysMsg != null) {
      scheduleMicrotask(() {
        onError?.call(SpeechRecognitionError(errorAlwaysMsg!, true));
      });
      return;
    }
    if (errorOnDeviceMsg != null && listenOptions?.onDevice == true) {
      scheduleMicrotask(() {
        onError?.call(SpeechRecognitionError(errorOnDeviceMsg!, true));
        if (emitDoneAfterOnDeviceError) {
          onStatus?.call(SpeechToText.doneStatus);
        }
      });
      return;
    }
    scheduleMicrotask(() {
      onResult?.call(
        nextResult ??
            SpeechRecognitionResult([
              SpeechRecognitionWords('hola', null, 1.0),
            ], ResultType.finalResult.value),
      );
      onStatus?.call(SpeechToText.doneStatus);
    });
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}

void main() {
  group('PhoneSpeech onDevice & DNS probe (S10 / N7)', () {
    test('source file does not hardcode www.google.com DNS probe', () {
      final source = File('lib/src/io/phone_speech.dart').readAsStringSync();
      expect(source, isNot(contains('www.google.com')));
    });

    test(
      'online() returns true with 0 DNS lookups when on-device is supported',
      () async {
        final lookups = <String>[];
        final phone = PhoneSpeech(
          lookupHost: (host) async {
            lookups.add(host);
            return false;
          },
          plugin: _FakeSpeechPlugin(),
        );
        expect(await phone.online(), isTrue);
        expect(lookups, isEmpty);
      },
    );

    test(
      'online() skips DNS lookup by default even when on-device is unsupported',
      () async {
        final lookups = <String>[];
        final phone = PhoneSpeech(
          onDeviceSupported: ({localeId}) async => false,
          lookupHost: (host) async {
            lookups.add(host);
            return false;
          },
          plugin: _FakeSpeechPlugin(),
        );
        expect(await phone.online(), isTrue);
        expect(lookups, isEmpty);
      },
    );

    test('online() uses explicit networkProbeHost only when on-device is unsupported', () async {
      final lookups = <String>[];
      final phone = PhoneSpeech(
        networkProbeHost: 'speech.example.test',
        onDeviceSupported: ({localeId}) async => false,
        lookupHost: (host) async {
          lookups.add(host);
          return false;
        },
        plugin: _FakeSpeechPlugin(),
      );
      expect(await phone.online(), isFalse);
      expect(lookups, ['speech.example.test']);
    });

    test('listen prefers onDevice: true when supported', () async {
      final plugin = _FakeSpeechPlugin();
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();
      expect(await listener.available(), isTrue);

      final turn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
      );
      final res = await turn.result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.listenCalls, hasLength(1));
      expect(plugin.listenCalls.single!.onDevice, isTrue);
    });

    test('falls back to onDevice: false when ListenFailedException is thrown and remembers locale', () async {
      final plugin = _FakeSpeechPlugin()..throwOnDevice = true;
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res1 = await listener
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res1.alternatives, ['hola']);
      expect(res1.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);

      // Subsequent turn for the same locale skips onDevice: true immediately.
      final res2 = await listener
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res2.alternatives, ['hola']);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false, false]);
    });

    test('falls back to onDevice: false on onDevice error callback without marking speech unavailable', () async {
      final plugin = _FakeSpeechPlugin()
        ..errorOnDeviceMsg = 'error_language_unavailable';
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res = await listener
          .listen(locale: 'es-PR', limit: const Duration(seconds: 6))
          .result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
      expect(await listener.available(), isTrue);
    });

    test('doneStatus right after onDevice error callback does not finish before fallback completes', () async {
      final plugin = _FakeSpeechPlugin()
        ..errorOnDeviceMsg = 'error_language_unavailable'
        ..emitDoneAfterOnDeviceError = true;
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res = await listener
          .listen(locale: 'es-MX', limit: const Duration(seconds: 6))
          .result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
    });

    test(
      'retries only once even when fallback also reports an error',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..errorAlwaysMsg = 'error_language_unavailable';
        final phone = PhoneSpeech(plugin: plugin);
        final listener = phone.listener();

        final res = await listener
            .listen(locale: 'es-AR', limit: const Duration(seconds: 6))
            .result;
        expect(res.error, 'language-not-supported');
        expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
      },
    );

    test('falls back to onDevice: false on error_assets_not_installed, remembers locale, and stays available', () async {
      final plugin = _FakeSpeechPlugin()
        ..errorOnDeviceMsg = 'error_assets_not_installed';
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res1 = await listener
          .listen(locale: 'es-PR', limit: const Duration(seconds: 6))
          .result;
      expect(res1.alternatives, ['hola']);
      expect(res1.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
      expect(await listener.available(), isTrue);

      final res2 = await listener
          .listen(locale: 'es-PR', limit: const Duration(seconds: 6))
          .result;
      expect(res2.alternatives, ['hola']);
      expect(res2.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false, false]);
    });

    test('falls back to onDevice: false on error_listen_failed, remembers locale, and stays available', () async {
      final plugin = _FakeSpeechPlugin()
        ..errorOnDeviceMsg = 'error_listen_failed';
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res1 = await listener
          .listen(locale: 'es-PR', limit: const Duration(seconds: 6))
          .result;
      expect(res1.alternatives, ['hola']);
      expect(res1.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
      expect(await listener.available(), isTrue);

      final res2 = await listener
          .listen(locale: 'es-PR', limit: const Duration(seconds: 6))
          .result;
      expect(res2.alternatives, ['hola']);
      expect(res2.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false, false]);
    });

    test('passes explicit listenFor (10s) and pauseFor (3s) on initial and fallback listen', () async {
      final plugin = _FakeSpeechPlugin()
        ..errorOnDeviceMsg = 'error_listen_failed';
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();

      final res = await listener
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
      expect(plugin.listenForCalls, [
        const Duration(seconds: 10),
        const Duration(seconds: 10),
      ]);
      expect(plugin.pauseForCalls, [
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ]);
      expect(plugin.listenCalls.map((o) => o!.listenFor), [
        const Duration(seconds: 10),
        const Duration(seconds: 10),
      ]);
      expect(plugin.listenCalls.map((o) => o!.pauseFor), [
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ]);
    });
  });

  group('PhoneSpeech confidence & maxAlternatives (T3.1)', () {
    test('preserves positive confidence and sets topGuess', () async {
      final plugin = _FakeSpeechPlugin()
        ..nextResult = SpeechRecognitionResult([
          SpeechRecognitionWords('hola', null, 0.86),
        ], ResultType.finalResult.value);
      final listener = PhoneSpeech(plugin: plugin).listener();
      final res = await listener
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res.alternatives, ['hola']);
      expect(res.topGuess, 'hola');
      expect(res.confidence, 0.86);
    });

    test(
      'maps SpeechRecognitionWords.missingConfidence (-1.0) to null',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..nextResult = SpeechRecognitionResult([
            SpeechRecognitionWords(
              'hola',
              null,
              SpeechRecognitionWords.missingConfidence,
            ),
          ], ResultType.finalResult.value);
        final listener = PhoneSpeech(plugin: plugin).listener();
        final res = await listener
            .listen(locale: 'es-US', limit: const Duration(seconds: 6))
            .result;
        expect(res.alternatives, ['hola']);
        expect(res.topGuess, 'hola');
        expect(res.confidence, isNull);
      },
    );

    test(
      'normalizes 0.0, negative, NaN, Infinity to null and clamps > 1.0',
      () async {
        for (final raw in [0.0, -0.5, double.nan, double.infinity]) {
          final plugin = _FakeSpeechPlugin()
            ..nextResult = SpeechRecognitionResult([
              SpeechRecognitionWords('hola', null, raw),
            ], ResultType.finalResult.value);
          final res = await PhoneSpeech(plugin: plugin)
              .listener()
              .listen(locale: 'es-US', limit: const Duration(seconds: 6))
              .result;
          expect(res.confidence, isNull, reason: 'raw=$raw');
        }

        final clampedPlugin = _FakeSpeechPlugin()
          ..nextResult = SpeechRecognitionResult([
            SpeechRecognitionWords('hola', null, 1.35),
          ], ResultType.finalResult.value);
        final clampedRes = await PhoneSpeech(plugin: clampedPlugin)
            .listener()
            .listen(locale: 'es-US', limit: const Duration(seconds: 6))
            .result;
        expect(clampedRes.confidence, 1.0);
      },
    );

    test(
      'maxAlternatives: 1 returns only the first alternate and top confidence',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..nextResult = SpeechRecognitionResult([
            SpeechRecognitionWords('casa', null, 0.91),
            SpeechRecognitionWords('caza', null, 0.72),
            SpeechRecognitionWords('cosa', null, 0.55),
            SpeechRecognitionWords('pasa', null, 0.40),
            SpeechRecognitionWords('tasa', null, 0.25),
          ], ResultType.finalResult.value);
        final listener = PhoneSpeech(plugin: plugin).listener();
        final res = await listener
            .listen(
              locale: 'es-US',
              limit: const Duration(seconds: 6),
              maxAlternatives: 1,
            )
            .result;
        expect(res.alternatives, ['casa']);
        expect(res.topGuess, 'casa');
        expect(res.confidence, 0.91);
      },
    );

    test('default maxAlternatives (5) preserves up to 5 alternates with confidence and topGuess', () async {
      final plugin = _FakeSpeechPlugin()
        ..nextResult = SpeechRecognitionResult([
          SpeechRecognitionWords('uno', null, 0.84),
          SpeechRecognitionWords('dos', null, 0.70),
          SpeechRecognitionWords('tres', null, 0.60),
          SpeechRecognitionWords('cuatro', null, 0.50),
          SpeechRecognitionWords('cinco', null, 0.40),
          SpeechRecognitionWords('seis', null, 0.30),
        ], ResultType.finalResult.value);
      final listener = PhoneSpeech(plugin: plugin).listener();
      final res = await listener
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res.alternatives, ['uno', 'dos', 'tres', 'cuatro', 'cinco']);
      expect(res.topGuess, 'uno');
      expect(res.confidence, 0.84);
    });

    test(
      'empty alternates yields empty list, topGuess null, confidence null',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..nextResult = SpeechRecognitionResult(
            const [],
            ResultType.finalResult.value,
          );
        final listener = PhoneSpeech(plugin: plugin).listener();
        final res = await listener
            .listen(locale: 'es-US', limit: const Duration(seconds: 6))
            .result;
        expect(res.alternatives, isEmpty);
        expect(res.topGuess, isNull);
        expect(res.confidence, isNull);
      },
    );

    test(
      'digit transcript passes through verbatim (no hardcoded mapping)',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..nextResult = SpeechRecognitionResult([
            SpeechRecognitionWords('3', null, 0.95),
          ], ResultType.finalResult.value);
        final listener = PhoneSpeech(plugin: plugin).listener();
        final res = await listener
            .listen(
              locale: 'es-US',
              limit: const Duration(seconds: 6),
              maxAlternatives: 1,
            )
            .result;
        expect(res.alternatives, ['3']);
        expect(res.topGuess, '3');
        expect(res.confidence, 0.95);
      },
    );

    test(
      'onDevice fallback preserves confidence and maxAlternatives: 1',
      () async {
        final plugin = _FakeSpeechPlugin()
          ..errorOnDeviceMsg = 'error_language_unavailable'
          ..nextResult = SpeechRecognitionResult([
            SpeechRecognitionWords('agua', null, 0.89),
            SpeechRecognitionWords('hagua', null, 0.41),
          ], ResultType.finalResult.value);
        final listener = PhoneSpeech(plugin: plugin).listener();
        final res = await listener
            .listen(
              locale: 'es-PR',
              limit: const Duration(seconds: 6),
              maxAlternatives: 1,
            )
            .result;
        expect(plugin.listenCalls.map((o) => o!.onDevice), [true, false]);
        expect(res.alternatives, ['agua']);
        expect(res.topGuess, 'agua');
        expect(res.confidence, 0.89);
        expect(res.error, isNull);
      },
    );
  });
}
