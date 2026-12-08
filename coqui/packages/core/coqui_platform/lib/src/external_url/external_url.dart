/// The method channel of opening a link outside Coquí. The native side is in the app. Dart to native is
/// `openUrl` with `{'url': <string>}`; native answers true when the system took the link.
const externalUrlChannelName = 'coqui/external_url';

/// Only http and https with a non-empty host can be opened outside Coquí. Never throws.
bool isOpenableExternalUrl(Uri url) =>
    (url.isScheme('http') || url.isScheme('https')) && url.host.isNotEmpty;
