import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/transcript_scorer.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/scribe_transcript.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTransport implements ScribeTranscriptTransport {
  final List<ScribeTranscribeRequest> requests = [];
  final List<Object> outcomes = [];

  @override
  Future<ScribeTranscriptResponse> transcribe(
    ScribeTranscribeRequest request,
  ) async {
    requests.add(request);
    if (outcomes.isEmpty) {
      return const ScribeTranscriptResponse();
    }
    final next = outcomes.removeAt(0);
    if (next is Exception) throw next;
    if (next is Error) throw next;
    return next as ScribeTranscriptResponse;
  }
}

void main() {
  group('scribeToWebVtt', () {
    test('converts ElevenLabs words with spacing and audio_event tokens', () {
      final response = ScribeTranscriptResponse.fromJson({
        'text': 'Hola amigo! ¿Cómo estás?',
        'language_code': 'es',
        'words': [
          {'text': 'Hola', 'start': 0.0, 'end': 0.4, 'type': 'word'},
          {'text': ' ', 'start': 0.4, 'end': 0.45, 'type': 'spacing'},
          {'text': 'amigo', 'start': 0.45, 'end': 0.9, 'type': 'word'},
          {'text': '!', 'start': 0.9, 'end': 0.95, 'type': 'word'},
          {'text': ' ', 'start': 0.95, 'end': 1.0, 'type': 'spacing'},
          {'text': '(music)', 'start': 1.0, 'end': 1.3, 'type': 'audio_event'},
          {'text': ' ', 'start': 1.3, 'end': 1.4, 'type': 'spacing'},
          {'text': '¿Cómo', 'start': 1.4, 'end': 1.8, 'type': 'word'},
          {'text': ' ', 'start': 1.8, 'end': 1.85, 'type': 'spacing'},
          {'text': 'estás?', 'start': 1.85, 'end': 2.3, 'type': 'word'},
        ],
      });

      final vtt = scribeToWebVtt(response);
      expect(
        vtt,
        'WEBVTT\n\n'
        '00:00:00.000 --> 00:00:00.950\n'
        'Hola amigo!\n\n'
        '00:00:01.400 --> 00:00:02.300\n'
        '¿Cómo estás?\n',
      );
      final cues = parseSubtitles(vtt);
      expect(cues, hasLength(2));
      expect(cues[0].text, 'Hola amigo!');
      expect(cues[1].text, '¿Cómo estás?');
    });

    test('uses segments or utterances fallback when present', () {
      final fromSegments = ScribeTranscriptResponse.fromJson({
        'segments': [
          {'text': 'Uno dos.', 'start': 0.5, 'end': 1.5, 'speaker_id': 's1'},
          {'text': '   ', 'start': 1.5, 'end': 2.0},
          {'text': 'Tres.', 'start': 2.0, 'end': 2.5},
        ],
      });
      final vttSegments = scribeToWebVtt(fromSegments);
      expect(parseSubtitles(vttSegments).map((c) => c.text), [
        'Uno dos.',
        'Tres.',
      ]);

      final fromUtterances = ScribeTranscriptResponse.fromJson({
        'utterances': [
          {'text': 'مرحبا بكم.', 'start': 0.0, 'end': 1.2},
        ],
      });
      final vttUtterances = scribeToWebVtt(fromUtterances);
      expect(parseSubtitles(vttUtterances).map((c) => c.text), ['مرحبا بكم.']);
    });

    test('splits on Arabic question mark, quotes, pause, speaker, count, and duration', () {
      final response = ScribeTranscriptResponse(
        words: [
          // Arabic sentence break with ؟ and closing quote.
          const ScribeWord(text: 'أين', startSeconds: 0.0, endSeconds: 0.3),
          const ScribeWord(
            text: ' ',
            startSeconds: 0.3,
            endSeconds: 0.3,
            type: 'spacing',
          ),
          const ScribeWord(text: 'البيت؟"', startSeconds: 0.3, endSeconds: 0.8),
          // Pause gap break (>= 0.8s).
          const ScribeWord(text: 'hola', startSeconds: 1.0, endSeconds: 1.2),
          const ScribeWord(
            text: ' ',
            startSeconds: 1.2,
            endSeconds: 1.2,
            type: 'spacing',
          ),
          const ScribeWord(text: 'casa', startSeconds: 2.1, endSeconds: 2.4),
          // Speaker change break.
          const ScribeWord(
            text: 'uno',
            startSeconds: 2.5,
            endSeconds: 2.7,
            speakerId: 'sp1',
          ),
          const ScribeWord(
            text: 'dos',
            startSeconds: 2.8,
            endSeconds: 3.0,
            speakerId: 'sp2',
          ),
          // Max words (2) break.
          const ScribeWord(
            text: 'tres',
            startSeconds: 3.1,
            endSeconds: 3.3,
            speakerId: 'sp2',
          ),
          // Duration (> 1.0s) break.
          const ScribeWord(
            text: 'cuatro',
            startSeconds: 4.0,
            endSeconds: 4.5,
            speakerId: 'sp2',
          ),
        ],
      );

      final vtt = scribeToWebVtt(
        response,
        maxWordsPerCue: 2,
        maxCueDurationSeconds: 1.0,
        maxPauseSeconds: 0.8,
      );
      final cues = parseSubtitles(vtt);
      expect(cues.map((c) => c.text), [
        'أين البيت؟"',
        'hola',
        'casa uno',
        'dos tres',
        'cuatro',
      ]);
    });

    test('clamps end <= start to +250ms, sanitizes --> and newlines, returns empty when no cues', () {
      const response = ScribeTranscriptResponse(
        segments: [
          ScribeSegment(
            text: 'Línea 1 -->\r\nLínea\t2',
            startSeconds: 2.0,
            endSeconds: 2.0,
          ),
        ],
      );
      final vtt = scribeToWebVtt(response);
      expect(
        vtt,
        'WEBVTT\n\n00:00:02.000 --> 00:00:02.250\nLínea 1 -> Línea 2\n',
      );
      final cues = parseSubtitles(vtt);
      expect(
        cues.single.end - cues.single.start,
        const Duration(milliseconds: 250),
      );

      expect(scribeToWebVtt(const ScribeTranscriptResponse()), '');
      expect(
        scribeToWebVtt(
          const ScribeTranscriptResponse(
            words: [
              ScribeWord(
                text: ' ',
                startSeconds: 0,
                endSeconds: 1,
                type: 'spacing',
              ),
              ScribeWord(
                text: '(applause)',
                startSeconds: 1,
                endSeconds: 2,
                type: 'audio_event',
              ),
            ],
          ),
        ),
        '',
      );
    });
  });

  group('YouTube ToS audio boundary & proxy config', () {
    test('isAllowedCreatorAudioUri accepts non-YouTube HTTPS and rejects HTTP/YouTube', () {
      expect(
        isAllowedCreatorAudioUri(Uri.parse('https://cdn.example.test/ep1.mp3')),
        isTrue,
      );
      expect(
        isAllowedCreatorAudioUri(Uri.parse('http://cdn.example.test/ep1.mp3')),
        isFalse,
      );
      expect(isAllowedCreatorAudioUri(Uri.parse('https:///ep1.mp3')), isFalse);

      for (final blocked in [
        'https://youtube.com/watch?v=abc',
        'https://www.youtube.com/audio.mp3',
        'https://m.youtube.com/audio.mp3',
        'https://youtu.be/abc',
        'https://youtube-nocookie.com/embed/abc',
        'https://googlevideo.com/videoplayback',
        'https://rr1---sn.googlevideo.com/videoplayback',
        'https://i.ytimg.com/vi/abc/hqdefault.jpg',
        'https://youtube.com./audio.mp3',
        'https://127.0.0.1/a.mp3',
        'https://169.254.169.254/latest',
        'https://[::1]/a.mp3',
        'https://localhost/a.mp3',
        'https://foo.local/a.mp3',
        'https://api.internal/a.mp3',
        'https://metadata/a.mp3',
      ]) {
        expect(
          isAllowedCreatorAudioUri(Uri.parse(blocked)),
          isFalse,
          reason: blocked,
        );
        expect(
          () => CreatorLicensedAudioUrl(Uri.parse(blocked)),
          throwsArgumentError,
          reason: blocked,
        );
      }

      final allowed = CreatorLicensedAudioUrl(
        Uri.parse('https://media.example.test/talk.m4a'),
      );
      expect(allowed.uri.host, 'media.example.test');
    });

    test(
      'mimeTypeForAudioFileName maps supported extensions and rejects others',
      () {
        expect(mimeTypeForAudioFileName('track.mp3'), 'audio/mpeg');
        expect(mimeTypeForAudioFileName('/tmp/dir.1/VOICE.M4A'), 'audio/mp4');
        expect(mimeTypeForAudioFileName(r'C:\audio\clip.wav'), 'audio/wav');
        expect(mimeTypeForAudioFileName('a.ogg'), 'audio/ogg');
        expect(mimeTypeForAudioFileName('a.webm'), 'audio/webm');
        expect(mimeTypeForAudioFileName('a.mp4'), 'video/mp4');
        expect(mimeTypeForAudioFileName('a.aac'), 'audio/aac');
        expect(mimeTypeForAudioFileName('a.flac'), 'audio/flac');
        expect(mimeTypeForAudioFileName('a.srt'), isNull);
        expect(mimeTypeForAudioFileName('noext'), isNull);
      },
    );

    test('filePickerAudioSourceResolver handles success, cancel, null picker, bad ext, empty bytes', () async {
      await expectLater(
        () => filePickerAudioSourceResolver(null)('vid1'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.unconfigured,
          ),
        ),
      );

      final picker = FakeImportFilePicker([
        PickedImportFile(
          name: 'lesson.mp3',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        null,
        PickedImportFile(name: 'bad.txt', bytes: Uint8List.fromList([1, 2])),
        PickedImportFile(name: 'empty.mp3', bytes: Uint8List(0)),
      ]);
      final resolver = filePickerAudioSourceResolver(picker);

      final ok = await resolver('vid1');
      expect(ok, isA<LocalAudioFile>());
      final local = ok! as LocalAudioFile;
      expect(local.fileName, 'lesson.mp3');
      expect(local.mimeType, 'audio/mpeg');
      expect(picker.asked.single, kAllowedAudioExtensions);

      expect(await resolver('vid1'), isNull);

      await expectLater(
        () => resolver('vid1'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.invalidAudioSource,
          ),
        ),
      );
      await expectLater(
        () => resolver('vid1'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.invalidAudioSource,
          ),
        ),
      );
    });

    test('ScribeProxyConfig validates empty, HTTPS, localhost HTTP, and remote HTTP', () {
      const empty = ScribeProxyConfig();
      expect(empty.parsedUri, isNull);
      expect(empty.isConfigured, isFalse);

      const https = ScribeProxyConfig(
        proxyUrl: 'https://scribe-proxy.example.test/transcribe',
      );
      expect(https.isConfigured, isTrue);

      const localhost = ScribeProxyConfig(proxyUrl: 'http://localhost:8787');
      expect(localhost.isConfigured, isTrue);

      const loopback = ScribeProxyConfig(proxyUrl: 'http://127.0.0.1:8787');
      expect(loopback.isConfigured, isTrue);

      const insecure = ScribeProxyConfig(
        proxyUrl: 'http://scribe-proxy.example.test/transcribe',
      );
      expect(insecure.isConfigured, isFalse);
    });
  });

  group('ElevenLabsScribeAutoTranscriptProvider', () {
    late FakeKeyValueStore kv;
    late TranscriptStore store;
    late _FakeTransport transport;
    late int resolverCalls;
    late List<Duration> delays;

    ScribeAudioSource defaultSource = LocalAudioFile(
      fileName: 'clip.mp3',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      mimeType: 'audio/mpeg',
    );

    ElevenLabsScribeAutoTranscriptProvider makeProvider({
      ScribeProxyConfig? proxyConfig,
      String? defaultLanguageCode,
      bool enabled = true,
      int maxRetries = 2,
      Duration maxRetryDelay = const Duration(seconds: 10),
      ScribeAudioSourceResolver? resolver,
    }) {
      return ElevenLabsScribeAutoTranscriptProvider(
        transport: transport,
        store: store,
        audioSourceResolver:
            resolver ??
            (id) async {
              resolverCalls++;
              return defaultSource;
            },
        proxyConfig: proxyConfig,
        defaultLanguageCode: defaultLanguageCode,
        enabled: enabled,
        maxRetries: maxRetries,
        maxRetryDelay: maxRetryDelay,
        wait: (d) async => delays.add(d),
      );
    }

    setUp(() {
      kv = FakeKeyValueStore();
      store = TranscriptStore(kv);
      transport = _FakeTransport();
      resolverCalls = 0;
      delays = [];
    });

    test('passes multilingual languageCode (es, ar, fr, null) without hardcoding es', () async {
      final provider = makeProvider();

      for (final lang in ['es', 'ar', 'fr', null, '   ']) {
        final vid = 'vid_${lang ?? 'auto'}';
        transport.outcomes.add(
          const ScribeTranscriptResponse(
            segments: [
              ScribeSegment(text: 'Hola.', startSeconds: 0, endSeconds: 1),
            ],
          ),
        );
        await provider.generate(vid, languageCode: lang);
      }

      expect(transport.requests.map((r) => r.languageCode).toList(), [
        'es',
        'ar',
        'fr',
        null,
        null,
      ]);

      transport.outcomes.add(
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(text: 'Bonjour.', startSeconds: 0, endSeconds: 1),
          ],
        ),
      );
      final defaultResult = await makeProvider(defaultLanguageCode: 'fr')
          .generate('vid_default');
      expect(defaultResult, contains('Bonjour.'));
      expect(transport.requests.last.languageCode, 'fr');
    });

    test('caches generated WebVTT in TranscriptStore and skips transport/resolver on cache hit', () async {
      transport.outcomes.add(
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(text: 'La casa.', startSeconds: 0, endSeconds: 1.5),
          ],
        ),
      );
      final provider = makeProvider();
      final first = await provider.generate('vid1', languageCode: 'es');
      expect(first, contains('WEBVTT'));
      expect(transport.requests, hasLength(1));
      expect(resolverCalls, 1);
      expect(store.read('vid1'), first);

      final second = await provider.generate('vid1', languageCode: 'es');
      expect(second, first);
      expect(transport.requests, hasLength(1));
      expect(resolverCalls, 1);

      const seeded = 'WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nPreseeded.\n';
      await store.save('vid2', seeded);
      expect(await provider.generate('vid2', languageCode: 'ar'), seeded);
      expect(transport.requests, hasLength(1));
      expect(resolverCalls, 1);
    });

    test(
      'preserves concurrent learner track saved during in-flight generation',
      () async {
        const learnerTrack =
            'WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nLearner.\n';
        final provider = ElevenLabsScribeAutoTranscriptProvider(
          transport: _ConcurrentSavingTransport(store, 'vid1', learnerTrack),
          store: store,
          audioSourceResolver: (_) async => defaultSource,
        );

        final result = await provider.generate('vid1', languageCode: 'es');
        expect(result, learnerTrack);
        expect(store.read('vid1'), learnerTrack);
      },
    );

    test('retries retryable AutoTranscriptException with backoff and fails fast on non-retryable or generic exceptions', () async {
      transport.outcomes.addAll([
        const AutoTranscriptException(
          AutoTranscriptErrorKind.transient,
          'timeout',
        ),
        const AutoTranscriptException(
          AutoTranscriptErrorKind.rateLimited,
          'slow down',
          retryAfterSeconds: 3,
        ),
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(text: 'Listo.', startSeconds: 0, endSeconds: 1),
          ],
        ),
      ]);

      final provider = makeProvider(maxRetries: 2);
      final vtt = await provider.generate('vid1', languageCode: 'es');
      expect(vtt, contains('Listo.'));
      expect(transport.requests, hasLength(3));
      expect(delays, const [Duration(milliseconds: 500), Duration(seconds: 3)]);

      // Generic Exception (e.g. FormatException) is NOT retried and fails
      // immediately so completed upstream requests are never re-billed.
      delays.clear();
      transport.requests.clear();
      transport.outcomes.addAll([
        const FormatException('malformed response json'),
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(
              text: 'Should not retry.',
              startSeconds: 0,
              endSeconds: 1,
            ),
          ],
        ),
      ]);
      await expectLater(
        () => provider.generate('vid2', languageCode: 'es'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.failed,
          ),
        ),
      );
      expect(transport.requests, hasLength(1));
      expect(delays, isEmpty);
    });

    test('rateLimited with retryAfterSeconds exceeding maxRetryDelay fails immediately without undercutting server Retry-After', () async {
      transport.outcomes.addAll([
        const AutoTranscriptException(
          AutoTranscriptErrorKind.rateLimited,
          'slow down',
          retryAfterSeconds: 30,
        ),
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(
              text: 'Should not retry.',
              startSeconds: 0,
              endSeconds: 1,
            ),
          ],
        ),
      ]);

      final provider = makeProvider(
        maxRetries: 2,
        maxRetryDelay: const Duration(seconds: 10),
      );
      await expectLater(
        () => provider.generate('vid_rate_cap', languageCode: 'es'),
        throwsA(
          isA<AutoTranscriptException>()
              .having(
                (e) => e.kind,
                'kind',
                AutoTranscriptErrorKind.rateLimited,
              )
              .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 30),
        ),
      );
      expect(transport.requests, hasLength(1));
      expect(delays, isEmpty);
    });

    test('consults ScribeProxyConfig: unconfigured throws without calling resolver/transport, cache still hits, valid HTTPS proceeds', () async {
      final unconfigured = makeProvider(proxyConfig: const ScribeProxyConfig());
      await expectLater(
        () => unconfigured.generate('vid_unconfigured', languageCode: 'es'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.unconfigured,
          ),
        ),
      );
      expect(resolverCalls, 0);
      expect(transport.requests, isEmpty);

      // Cached transcript still returns without needing proxy configuration.
      const cachedTrack = 'WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nCached.\n';
      await store.save('vid_cached_unconfigured', cachedTrack);
      expect(
        await unconfigured.generate(
          'vid_cached_unconfigured',
          languageCode: 'es',
        ),
        cachedTrack,
      );
      expect(resolverCalls, 0);
      expect(transport.requests, isEmpty);

      // Configured HTTPS proxy proceeds normally.
      transport.outcomes.add(
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(text: 'Configurado.', startSeconds: 0, endSeconds: 1),
          ],
        ),
      );
      final configured = makeProvider(
        proxyConfig: const ScribeProxyConfig(
          proxyUrl: 'https://scribe-proxy.example.test/transcribe',
        ),
      );
      final vtt = await configured.generate(
        'vid_configured',
        languageCode: 'es',
      );
      expect(vtt, contains('Configurado.'));
      expect(resolverCalls, 1);
      expect(transport.requests, hasLength(1));
    });

    test('does not retry non-retryable failures', () async {
      final nonRetryable = [
        const AutoTranscriptException(
          AutoTranscriptErrorKind.capReached,
          'cap reached',
          spentUsd: 5.0,
          capUsd: 5.0,
        ),
        const AutoTranscriptException(
          AutoTranscriptErrorKind.unauthorized,
          'bad origin',
        ),
        const AutoTranscriptException(
          AutoTranscriptErrorKind.failed,
          'bad request',
        ),
        const AutoTranscriptException(
          AutoTranscriptErrorKind.invalidAudioSource,
          'bad audio',
        ),
      ];

      final provider = makeProvider(maxRetries: 2);
      for (var i = 0; i < nonRetryable.length; i++) {
        transport.requests.clear();
        delays.clear();
        transport.outcomes.add(nonRetryable[i]);
        await expectLater(
          () => provider.generate('v_$i', languageCode: 'es'),
          throwsA(
            isA<AutoTranscriptException>().having(
              (e) => e.kind,
              'kind',
              nonRetryable[i].kind,
            ),
          ),
        );
        expect(transport.requests, hasLength(1));
        expect(delays, isEmpty);
      }

      // Cap metadata preserved.
      transport.outcomes.add(nonRetryable.first);
      try {
        await provider.generate('v_cap');
        fail('expected capReached');
      } on AutoTranscriptException catch (e) {
        expect(e.spentUsd, 5.0);
        expect(e.capUsd, 5.0);
      }

      // Cancelled resolver throws cancelled with 0 transport calls.
      transport.requests.clear();
      final cancelProvider = makeProvider(resolver: (_) async => null);
      await expectLater(
        () => cancelProvider.generate('v_cancel'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.cancelled,
          ),
        ),
      );
      expect(transport.requests, isEmpty);

      // Empty transcript response throws emptyTranscript with no retry or save.
      transport.outcomes.add(const ScribeTranscriptResponse());
      await expectLater(
        () => provider.generate('v_empty'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.emptyTranscript,
          ),
        ),
      );
      expect(transport.requests, hasLength(1));
      expect(store.read('v_empty'), isNull);
    });

    test(
      'disabled kill switch throws disabled with 0 resolver or transport calls',
      () async {
        final provider = makeProvider(enabled: false);
        await expectLater(
          () => provider.generate('vid1', languageCode: 'es'),
          throwsA(
            isA<AutoTranscriptException>().having(
              (e) => e.kind,
              'kind',
              AutoTranscriptErrorKind.disabled,
            ),
          ),
        );
        expect(resolverCalls, 0);
        expect(transport.requests, isEmpty);
      },
    );

    test('feeds generated WebVTT directly into TranscriptScorer.scoreSubtitles for Spanish and Arabic', () async {
      // Spanish: "La casa es grande. El perro corre." -> 7 words; 5 known, perro seen, grande & corre new (2 i+1 sentences? Wait: "La casa es grande" has 1 new (grande); "El perro corre" has 2 new (el, corre)).
      transport.outcomes.add(
        const ScribeTranscriptResponse(
          words: [
            ScribeWord(text: 'La', startSeconds: 0, endSeconds: 0.2),
            ScribeWord(
              text: ' ',
              startSeconds: 0.2,
              endSeconds: 0.2,
              type: 'spacing',
            ),
            ScribeWord(text: 'casa', startSeconds: 0.2, endSeconds: 0.4),
            ScribeWord(
              text: ' ',
              startSeconds: 0.4,
              endSeconds: 0.4,
              type: 'spacing',
            ),
            ScribeWord(text: 'es', startSeconds: 0.4, endSeconds: 0.6),
            ScribeWord(
              text: ' ',
              startSeconds: 0.6,
              endSeconds: 0.6,
              type: 'spacing',
            ),
            ScribeWord(text: 'grande.', startSeconds: 0.6, endSeconds: 0.9),
            ScribeWord(
              text: ' ',
              startSeconds: 0.9,
              endSeconds: 1.0,
              type: 'spacing',
            ),
            ScribeWord(text: 'El', startSeconds: 1.0, endSeconds: 1.2),
            ScribeWord(
              text: ' ',
              startSeconds: 1.2,
              endSeconds: 1.2,
              type: 'spacing',
            ),
            ScribeWord(text: 'perro', startSeconds: 1.2, endSeconds: 1.5),
            ScribeWord(
              text: ' ',
              startSeconds: 1.5,
              endSeconds: 1.5,
              type: 'spacing',
            ),
            ScribeWord(text: 'corre.', startSeconds: 1.5, endSeconds: 1.8),
          ],
        ),
      );
      final esProvider = makeProvider();
      final esVtt = await esProvider.generate('vid_es', languageCode: 'es');
      final esScorer = TranscriptScorer(
        normalize: Language.spanish.normalize,
        knownWords: const ['la', 'casa', 'es'],
        seenWords: const ['perro'],
      );
      final esScore = esScorer.scoreSubtitles(esVtt);
      expect(esScore.totalTokens, 7);
      expect(esScore.knownTokens, 3);
      expect(esScore.knownPercent, closeTo(3 * 100 / 7, 1e-9));
      expect(esScore.iPlusOneSentences, 1);

      // Arabic: "أين بيت كبير؟ هذا بيت." -> 5 words; أين + بيت + هذا known (4/5 = 80%), كبير new (1 i+1 sentence).
      transport.outcomes.add(
        const ScribeTranscriptResponse(
          segments: [
            ScribeSegment(
              text: 'أين بيت كبير؟ هذا بيت.',
              startSeconds: 0.0,
              endSeconds: 2.0,
            ),
          ],
        ),
      );
      final arVtt = await esProvider.generate('vid_ar', languageCode: 'ar');
      final arScorer = TranscriptScorer(
        normalize: arabicTestLanguage.normalize,
        knownWords: const ['أين', 'بيت', 'هذا'],
      );
      final arScore = arScorer.scoreSubtitles(arVtt);
      expect(arScore.totalTokens, 5);
      expect(arScore.knownTokens, 4);
      expect(arScore.knownPercent, 80);
      expect(arScore.iPlusOneSentences, 1);
    });
  });
}

class _ConcurrentSavingTransport implements ScribeTranscriptTransport {
  _ConcurrentSavingTransport(this.store, this.videoId, this.learnerTrack);

  final TranscriptStore store;
  final String videoId;
  final String learnerTrack;

  @override
  Future<ScribeTranscriptResponse> transcribe(
    ScribeTranscribeRequest request,
  ) async {
    await store.save(videoId, learnerTrack);
    return const ScribeTranscriptResponse(
      segments: [
        ScribeSegment(text: 'Generated.', startSeconds: 0, endSeconds: 1),
      ],
    );
  }
}
