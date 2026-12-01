@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/io/io_web_page_fetcher.dart';
import 'package:coqui_platform/src/web_page/web_page_limits.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = [value.toString()];
  }

  @override
  String? value(String name) {
    final list = _values[name.toLowerCase()];
    if (list == null || list.isEmpty) return null;
    return list.first;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStreamingResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeStreamingResponse(this._stream);

  final Stream<List<int>> _stream;
  final HttpHeaders _headers = _FakeHttpHeaders()
    ..set(HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8');

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => -1;

  @override
  HttpHeaders get headers => _headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this._response);

  final HttpClientResponse _response;

  @override
  bool followRedirects = true;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._response, {required this.onClose});

  final HttpClientResponse _response;
  final void Function({required bool force}) onClose;

  @override
  String? userAgent;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(_response);

  @override
  void close({bool force = false}) => onClose(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('IoWebPageFetcher', () {
    test('createWebPageFetcher returns IoWebPageFetcher with defaults', () {
      final fetcher = createWebPageFetcher();
      expect(fetcher, isA<IoWebPageFetcher>());
      final io = fetcher as IoWebPageFetcher;
      expect(io.maxBytes, 20 * 1024 * 1024);
      expect(io.maxBytes, defaultWebPageMaxBytes);
      expect(io.timeout, const Duration(seconds: 20));
      expect(io.maxRedirects, 5);
      expect(io.userAgent, 'Coqui/1.0');
    });

    test('constructor validates arguments', () {
      expect(() => IoWebPageFetcher(maxBytes: -1), throwsArgumentError);
      expect(() => IoWebPageFetcher(maxRedirects: -1), throwsArgumentError);
      expect(
        () => IoWebPageFetcher(timeout: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => IoWebPageFetcher(timeout: const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });

    test('rejects non-http/https URLs with ArgumentError', () async {
      final fetcher = IoWebPageFetcher();
      await expectLater(
        fetcher.fetch(Uri.parse('file:///etc/hosts')),
        throwsArgumentError,
      );
      await expectLater(
        fetcher.fetch(Uri.parse('ftp://example.com/a')),
        throwsArgumentError,
      );
      await expectLater(
        fetcher.fetch(Uri.parse('https:///no-host')),
        throwsArgumentError,
      );
    });

    group('with loopback HttpServer', () {
      late HttpServer server;
      late Uri baseUri;
      late StreamController<void> stallGate;

      setUp(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        baseUri = Uri.parse('http://127.0.0.1:${server.port}');
        stallGate = StreamController<void>.broadcast();
      });

      tearDown(() async {
        if (!stallGate.isClosed) {
          await stallGate.close();
        }
        await server.close(force: true);
      });

      test(
        'basic GET verifies method, User-Agent, bytes, and Content-Type',
        () async {
          String? seenMethod;
          String? seenUserAgent;
          final payload = utf8.encode('<html>Hola mundo</html>');

          server.listen((req) async {
            if (req.uri.path == '/page') {
              seenMethod = req.method;
              seenUserAgent = req.headers.value(HttpHeaders.userAgentHeader);
              req.response.statusCode = HttpStatus.ok;
              req.response.headers.set(
                HttpHeaders.contentTypeHeader,
                'text/html; charset=utf-8',
              );
              req.response.add(payload);
              await req.response.close();
            } else if (req.uri.path == '/no-ctype') {
              req.response.statusCode = HttpStatus.ok;
              req.response.headers.contentType = null;
              req.response.add(const [1, 2, 3]);
              await req.response.close();
            }
          });

          final fetcher = IoWebPageFetcher();
          final page = await fetcher.fetch(baseUri.resolve('/page'));
          expect(seenMethod, 'GET');
          expect(seenUserAgent, 'Coqui/1.0');
          expect(page.url, baseUri.resolve('/page'));
          expect(page.contentType, 'text/html; charset=utf-8');
          expect(page.bytes, payload);

          final noCtype = await fetcher.fetch(baseUri.resolve('/no-ctype'));
          expect(noCtype.contentType, isNull);
          expect(noCtype.bytes, Uint8List.fromList([1, 2, 3]));
        },
      );

      test('follows up to 5 redirects and rejects 6th redirect', () async {
        const codes = [301, 302, 303, 307, 308];
        server.listen((req) async {
          final path = req.uri.path;
          if (path.startsWith('/hop/')) {
            final n = int.parse(path.substring('/hop/'.length));
            if (n < 5) {
              req.response.statusCode = codes[n];
              final nextLoc = n.isEven
                  ? '/hop/${n + 1}'
                  : baseUri.resolve('/hop/${n + 1}').toString();
              req.response.headers.set(HttpHeaders.locationHeader, nextLoc);
              await req.response.close();
              return;
            }
            req.response.statusCode = HttpStatus.ok;
            req.response.headers.set(
              HttpHeaders.contentTypeHeader,
              'text/plain',
            );
            req.response.add(utf8.encode('arrived'));
            await req.response.close();
            return;
          }
          if (path.startsWith('/too-many/')) {
            final n = int.parse(path.substring('/too-many/'.length));
            req.response.statusCode = 302;
            req.response.headers.set(
              HttpHeaders.locationHeader,
              '/too-many/${n + 1}',
            );
            await req.response.close();
            return;
          }
          if (path == '/bad-scheme') {
            req.response.statusCode = 302;
            req.response.headers.set(
              HttpHeaders.locationHeader,
              'file:///etc/passwd',
            );
            await req.response.close();
            return;
          }
          if (path == '/missing-location') {
            req.response.statusCode = 302;
            await req.response.close();
          }
        });

        final fetcher = IoWebPageFetcher();
        final ok = await fetcher.fetch(baseUri.resolve('/hop/0'));
        expect(ok.url, baseUri.resolve('/hop/5'));
        expect(ok.contentType, 'text/plain');
        expect(utf8.decode(ok.bytes), 'arrived');

        await expectLater(
          fetcher.fetch(baseUri.resolve('/too-many/0')),
          throwsA(isA<HttpException>()),
        );
        await expectLater(
          fetcher.fetch(baseUri.resolve('/bad-scheme')),
          throwsArgumentError,
        );
        await expectLater(
          fetcher.fetch(baseUri.resolve('/missing-location')),
          throwsA(isA<HttpException>()),
        );
      });

      test(
        'throws HttpException on malformed redirect Location header',
        () async {
          server.listen((req) async {
            req.response.statusCode = HttpStatus.found;
            req.response.headers.set(HttpHeaders.locationHeader, 'http://[::1');
            await req.response.close();
          });

          final fetcher = IoWebPageFetcher();
          await expectLater(
            fetcher.fetch(baseUri.resolve('/malformed-location')),
            throwsA(isA<HttpException>()),
          );
        },
      );

      test('throws HttpException on 404 and 500', () async {
        server.listen((req) async {
          req.response.statusCode = req.uri.path == '/404' ? 404 : 500;
          req.response.add(utf8.encode('err'));
          await req.response.close();
        });

        final fetcher = IoWebPageFetcher();
        await expectLater(
          fetcher.fetch(baseUri.resolve('/404')),
          throwsA(isA<HttpException>()),
        );
        await expectLater(
          fetcher.fetch(baseUri.resolve('/500')),
          throwsA(isA<HttpException>()),
        );
      });

      test(
        'times out on stalled headers and stalled mid-body stream',
        () async {
          server.listen((req) async {
            if (req.uri.path == '/stall-headers') {
              await stallGate.stream.first.catchError((Object _) {});
              await req.response.close();
            } else if (req.uri.path == '/stall-body') {
              req.response.statusCode = HttpStatus.ok;
              req.response.bufferOutput = false;
              req.response.add(const [1, 2, 3]);
              await req.response.flush();
              await stallGate.stream.first.catchError((Object _) {});
              await req.response.close();
            }
          });

          final fetcher = IoWebPageFetcher(
            timeout: const Duration(milliseconds: 150),
          );
          await expectLater(
            fetcher.fetch(baseUri.resolve('/stall-headers')),
            throwsA(isA<TimeoutException>()),
          );
          await expectLater(
            fetcher.fetch(baseUri.resolve('/stall-body')),
            throwsA(isA<TimeoutException>()),
          );
        },
      );

      test(
        'enforces maxBytes on exact, declared, and chunked responses',
        () async {
          server.listen((req) async {
            if (req.uri.path == '/exact') {
              req.response.statusCode = HttpStatus.ok;
              req.response.contentLength = 10;
              req.response.add(Uint8List(10));
              await req.response.close();
            } else if (req.uri.path == '/over-one') {
              req.response.statusCode = HttpStatus.ok;
              req.response.contentLength = -1;
              req.response.add(Uint8List(11));
              await req.response.close();
            } else if (req.uri.path == '/declared-too-big') {
              req.response.statusCode = HttpStatus.ok;
              req.response.contentLength = 1000;
              req.response.add(Uint8List(1000));
              await req.response.close();
            } else if (req.uri.path == '/chunked-overflow') {
              req.response.statusCode = HttpStatus.ok;
              req.response.contentLength = -1;
              req.response.bufferOutput = false;
              req.response.add(Uint8List(6));
              await req.response.flush();
              req.response.add(Uint8List(6));
              await req.response.close();
            }
          });

          final fetcher = IoWebPageFetcher(maxBytes: 10);
          final exact = await fetcher.fetch(baseUri.resolve('/exact'));
          expect(exact.bytes.length, 10);

          await expectLater(
            fetcher.fetch(baseUri.resolve('/over-one')),
            throwsA(isA<HttpException>()),
          );
          await expectLater(
            fetcher.fetch(baseUri.resolve('/declared-too-big')),
            throwsA(isA<HttpException>()),
          );
          await expectLater(
            fetcher.fetch(baseUri.resolve('/chunked-overflow')),
            throwsA(isA<HttpException>()),
          );
        },
      );
    });

    test(
      'deterministic streaming cap aborts on chunk 3 without pulling 4..50',
      () async {
        var chunksGenerated = 0;
        var streamCancelled = false;
        bool? closedWithForce;

        Stream<List<int>> chunkStream() async* {
          try {
            for (var i = 1; i <= 50; i++) {
              chunksGenerated++;
              yield Uint8List(100);
            }
          } finally {
            streamCancelled = true;
          }
        }

        final fakeResponse = _FakeStreamingResponse(chunkStream());
        final fetcher = IoWebPageFetcher(
          maxBytes: 250,
          clientFactory: () => _FakeHttpClient(
            fakeResponse,
            onClose: ({required force}) => closedWithForce = force,
          ),
        );

        await expectLater(
          fetcher.fetch(Uri.parse('https://example.com/big')),
          throwsA(isA<HttpException>()),
        );
        await Future<void>.delayed(Duration.zero);
        expect(chunksGenerated, 3);
        expect(streamCancelled, isTrue);
        expect(closedWithForce, isTrue);
      },
    );
  });
}
