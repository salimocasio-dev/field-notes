import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart'
    show FetchedWebPage, WebPageFetcher;
import 'package:coqui_platform/src/web_page/web_page_limits.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// [WebPageFetcher] for phone and desktop builds using `dart:io` [HttpClient].
class IoWebPageFetcher implements WebPageFetcher {
  IoWebPageFetcher({
    @visibleForTesting HttpClient Function()? clientFactory,
    this.maxBytes = defaultWebPageMaxBytes,
    this.timeout = defaultWebPageTimeout,
    this.maxRedirects = defaultWebPageMaxRedirects,
    this.userAgent = defaultWebPageUserAgent,
  }) : _clientFactory = clientFactory ?? HttpClient.new {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'Must be non-negative');
    }
    if (maxRedirects < 0) {
      throw ArgumentError.value(
        maxRedirects,
        'maxRedirects',
        'Must be non-negative',
      );
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive');
    }
  }

  final HttpClient Function() _clientFactory;

  /// Maximum response body size in bytes before aborting.
  final int maxBytes;

  /// Overall deadline covering redirects, connection, headers, and body.
  final Duration timeout;

  /// Maximum number of HTTP redirects to follow.
  final int maxRedirects;

  /// User-Agent header sent on each request.
  final String userAgent;

  static bool _isRedirectStatus(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  static void _cancelResponse(HttpClientResponse response) {
    final sub = response.listen((_) {}, onError: (_) {});
    unawaited(sub.cancel().catchError((Object _) {}));
  }

  @override
  Future<FetchedWebPage> fetch(Uri url) async {
    checkWebPageUrl(url);

    final client = _clientFactory();
    client.userAgent = userAgent;
    client.connectionTimeout = timeout;

    final deadline = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - deadline.elapsed;
      if (left <= Duration.zero) {
        throw TimeoutException('Timed out fetching $url', timeout);
      }
      return left;
    }

    try {
      var current = url;
      for (var redirects = 0; ; redirects++) {
        final request = await client
            .openUrl('GET', current)
            .timeout(remaining());
        request.followRedirects = false;
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        final response = await request.close().timeout(remaining());

        if (_isRedirectStatus(response.statusCode)) {
          final location = response.headers
              .value(HttpHeaders.locationHeader)
              ?.trim();
          if (location != null && location.isNotEmpty) {
            _cancelResponse(response);
            if (redirects >= maxRedirects) {
              throw HttpException(
                'Too many redirects (more than $maxRedirects) for $url',
                uri: current,
              );
            }
            final target = Uri.tryParse(location);
            if (target == null) {
              throw HttpException(
                'Invalid redirect location "$location" for $current',
                uri: current,
              );
            }
            final next = current.resolveUri(target);
            checkWebPageUrl(next);
            current = next;
            continue;
          }
        }

        if (response.statusCode < 200 || response.statusCode >= 300) {
          _cancelResponse(response);
          throw HttpException(
            'HTTP ${response.statusCode} for $current',
            uri: current,
          );
        }

        if (response.contentLength > maxBytes) {
          _cancelResponse(response);
          throw HttpException(
            'Response body exceeded $maxBytes bytes for $current',
            uri: current,
          );
        }

        final bytes = await _readBody(response, current, remaining);
        return FetchedWebPage(
          url: current,
          contentType: normalizeContentType(
            response.headers.value(HttpHeaders.contentTypeHeader),
          ),
          bytes: bytes,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _readBody(
    HttpClientResponse response,
    Uri current,
    Duration Function() remaining,
  ) async {
    final iterator = StreamIterator<List<int>>(response);
    final builder = BytesBuilder(copy: false);
    var total = 0;
    try {
      while (await iterator.moveNext().timeout(remaining())) {
        final chunk = iterator.current;
        total += chunk.length;
        if (total > maxBytes) {
          throw HttpException(
            'Response body exceeded $maxBytes bytes for $current',
            uri: current,
          );
        }
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      unawaited(iterator.cancel().catchError((Object _) {}));
    }
  }
}
