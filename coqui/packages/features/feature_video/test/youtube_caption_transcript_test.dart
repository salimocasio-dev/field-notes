import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/transcripts/youtube_caption_transcript.dart';
import 'package:flutter_test/flutter_test.dart';

const _hasPersonalDefine = bool.hasEnvironment('COQUI_PERSONAL_TRANSCRIPTS');
const _vid = 'LtCorVH5ukU';
const _proxy = 'https://captions.example.test/v1/captions';
const _sampleVtt =
    'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nHola amigos\n\n'
    '00:00:04.000 --> 00:00:06.000\n¿Cómo están?\n';

FetchedWebPage _page(Uri url, String body, {String contentType = 'text/vtt'}) =>
    FetchedWebPage(
      url: url,
      contentType: contentType,
      bytes: Uint8List.fromList(utf8.encode(body)),
    );

void main() {
  group('CaptionProxyConfig', () {
    test('empty default is not configured', () {
      const config = CaptionProxyConfig(proxyUrl: '');
      expect(config.isConfigured, isFalse);
      expect(
        () => config.buildRequestUri(_vid),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.unconfigured,
          ),
        ),
      );
    });

    test('allows https and localhost http, rejects plain remote http', () {
      expect(const CaptionProxyConfig(proxyUrl: _proxy).isConfigured, isTrue);
      expect(
        const CaptionProxyConfig(proxyUrl: 'http://localhost:8787')
            .isConfigured,
        isTrue,
      );
      expect(
        const CaptionProxyConfig(proxyUrl: 'http://127.0.0.1:8787')
            .isConfigured,
        isTrue,
      );
      expect(
        const CaptionProxyConfig(proxyUrl: 'http://captions.example.test')
            .isConfigured,
        isFalse,
      );
    });

    test('buildRequestUri preserves base query params and adds v and lang', () {
      const config = CaptionProxyConfig(
        proxyUrl: 'https://captions.example.test/captions?mode=clean',
      );
      final uri = config.buildRequestUri(_vid, languageCode: 'es');
      expect(uri.scheme, 'https');
      expect(uri.host, 'captions.example.test');
      expect(uri.path, '/captions');
      expect(uri.queryParameters, {'mode': 'clean', 'v': _vid, 'lang': 'es'});
    });
  });

  group('youtubeJson3ToWebVtt', () {
    test('converts events, decodes entities, drops stage cues, and clamps overlaps', () {
      final rawJson = jsonEncode({
        'events': [
          {
            'tStartMs': 500,
            'dDurationMs': 2000,
            'segs': [
              {'utf8': '[Música]'},
            ],
          },
          {
            'tStartMs': 1000,
            'dDurationMs': 5000,
            'segs': [
              {'utf8': '¿Te gusta '},
              {'utf8': '&quot;casa&quot; &amp; café?'},
            ],
          },
          {
            'tStartMs': 3500,
            'dDurationMs': 2000,
            'segs': [
              {'utf8': 'Sí --> claro\n'},
            ],
          },
          {
            'tStartMs': 5600,
            'dDurationMs': 1000,
            'segs': [
              {'utf8': 'Sí --> claro'},
            ],
          },
        ],
      });

      final vtt = youtubeJson3ToWebVtt(rawJson);
      expect(vtt, startsWith('WEBVTT\n\n'));
      final cues = parseSubtitles(vtt);
      expect(cues, hasLength(2));
      expect(cues[0].start, const Duration(milliseconds: 1000));
      expect(cues[0].end, const Duration(milliseconds: 3500));
      expect(cues[0].text, '¿Te gusta "casa" & café?');
      expect(cues[1].start, const Duration(milliseconds: 3500));
      expect(cues[1].end, const Duration(milliseconds: 6600));
      expect(cues[1].text, 'Sí -> claro');
    });

    test('returns empty string for malformed or empty JSON', () {
      expect(youtubeJson3ToWebVtt('not json'), isEmpty);
      expect(youtubeJson3ToWebVtt('{}'), isEmpty);
      expect(youtubeJson3ToWebVtt('{"events": []}'), isEmpty);
    });
  });

  group('YouTubeCaptionTranscriptProvider', () {
    late FakeKeyValueStore kv;
    late TranscriptStore store;

    setUp(() {
      kv = FakeKeyValueStore();
      store = TranscriptStore(kv);
    });

    test(
      'fetches WebVTT from proxy, passes language, and caches in store',
      () async {
        final seen = <Uri>[];
        final fetcher = FakeWebPageFetcher(
          handler: (url) async {
            seen.add(url);
            return _page(url, _sampleVtt);
          },
        );
        final provider = YouTubeCaptionTranscriptProvider(
          fetcher: fetcher,
          store: store,
          config: const CaptionProxyConfig(proxyUrl: _proxy),
          personalUseTranscripts: true,
          wait: (_) async {},
        );

        final first = await provider.generate(_vid, languageCode: 'es');
        expect(parseSubtitles(first), hasLength(2));
        expect(seen, hasLength(1));
        expect(seen.single.queryParameters['v'], _vid);
        expect(seen.single.queryParameters['lang'], 'es');
        expect(store.read(_vid), first);

        // Second call uses cache with zero extra network calls.
        final second = await provider.generate(_vid, languageCode: 'es');
        expect(second, first);
        expect(seen, hasLength(1));
      },
    );

    test('accepts json3 proxy responses and saves converted WebVTT', () async {
      final json3 = jsonEncode({
        'events': [
          {
            'tStartMs': 1000,
            'dDurationMs': 2000,
            'segs': [
              {'utf8': 'Hola Puerto Rico'},
            ],
          },
        ],
      });
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(
          handler: (url) async =>
              _page(url, json3, contentType: 'application/json'),
        ),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        personalUseTranscripts: true,
        wait: (_) async {},
      );

      final vtt = await provider.generate(_vid, languageCode: 'es');
      expect(vtt, startsWith('WEBVTT\n\n'));
      expect(parseSubtitles(vtt).single.text, 'Hola Puerto Rico');
      expect(store.read(_vid), vtt);
    });

    test('respects kill switch enabled: false', () async {
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        enabled: false,
        personalUseTranscripts: true,
      );
      await expectLater(
        provider.generate(_vid),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.disabled,
          ),
        ),
      );
    });

    test(
      'personalUseTranscripts: false disables fetching with zero fetcher calls',
      () async {
        var calls = 0;
        final provider = YouTubeCaptionTranscriptProvider(
          fetcher: FakeWebPageFetcher(
            handler: (url) async {
              calls++;
              return _page(url, _sampleVtt);
            },
          ),
          store: store,
          config: const CaptionProxyConfig(proxyUrl: _proxy),
          enabled: true,
          personalUseTranscripts: false,
        );
        await expectLater(
          provider.generate(_vid, languageCode: 'es'),
          throwsA(
            isA<AutoTranscriptException>().having(
              (e) => e.kind,
              'kind',
              AutoTranscriptErrorKind.disabled,
            ),
          ),
        );
        expect(calls, 0);
      },
    );

    test(
      'default personalUseTranscripts follows kPersonalUseTranscripts',
      () async {
        if (!_hasPersonalDefine) {
          expect(kPersonalUseTranscripts, isFalse);
        }
        var calls = 0;
        final provider = YouTubeCaptionTranscriptProvider(
          fetcher: FakeWebPageFetcher(
            handler: (url) async {
              calls++;
              return _page(url, _sampleVtt);
            },
          ),
          store: store,
          config: const CaptionProxyConfig(proxyUrl: _proxy),
          wait: (_) async {},
        );
        if (kPersonalUseTranscripts) {
          final vtt = await provider.generate(_vid, languageCode: 'es');
          expect(parseSubtitles(vtt), hasLength(2));
          expect(calls, 1);
        } else {
          await expectLater(
            provider.generate(_vid, languageCode: 'es'),
            throwsA(
              isA<AutoTranscriptException>().having(
                (e) => e.kind,
                'kind',
                AutoTranscriptErrorKind.disabled,
              ),
            ),
          );
          expect(calls, 0);
        }
      },
    );

    test('rejects invalid video ids without calling fetcher', () async {
      var calls = 0;
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(
          handler: (url) async {
            calls++;
            return _page(url, _sampleVtt);
          },
        ),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        personalUseTranscripts: true,
      );
      await expectLater(
        provider.generate('not-a-valid-id!'),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.failed,
          ),
        ),
      );
      expect(calls, 0);
    });

    test(
      'maps WebPageBlockedException to unauthorized without retry',
      () async {
        var calls = 0;
        final provider = YouTubeCaptionTranscriptProvider(
          fetcher: FakeWebPageFetcher(
            handler: (_) async {
              calls++;
              throw const WebPageBlockedException();
            },
          ),
          store: store,
          config: const CaptionProxyConfig(proxyUrl: _proxy),
          personalUseTranscripts: true,
          maxRetries: 2,
          wait: (_) async {},
        );
        await expectLater(
          provider.generate(_vid),
          throwsA(
            isA<AutoTranscriptException>().having(
              (e) => e.kind,
              'kind',
              AutoTranscriptErrorKind.unauthorized,
            ),
          ),
        );
        expect(calls, 1);
      },
    );

    test('retries transient errors and succeeds on next attempt', () async {
      var calls = 0;
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(
          handler: (url) async {
            calls++;
            if (calls == 1) throw StateError('HTTP 503');
            return _page(url, _sampleVtt);
          },
        ),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        personalUseTranscripts: true,
        maxRetries: 1,
        wait: (_) async {},
      );

      final vtt = await provider.generate(_vid);
      expect(calls, 2);
      expect(parseSubtitles(vtt), hasLength(2));
    });

    test('throws emptyTranscript when response has no cues', () async {
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(
          handler: (url) async => _page(url, 'just plain text'),
        ),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        personalUseTranscripts: true,
        wait: (_) async {},
      );

      await expectLater(
        provider.generate(_vid),
        throwsA(
          isA<AutoTranscriptException>().having(
            (e) => e.kind,
            'kind',
            AutoTranscriptErrorKind.emptyTranscript,
          ),
        ),
      );
      expect(store.read(_vid), isNull);
    });

    test('preserves a concurrently saved learner track', () async {
      const learnerSrt = '1\n00:00:00,000 --> 00:00:02,000\nMi subtítulo\n';
      final provider = YouTubeCaptionTranscriptProvider(
        fetcher: FakeWebPageFetcher(
          handler: (url) async {
            await store.save(_vid, learnerSrt);
            return _page(url, _sampleVtt);
          },
        ),
        store: store,
        config: const CaptionProxyConfig(proxyUrl: _proxy),
        personalUseTranscripts: true,
        wait: (_) async {},
      );

      final result = await provider.generate(_vid);
      expect(result, learnerSrt);
      expect(store.read(_vid), learnerSrt);
    });
  });
}
