import 'package:coqui_contracts/coqui_contracts.dart' show ExternalUrlOpener;
import 'package:coqui_platform/src/external_url/external_url.dart';
import 'package:web/web.dart' as web;

// Everything runs synchronously inside the learner's tap (no await before window.open), so the browser
// does not take it for a pop-up. (a) A blank same-origin tab is opened first. Not the `noopener`
// feature: with it `window.open` always returns null, so a blocked pop-up could never be told from an
// opened one. (b) A null or closed window means the browser blocked it: false. (c) The opener is cut
// (the protection `noopener` gives) before any cross-origin page loads, then the tab is sent to the link.
/// The [ExternalUrlOpener] of the web: a new tab. False for a link that is not http or https, a blocked
/// tab or any error. Never throws.
ExternalUrlOpener webExternalUrlOpener() {
  return (Uri url) {
    if (!isOpenableExternalUrl(url)) return Future<bool>.value(false);
    try {
      final w = web.window.open('', '_blank');
      if (w == null || w.closed) return Future<bool>.value(false);
      try {
        w.opener = null;
        w.location.replace(url.toString());
        return Future<bool>.value(true);
      } catch (_) {
        try {
          w.close();
        } catch (_) {}
        return Future<bool>.value(false);
      }
    } catch (_) {
      return Future<bool>.value(false);
    }
  };
}
