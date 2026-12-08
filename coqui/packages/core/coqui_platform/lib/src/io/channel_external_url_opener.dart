import 'package:coqui_contracts/coqui_contracts.dart' show ExternalUrlOpener;
import 'package:coqui_platform/src/external_url/external_url.dart';
import 'package:flutter/services.dart';

/// The [ExternalUrlOpener] of a phone build: the method channel [externalUrlChannelName], whose native
/// side is in the app. True only when the native side answers exactly true; a link that is not http or
/// https, a missing native side, a platform error or anything else gives false. Never throws.
ExternalUrlOpener channelExternalUrlOpener([MethodChannel? channel]) {
  final ch = channel ?? const MethodChannel(externalUrlChannelName);
  return (Uri url) async {
    if (!isOpenableExternalUrl(url)) return false;
    try {
      final r = await ch.invokeMethod<Object?>('openUrl', {
        'url': url.toString(),
      });
      return r == true;
    } catch (_) {
      return false;
    }
  };
}
