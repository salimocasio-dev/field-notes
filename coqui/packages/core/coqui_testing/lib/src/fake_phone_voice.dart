import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Records phone voice calls without producing audio or using the network.
/// A supported utterance stays pending until [finish], replacement, or [stop].
class FakePhoneVoice implements PhoneVoice {
  FakePhoneVoice({Iterable<String> supportedLocales = const []})
    : supportedLocales = {...supportedLocales};

  /// Locales that [canSpeak] currently accepts. Tests can change this set.
  final Set<String> supportedLocales;

  /// Every [speak] call in order, including unsupported locales.
  final List<({String text, String locale})> spoken = [];

  /// Number of explicit [stop] calls, including calls while idle.
  int stops = 0;

  Completer<bool>? _pending;

  @override
  bool canSpeak(String locale) => supportedLocales.contains(locale);

  @override
  Future<bool> speak(String text, {required String locale}) {
    _complete(false);
    spoken.add((text: text, locale: locale));
    if (!canSpeak(locale)) return Future.value(false);

    final pending = Completer<bool>();
    _pending = pending;
    return pending.future;
  }

  /// Completes the current utterance successfully, if one is pending.
  void finish() => _complete(true);

  @override
  Future<void> stop() async {
    stops++;
    _complete(false);
  }

  void _complete(bool result) {
    final pending = _pending;
    _pending = null;
    pending?.complete(result);
  }
}
