import 'package:coqui_platform/src/io/phone_speech.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel(speechChannelName);

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final log = <MethodCall>[];
  Object? Function(MethodCall call)? answer;

  Future<void> native(String method, Object? args) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          speechChannelName,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          ),
          (_) {},
        );
    await _tick();
  }

  setUp(() {
    log.clear();
    answer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          log.add(call);
          if (answer != null) return answer!(call);
          return call.method == 'listen' ? true : null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('the channel is dev.salimocasio.coqui/speech', () {
    expect(speechChannelName, 'dev.salimocasio.coqui/speech');
  });

  group('requests', () {
    test(
      'hasPermission and initialize ask the native side and give its bool',
      () async {
        answer = (c) => c.method == 'hasPermission';
        final p = ChannelSpeechPlugin(_channel);
        expect(await p.hasPermission, isTrue);
        answer = (c) => false;
        expect(await p.hasPermission, isFalse);
        answer = (c) => true;
        expect(
          await p.initialize(
            onStatus: (_, _) {},
            onResult: (_, _, _, _, _) {},
            onOutcome: (_, {error, status = 'done'}) {},
          ),
          isTrue,
        );
        expect(log.map((c) => c.method), [
          'hasPermission',
          'hasPermission',
          'initialize',
        ]);
      },
    );

    test(
      'hasPermission is false when the native side is missing or throws',
      () async {
        answer = (c) => throw PlatformException(code: 'x');
        expect(await ChannelSpeechPlugin(_channel).hasPermission, isFalse);
      },
    );

    test(
      'listen sends the session, the locale and onDevice, and nothing else',
      () async {
        final p = ChannelSpeechPlugin(_channel);
        await p.listen(sessionId: 7, localeId: 'es-US', onDevice: true);
        await p.listen(sessionId: 8, localeId: 'es-PR', onDevice: false);
        expect(log.map((c) => c.method), ['listen', 'listen']);
        expect(log[0].arguments, {
          'sessionId': 7,
          'localeId': 'es-US',
          'onDevice': true,
        });
        expect(log[1].arguments, {
          'sessionId': 8,
          'localeId': 'es-PR',
          'onDevice': false,
        });
      },
    );

    test('listen throws when the native side does not answer true', () async {
      final p = ChannelSpeechPlugin(_channel);
      for (final a in <Object?>[false, null]) {
        answer = (c) => a;
        await expectLater(
          p.listen(sessionId: 1, localeId: 'es', onDevice: false),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              "code",
              "error_listen_failed",
            ),
          ),
        );
      }
    });

    test(
      'listen throws the platform error when the native side fails',
      () async {
        answer = (c) =>
            throw PlatformException(code: 'error_language_unavailable');
        await expectLater(
          ChannelSpeechPlugin(_channel)
              .listen(sessionId: 1, localeId: 'es', onDevice: true),
          throwsA(isA<PlatformException>()),
        );
      },
    );

    test('stop and cancel without a session id send no arguments', () async {
      final p = ChannelSpeechPlugin(_channel);
      await p.stop();
      await p.cancel();
      expect(log.map((c) => c.method), ['stop', 'cancel']);
      expect(log.every((c) => c.arguments == null), isTrue);
    });

    test('stop and cancel carry the session id when given', () async {
      final p = ChannelSpeechPlugin(_channel);
      await p.stop(sessionId: 4);
      await p.cancel(sessionId: 5);
      expect(log.map((c) => c.method), ['stop', 'cancel']);
      expect(log[0].arguments, {'sessionId': 4});
      expect(log[1].arguments, {'sessionId': 5});
    });
  });

  group('events from the native side', () {
    final statuses = <(int, String)>[];
    final results = <String>[];
    final outcomes = <(int, String?, String)>[];

    Future<void> attach() async {
      statuses.clear();
      results.clear();
      outcomes.clear();
      answer = (c) => true;
      await ChannelSpeechPlugin(_channel).initialize(
        onStatus: (id, s) => statuses.add((id, s)),
        onResult: (id, a, c, r, f) =>
            results.add('$id|${a.join(',')}|$c|$r|$f'),
        onOutcome: (id, {error, status = 'done'}) =>
            outcomes.add((id, error, status)),
      );
    }

    test(
      'status, result and outcome are decoded with their session id',
      () async {
        await attach();
        await native('status', {'sessionId': 3, 'status': 'listening'});
        await native('status', {'sessionId': 3, 'status': 'notListening'});
        await native('result', {
          'sessionId': 3,
          'alternates': ['hola', 'ola'],
          'confidence': 0.75,
          'hasConfidenceRating': true,
          'final': true,
        });
        await native('outcome', {'sessionId': 3});
        await native('outcome', {
          'sessionId': 4,
          'error': 'error_assets_not_installed',
        });
        expect(statuses, [(3, 'listening'), (3, 'notListening')]);
        expect(results, ['3|hola,ola|0.75|true|true']);
        expect(outcomes, [
          (3, null, 'done'),
          (4, 'error_assets_not_installed', 'done'),
        ]);
      },
    );

    test(
      'a result with confidence -1 and no rating is passed on as it is',
      () async {
        await attach();
        await native('result', {
          'sessionId': 2,
          'alternates': ['a'],
          'confidence': -1,
          'hasConfidenceRating': false,
          'final': false,
        });
        expect(results, ['2|a|-1.0|false|false']);
      },
    );

    test('bad arguments are ignored', () async {
      await attach();
      await native('status', null);
      await native('status', 'junk');
      await native('status', {'status': 'listening'});
      await native('status', {'sessionId': '3', 'status': 'listening'});
      await native('status', {'sessionId': 3, 'status': 5});
      await native('result', {'sessionId': 3, 'alternates': 'hola'});
      await native('result', {
        'alternates': ['a'],
      });
      await native('outcome', {'sessionId': 'x'});
      await native('outcome', null);
      await native('somethingElse', {'sessionId': 1});
      expect(statuses, isEmpty);
      expect(results, isEmpty);
      expect(outcomes, isEmpty);
    });

    test(
      'non-string alternates are skipped and a non-string error is no error',
      () async {
        await attach();
        await native('result', {
          'sessionId': 5,
          'alternates': ['a', 1, null, 'b'],
          'confidence': 'high',
          'hasConfidenceRating': 'yes',
          'final': 1,
        });
        await native('outcome', {'sessionId': 5, 'error': 7});
        expect(results, ['5|a,b|null|false|false']);
        expect(outcomes, [(5, null, 'done')]);
      },
    );
  });
}
