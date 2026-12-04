import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:coqui_platform/src/speech/phone_voice.dart';
import 'package:web/web.dart' as web;

/// The browser's speech synthesis as the platform's [PhoneVoice], or null when this browser has none.
class WebPhoneVoice extends SynthesisPhoneVoice {
  WebPhoneVoice._(super.synth);

  /// Null when `speechSynthesis` or `SpeechSynthesisUtterance` is missing. Never throws.
  static WebPhoneVoice? create() {
    try {
      final g = globalContext;
      for (final k in const ['speechSynthesis', 'SpeechSynthesisUtterance']) {
        final v = g.getProperty<JSAny?>(k.toJS);
        if (v == null || !v.isA<JSObject>()) return null;
      }
      return WebPhoneVoice._(_WebSynthesizer(web.window.speechSynthesis));
    } catch (_) {
      return null;
    }
  }
}

class _WebVoice implements SynthesisVoice {
  _WebVoice(this.js) {
    final l = js.getProperty<JSAny?>('lang'.toJS);
    lang = l != null && l.isA<JSString>() ? (l as JSString).toDart : '';
    // only a real boolean true is a voice on the device
    final s = js.getProperty<JSAny?>('localService'.toJS);
    local = s != null && s.isA<JSBoolean>() && (s as JSBoolean).toDart;
  }

  final JSObject js;

  @override
  late final String lang;

  @override
  late final bool local;
}

class _WebSynthesizer implements Synthesizer {
  _WebSynthesizer(this._s);

  final web.SpeechSynthesis _s;

  // Chrome collects an utterance that nothing refers to and then never fires its end.
  web.SpeechSynthesisUtterance? _live;

  @override
  List<SynthesisVoice> voices() {
    final out = <SynthesisVoice>[];
    // entries are read as nullable, so one bad entry cannot stop the loop
    final all = (_s.getVoices() as JSArray<JSAny?>).toDart;
    for (var i = 0; i < all.length; i++) {
      try {
        out.add(_WebVoice(all[i]! as JSObject));
      } catch (_) {}
    }
    return out;
  }

  @override
  void onVoicesChanged(void Function() f) {
    _s.addEventListener('voiceschanged', ((web.Event _) => f()).toJS);
  }

  @override
  bool get busy => _s.speaking || _s.pending;

  @override
  void speak(
    String text,
    SynthesisVoice voice, {
    required void Function() onEnd,
    required void Function() onError,
  }) {
    final v = voice as _WebVoice;
    final u = web.SpeechSynthesisUtterance(text);
    u.voice = v.js as web.SpeechSynthesisVoice;
    u.lang = v.lang;
    void over(void Function() then) {
      if (identical(_live, u)) _live = null;
      then();
    }

    u.onend = ((web.Event _) => over(onEnd)).toJS;
    u.onerror = ((web.Event _) => over(onError)).toJS;
    _live = u;
    try {
      _s.speak(u);
    } catch (_) {
      if (identical(_live, u)) _live = null;
      rethrow;
    }
  }

  @override
  void cancel() {
    _live = null;
    _s.cancel();
  }
}
