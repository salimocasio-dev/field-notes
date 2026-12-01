import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart'
    show FetchedWebPage, WebPageBlockedException, WebPageFetcher;
import 'package:coqui_platform/src/web_page/web_page_limits.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web/web.dart' as web;

/// Function signature for invoking the browser `fetch` API.
typedef WebFetchFn = JSPromise<web.Response> Function(
  String url,
  web.RequestInit init,
);

JSPromise<web.Response> _defaultWebFetch(String url, web.RequestInit init) =>
    web.window.fetch(url.toJS, init);

class _JsFetchError implements Exception {
  const _JsFetchError(this.error);
  final JSAny? error;
}

/// [WebPageFetcher] for the web build using browser `fetch` and `ReadableStream`.
class WebWebPageFetcher implements WebPageFetcher {
  WebWebPageFetcher({
    @visibleForTesting WebFetchFn? fetch,
    this.maxBytes = defaultWebPageMaxBytes,
    this.timeout = defaultWebPageTimeout,
  }) : _fetch = fetch ?? _defaultWebFetch {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'Must be non-negative');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive');
    }
  }

  final WebFetchFn _fetch;

  /// Maximum response body size in bytes before aborting.
  final int maxBytes;

  /// Overall deadline covering fetch and body streaming.
  final Duration timeout;

  // Uses `.then` directly so raw JS errors stay inspectable across dart2js/dart2wasm.
  static Future<web.Response> _awaitFetch(JSPromise<web.Response> promise) {
    final done = Completer<web.Response>();
    promise.callMethod<JSAny?>(
      'then'.toJS,
      ((web.Response r) {
        if (!done.isCompleted) done.complete(r);
      }).toJS,
      ((JSAny? err) {
        if (!done.isCompleted) done.completeError(_JsFetchError(err));
      }).toJS,
    );
    return done.future;
  }

  static bool _isJsTypeError(JSAny? err) {
    if (err == null || err.isUndefinedOrNull || !err.isA<JSObject>()) {
      return false;
    }
    if (err.instanceOfString('TypeError')) return true;
    final name = (err as JSObject).getProperty<JSAny?>('name'.toJS);
    return name != null &&
        name.isA<JSString>() &&
        (name as JSString).toDart == 'TypeError';
  }

  static String _describeJsError(JSAny? err) {
    if (err == null || err.isUndefinedOrNull) return 'Unknown error';
    if (err.isA<JSString>()) return (err as JSString).toDart;
    if (err.isA<JSObject>()) {
      final obj = err as JSObject;
      final nameAny = obj.getProperty<JSAny?>('name'.toJS);
      final msgAny = obj.getProperty<JSAny?>('message'.toJS);
      final name = nameAny != null && nameAny.isA<JSString>()
          ? (nameAny as JSString).toDart
          : '';
      final msg = msgAny != null && msgAny.isA<JSString>()
          ? (msgAny as JSString).toDart
          : '';
      if (name.isNotEmpty && msg.isNotEmpty) return '$name: $msg';
      if (msg.isNotEmpty) return msg;
      if (name.isNotEmpty) return name;
    }
    return '${err.dartify() ?? 'Unknown error'}';
  }

  @override
  Future<FetchedWebPage> fetch(Uri url) async {
    checkWebPageUrl(url);

    final controller = web.AbortController();
    var timedOut = false;
    final deadline = Stopwatch()..start();
    final timer = Timer(timeout, () {
      timedOut = true;
      controller.abort();
    });

    Duration remaining() {
      final left = timeout - deadline.elapsed;
      if (left <= Duration.zero) {
        timedOut = true;
        controller.abort();
        throw TimeoutException('Timed out fetching $url', timeout);
      }
      return left;
    }

    void abortResponse(web.Response response) {
      final body = response.body;
      if (body != null) {
        unawaited(body.cancel().toDart.catchError((Object _) => null));
      }
      controller.abort();
    }

    try {
      final init = web.RequestInit(
        method: 'GET',
        mode: 'cors',
        redirect: 'follow',
        signal: controller.signal,
      );

      final web.Response response;
      try {
        final promise = _fetch(url.toString(), init);
        response = await _awaitFetch(promise).timeout(remaining());
      } on TimeoutException {
        timedOut = true;
        controller.abort();
        throw TimeoutException('Timed out fetching $url', timeout);
      } on _JsFetchError catch (e) {
        if (timedOut) {
          throw TimeoutException('Timed out fetching $url', timeout);
        }
        if (_isJsTypeError(e.error)) {
          throw const WebPageBlockedException();
        }
        throw StateError('Fetch failed for $url: ${_describeJsError(e.error)}');
      } catch (e) {
        if (timedOut) {
          throw TimeoutException('Timed out fetching $url', timeout);
        }
        rethrow;
      }

      final rawUrl = response.url;
      final finalUrl = rawUrl.isNotEmpty ? (Uri.tryParse(rawUrl) ?? url) : url;

      if (response.type == 'opaque' || response.type == 'opaqueredirect') {
        abortResponse(response);
        throw const WebPageBlockedException();
      }

      if (!response.ok) {
        abortResponse(response);
        throw StateError('HTTP ${response.status} for $finalUrl');
      }

      final declared = int.tryParse(
        response.headers.get('content-length')?.trim() ?? '',
      );
      if (declared != null && declared > maxBytes) {
        abortResponse(response);
        throw StateError(
          'Response body exceeded $maxBytes bytes for $finalUrl',
        );
      }

      final contentType = normalizeContentType(
        response.headers.get('content-type'),
      );
      final body = response.body;
      if (body == null) {
        return FetchedWebPage(
          url: finalUrl,
          contentType: contentType,
          bytes: Uint8List(0),
        );
      }

      final reader = body.getReader() as web.ReadableStreamDefaultReader;
      final builder = BytesBuilder(copy: false);
      var total = 0;
      var cancelled = false;
      try {
        while (true) {
          final result = await reader.read().toDart.timeout(remaining());
          if (result.done) break;
          final raw = result.value;
          if (raw == null || raw.isUndefinedOrNull) continue;
          final chunk = (raw as JSUint8Array).toDart;
          total += chunk.length;
          if (total > maxBytes) {
            cancelled = true;
            unawaited(reader.cancel().toDart.catchError((Object _) => null));
            controller.abort();
            throw StateError(
              'Response body exceeded $maxBytes bytes for $finalUrl',
            );
          }
          builder.add(chunk);
        }
      } catch (e) {
        if (timedOut || e is TimeoutException) {
          if (!cancelled) {
            cancelled = true;
            unawaited(reader.cancel().toDart.catchError((Object _) => null));
          }
          controller.abort();
          throw TimeoutException('Timed out fetching $url', timeout);
        }
        if (!cancelled) {
          cancelled = true;
          unawaited(reader.cancel().toDart.catchError((Object _) => null));
        }
        rethrow;
      } finally {
        try {
          reader.releaseLock();
        } catch (_) {}
      }

      return FetchedWebPage(
        url: finalUrl,
        contentType: contentType,
        bytes: builder.takeBytes(),
      );
    } finally {
      timer.cancel();
    }
  }
}
