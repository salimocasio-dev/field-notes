import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _RecordingSource implements CallTokenSource {
  CallBrief? brief;
  List<String>? wordsOpen;
  List<String>? wordsHeard;

  @override
  Future<CallToken> fetchToken(
    CallBrief brief, {
    List<String> wordsOpen = const [],
    List<String> wordsHeard = const [],
  }) async {
    this.brief = brief;
    this.wordsOpen = wordsOpen;
    this.wordsHeard = wordsHeard;
    return CallToken.conversationToken('t');
  }
}

class _RefusingSource implements CallTokenSource {
  @override
  Future<CallToken> fetchToken(
    CallBrief brief, {
    List<String> wordsOpen = const [],
    List<String> wordsHeard = const [],
  }) async => throw const CallStartError(
    CallStartFailure.dailyLimit,
    'daily limit reached',
  );
}

CallBrief _brief() => CallBrief(
  placeId: 'casa',
  minutes: 5,
  job: 'Pide un café con leche.',
  opening: '¡Hola! ¿Qué deseas?',
);

void main() {
  group('CallToken', () {
    test('needs exactly one of signedUrl or conversationToken', () {
      expect(() => CallToken(), throwsArgumentError);
      expect(
        () => CallToken(signedUrl: 'wss://x', conversationToken: 't'),
        throwsArgumentError,
      );
    });

    test('rejects blank values', () {
      expect(() => CallToken(signedUrl: '  '), throwsArgumentError);
      expect(() => CallToken(conversationToken: '  '), throwsArgumentError);
    });

    test('connection type rules', () {
      expect(
        () => CallToken(signedUrl: 'wss://x', connectionType: 'webrtc'),
        throwsArgumentError,
      );
      expect(
        () => CallToken.conversationToken('t', connectionType: ''),
        throwsArgumentError,
      );
      expect(CallToken.signedUrl('wss://x').connectionType, 'websocket');
      expect(CallToken.conversationToken('t').connectionType, 'webrtc');
      expect(
        CallToken.conversationToken(
          't',
          connectionType: 'websocket',
        ).connectionType,
        'websocket',
      );
    });

    test('named constructors carry the server fields', () {
      final at = DateTime.utc(2026, 11, 30);
      final a = CallToken.signedUrl(
        'wss://x',
        expiresAt: at,
        maxDurationSeconds: 300,
        dailyLimit: 3,
        remainingToday: 2,
      );
      final b = CallToken.conversationToken(
        't',
        expiresAt: at,
        maxDurationSeconds: 300,
        dailyLimit: 3,
        remainingToday: 2,
      );
      for (final t in [a, b]) {
        expect(t.expiresAt, at);
        expect(t.maxDurationSeconds, 300);
        expect(t.dailyLimit, 3);
        expect(t.remainingToday, 2);
      }
      expect(a.signedUrl, 'wss://x');
      expect(b.conversationToken, 't');
    });

    test('toString never prints the credential', () {
      expect(
        '${CallToken.signedUrl('wss://secret')}',
        isNot(contains('secret')),
      );
      expect(
        '${CallToken.conversationToken('tok-secret')}',
        isNot(contains('tok-secret')),
      );
    });
  });

  group('CallTokenSource', () {
    test('receives the brief and word lists (empty by default)', () async {
      final source = _RecordingSource();
      final brief = _brief();
      final token = await source.fetchToken(brief);
      expect(token.conversationToken, 't');
      expect(source.brief, same(brief));
      expect(source.wordsOpen, isEmpty);
      expect(source.wordsHeard, isEmpty);
      await source.fetchToken(brief, wordsOpen: ['a'], wordsHeard: ['b']);
      expect(source.wordsOpen, ['a']);
      expect(source.wordsHeard, ['b']);
    });

    test('a refusal reaches the caller as a CallStartError with its kind', () {
      final CallTokenSource source = _RefusingSource();
      expect(
        source.fetchToken(_brief()),
        throwsA(
          isA<CallStartError>().having(
            (e) => e.kind,
            'kind',
            CallStartFailure.dailyLimit,
          ),
        ),
      );
    });
  });
}
