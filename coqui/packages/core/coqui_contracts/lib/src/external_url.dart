/// Opening a link outside Coquí.
library;

/// Opens [url] outside Coquí: the YouTube app for a YouTube link when it is
/// installed, the browser otherwise. Completes with true when the system took
/// the link, false when it could not open it. Never throws, and the returned
/// future never fails.
typedef ExternalUrlOpener = Future<bool> Function(Uri url);
