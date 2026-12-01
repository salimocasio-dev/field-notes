/// Default byte limit (20 MiB) for fetched web pages.
const int defaultWebPageMaxBytes = 20 * 1024 * 1024;

/// Default total timeout across redirects, headers, and body streaming.
const Duration defaultWebPageTimeout = Duration(seconds: 20);

/// Default maximum number of HTTP redirects followed by the IO fetcher.
const int defaultWebPageMaxRedirects = 5;

/// Generic User-Agent sent by the IO web page fetcher.
const String defaultWebPageUserAgent = 'Coqui/1.0';

/// Requires [url] to be an `http` or `https` URI with a non-empty host.
void checkWebPageUrl(Uri url) {
  if ((!url.isScheme('http') && !url.isScheme('https')) || url.host.isEmpty) {
    throw ArgumentError.value(
      url,
      'url',
      'Expected an http or https URL with a host',
    );
  }
}

/// Trims [raw] and returns `null` when it is null or empty.
String? normalizeContentType(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}
