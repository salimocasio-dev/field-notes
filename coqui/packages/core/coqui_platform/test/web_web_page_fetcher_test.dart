@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/web/web_web_page_fetcher.dart';
import 'package:coqui_platform/src/web_page/web_page_limits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void _defineProperty(JSObject target, String name, JSAny? value) {
  final objectCtor = globalContext.getProperty<JSObject>('Object'.toJS);
  final descriptor = JSObject()
    ..setProperty('value'.toJS, value)
    ..setProperty('configurable'.toJS, true.toJS);
  objectCtor.callMethod<JSAny?>(
    'defineProperty'.toJS,
    target,
    name.toJS,
    descriptor,
  );
}

JSPromise<web.Response> _resolvedPromise(web.Response response) {
  final promiseCtor = globalContext.getProperty<JSObject>('Promise'.toJS);
  return promiseCtor.callMethod<JSPromise<web.Response>>(
    'resolve'.toJS,
    response,
  );
}

JSPromise<web.Response> _rejectedPromise(JSAny error) {
  final promiseCtor = globalContext.getProperty<JSObject>('Promise'.toJS);
  return promiseCtor.callMethod<JSPromise<web.Response>>('reject'.toJS, error);
}

JSPromise<web.Response> _neverSettlingPromise() {
  final promiseCtor = globalContext.getProperty<JSFunction>('Promise'.toJS);
  return promiseCtor.callAsConstructor<JSPromise<web.Response>>(
    ((JSFunction _, JSFunction _) {}).toJS,
  );
}

JSObject _newJsError(String ctorName, String message) {
  final ctor = globalContext.getProperty<JSFunction>(ctorName.toJS);
  return ctor.callAsConstructor<JSObject>(message.toJS);
}

web.Response _makeResponse({
  Uint8List? body,
  int status = 200,
  Map<String, String> headers = const {},
  String? url,
  String? type,
}) {
  final jsHeaders = web.Headers();
  for (final entry in headers.entries) {
    jsHeaders.set(entry.key, entry.value);
  }
  final init = web.ResponseInit(status: status, headers: jsHeaders);
  final response = body == null
      ? web.Response(null, init)
      : web.Response(body.toJS, init);
  if (url != null) {
    _defineProperty(response as JSObject, 'url', url.toJS);
  }
  if (type != null) {
    _defineProperty(response as JSObject, 'type', type.toJS);
  }
  return response;
}

web.ReadableStream _makeStream({
  required JSAny? Function(JSObject controller) pull,
  void Function(JSAny? reason)? cancel,
  int? highWaterMark,
}) {
  final source = JSObject()..setProperty('pull'.toJS, pull.toJS);
  if (cancel != null) {
    source.setProperty('cancel'.toJS, cancel.toJS);
  }
  final ctor = globalContext.getProperty<JSFunction>('ReadableStream'.toJS);
  if (highWaterMark != null) {
    final strategy = JSObject()
      ..setProperty('highWaterMark'.toJS, highWaterMark.toJS);
    return ctor.callAsConstructor<web.ReadableStream>(source, strategy);
  }
  return ctor.callAsConstructor<web.ReadableStream>(source);
}

void main() {
  group('WebWebPageFetcher', () {
    test('createWebPageFetcher returns WebWebPageFetcher with defaults', () {
      final fetcher = createWebPageFetcher();
      expect(fetcher, isA<WebWebPageFetcher>());
      final webFetcher = fetcher as WebWebPageFetcher;
      expect(webFetcher.maxBytes, 20 * 1024 * 1024);
      expect(webFetcher.maxBytes, defaultWebPageMaxBytes);
      expect(webFetcher.timeout, const Duration(seconds: 20));
    });

    test(
      'validates constructor arguments and URLs without calling fetch',
      () async {
        expect(() => WebWebPageFetcher(maxBytes: -1), throwsArgumentError);
        expect(
          () => WebWebPageFetcher(timeout: Duration.zero),
          throwsArgumentError,
        );

        var called = false;
        final fetcher = WebWebPageFetcher(
          fetch: (_, _) {
            called = true;
            return _neverSettlingPromise();
          },
        );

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
        expect(called, isFalse);
      },
    );

    test('basic GET checks RequestInit, bytes, contentType, and URL fallback/redirect', () async {
      String? capturedUrl;
      web.RequestInit? capturedInit;
      final payload = Uint8List.fromList(utf8.encode('<h1>Hola</h1>'));

      final fetcher = WebWebPageFetcher(
        fetch: (url, init) {
          capturedUrl = url;
          capturedInit = init;
          return _resolvedPromise(
            _makeResponse(
              body: payload,
              headers: {'content-type': 'text/html; charset=utf-8'},
            ),
          );
        },
      );

      final reqUrl = Uri.parse('https://example.com/start');
      final page = await fetcher.fetch(reqUrl);
      expect(capturedUrl, 'https://example.com/start');
      expect(capturedInit!.method, 'GET');
      expect(capturedInit!.mode, 'cors');
      expect(capturedInit!.redirect, 'follow');
      expect(page.url, reqUrl);
      expect(page.contentType, 'text/html; charset=utf-8');
      expect(page.bytes, payload);

      final redirectedFetcher = WebWebPageFetcher(
        fetch: (_, _) => _resolvedPromise(
          _makeResponse(
            body: Uint8List.fromList([7, 8]),
            url: 'https://example.com/final',
          ),
        ),
      );
      final redirected = await redirectedFetcher.fetch(reqUrl);
      expect(redirected.url, Uri.parse('https://example.com/final'));
      expect(redirected.contentType, isNull);
      expect(redirected.bytes, Uint8List.fromList([7, 8]));
    });

    test(
      'empty/null body (204 No Content) returns empty Uint8List(0)',
      () async {
        final fetcher = WebWebPageFetcher(
          fetch: (_, _) => _resolvedPromise(_makeResponse(status: 204)),
        );
        final page = await fetcher.fetch(
          Uri.parse('https://example.com/empty'),
        );
        expect(page.bytes, isEmpty);
        expect(page.contentType, isNull);
      },
    );

    test(
      'HTTP 404 and 500 throw StateError and cancel body without reading',
      () async {
        for (final status in [404, 500]) {
          var pulls = 0;
          var cancelled = false;
          final stream = _makeStream(
            pull: (controller) {
              pulls++;
              controller.callMethod<JSAny?>(
                'enqueue'.toJS,
                Uint8List.fromList([1, 2, 3]).toJS,
              );
              return null;
            },
            cancel: (_) => cancelled = true,
            highWaterMark: 0,
          );
          final response = web.Response(
            stream,
            web.ResponseInit(status: status),
          );
          late web.AbortSignal signal;
          final fetcher = WebWebPageFetcher(
            fetch: (_, init) {
              signal = init.signal!;
              return _resolvedPromise(response);
            },
          );

          await expectLater(
            fetcher.fetch(Uri.parse('https://example.com/err')),
            throwsA(
              isA<StateError>().having(
                (e) => e is WebPageBlockedException,
                'is WebPageBlockedException',
                isFalse,
              ),
            ),
          );
          expect(pulls, 0);
          expect(cancelled, isTrue);
          expect(signal.aborted, isTrue);
        }
      },
    );

    test('maps TypeError and opaque responses to WebPageBlockedException; non-TypeError to StateError', () async {
      final corsBlocked = WebWebPageFetcher(
        fetch: (_, _) =>
            _rejectedPromise(_newJsError('TypeError', 'Failed to fetch')),
      );
      await expectLater(
        corsBlocked.fetch(Uri.parse('https://example.com/cors')),
        throwsA(isA<WebPageBlockedException>()),
      );

      final otherError = WebWebPageFetcher(
        fetch: (_, _) => _rejectedPromise(_newJsError('Error', 'boom')),
      );
      await expectLater(
        otherError.fetch(Uri.parse('https://example.com/boom')),
        throwsA(
          isA<StateError>().having(
            (e) => e is WebPageBlockedException,
            'is WebPageBlockedException',
            isFalse,
          ),
        ),
      );

      final opaqueFetcher = WebWebPageFetcher(
        fetch: (_, _) => _resolvedPromise(_makeResponse(type: 'opaque')),
      );
      await expectLater(
        opaqueFetcher.fetch(Uri.parse('https://example.com/opaque')),
        throwsA(isA<WebPageBlockedException>()),
      );
    });

    test(
      'times out on stalled fetch and stalled ReadableStream, aborting signal',
      () async {
        late web.AbortSignal stalledFetchSignal;
        final stalledFetch = WebWebPageFetcher(
          timeout: const Duration(milliseconds: 80),
          fetch: (_, init) {
            stalledFetchSignal = init.signal!;
            return _neverSettlingPromise();
          },
        );
        await expectLater(
          stalledFetch.fetch(Uri.parse('https://example.com/stall-fetch')),
          throwsA(
            isA<TimeoutException>().having(
              (e) => e is WebPageBlockedException,
              'is WebPageBlockedException',
              isFalse,
            ),
          ),
        );
        expect(stalledFetchSignal.aborted, isTrue);

        var streamCancelled = false;
        var pullCount = 0;
        final promiseCtor = globalContext.getProperty<JSFunction>(
          'Promise'.toJS,
        );
        final stalledStream = _makeStream(
          pull: (controller) {
            pullCount++;
            if (pullCount == 1) {
              controller.callMethod<JSAny?>(
                'enqueue'.toJS,
                Uint8List.fromList([1, 2]).toJS,
              );
              return null;
            }
            return promiseCtor.callAsConstructor<JSPromise<JSAny?>>(
              ((JSFunction _, JSFunction _) {}).toJS,
            );
          },
          cancel: (_) => streamCancelled = true,
          highWaterMark: 0,
        );
        late web.AbortSignal stalledStreamSignal;
        final stalledBody = WebWebPageFetcher(
          timeout: const Duration(milliseconds: 80),
          fetch: (_, init) {
            stalledStreamSignal = init.signal!;
            return _resolvedPromise(
              web.Response(stalledStream, web.ResponseInit(status: 200)),
            );
          },
        );
        await expectLater(
          stalledBody.fetch(Uri.parse('https://example.com/stall-body')),
          throwsA(isA<TimeoutException>()),
        );
        expect(stalledStreamSignal.aborted, isTrue);
        expect(streamCancelled, isTrue);
      },
    );

    test('enforces maxBytes on exact, maxBytes+1, declared Content-Length, and multi-chunk stream', () async {
      final fetcher = WebWebPageFetcher(maxBytes: 10);

      final exact = WebWebPageFetcher(
        maxBytes: 10,
        fetch: (_, _) => _resolvedPromise(_makeResponse(body: Uint8List(10))),
      );
      expect(
        (await exact.fetch(Uri.parse('https://example.com/exact')))
            .bytes
            .length,
        10,
      );

      final overOne = WebWebPageFetcher(
        maxBytes: 10,
        fetch: (_, _) => _resolvedPromise(_makeResponse(body: Uint8List(11))),
      );
      await expectLater(
        overOne.fetch(Uri.parse('https://example.com/over-one')),
        throwsA(isA<StateError>()),
      );

      var declaredPulls = 0;
      var declaredCancelled = false;
      final declaredStream = _makeStream(
        pull: (controller) {
          declaredPulls++;
          controller.callMethod<JSAny?>('enqueue'.toJS, Uint8List(100).toJS);
          return null;
        },
        cancel: (_) => declaredCancelled = true,
        highWaterMark: 0,
      );
      final declaredHeaders = web.Headers()..set('content-length', '999');
      late web.AbortSignal declaredSignal;
      final declaredTooBig = WebWebPageFetcher(
        maxBytes: 10,
        fetch: (_, init) {
          declaredSignal = init.signal!;
          return _resolvedPromise(
            web.Response(
              declaredStream,
              web.ResponseInit(status: 200, headers: declaredHeaders),
            ),
          );
        },
      );
      await expectLater(
        declaredTooBig.fetch(Uri.parse('https://example.com/declared')),
        throwsA(isA<StateError>()),
      );
      expect(declaredPulls, 0);
      expect(declaredCancelled, isTrue);
      expect(declaredSignal.aborted, isTrue);

      var pulls = 0;
      var cancelled = false;
      final multiChunk = _makeStream(
        pull: (controller) {
          pulls++;
          if (pulls <= 100) {
            controller.callMethod<JSAny?>(
              'enqueue'.toJS,
              Uint8List.fromList(List.filled(100, pulls)).toJS,
            );
          } else {
            controller.callMethod<JSAny?>('close'.toJS);
          }
          return null;
        },
        cancel: (_) => cancelled = true,
        highWaterMark: 0,
      );
      late web.AbortSignal streamSignal;
      final streamingCap = WebWebPageFetcher(
        maxBytes: 250,
        fetch: (_, init) {
          streamSignal = init.signal!;
          return _resolvedPromise(
            web.Response(multiChunk, web.ResponseInit(status: 200)),
          );
        },
      );
      await expectLater(
        streamingCap.fetch(Uri.parse('https://example.com/stream')),
        throwsA(isA<StateError>()),
      );
      expect(pulls, 3);
      expect(cancelled, isTrue);
      expect(streamSignal.aborted, isTrue);

      // Keep unused variable warning clear if any.
      expect(fetcher.maxBytes, 10);
    });
  });
}
