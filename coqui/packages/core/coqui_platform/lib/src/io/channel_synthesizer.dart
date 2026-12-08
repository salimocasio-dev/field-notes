import 'dart:async';

import 'package:coqui_platform/src/speech/phone_voice.dart';
import 'package:flutter/services.dart';

/// The method channel of the phone's own text-to-speech. Its native side is in the app.
const phoneVoiceChannelName = 'dev.salimocasio.coqui/phone_voice';

/// One voice the phone reports: its native id, its language tag, and whether it runs on the device.
class ChannelVoice implements SynthesisVoice {
  const ChannelVoice({
    required this.id,
    required this.lang,
    required this.local,
  });

  /// The id the native side knows the voice by.
  final String id;

  @override
  final String lang;

  @override
  final bool local;
}

/// The phone's text-to-speech over a [MethodChannel].
///
/// Dart to native: `voices` (a list of `{id, lang, local}`), `speak` (`{id, text, voice}`, true if
/// it started), `stop`. Native to Dart: `voicesChanged`, and `done` (`{id, ok}`) when a text is over.
/// The native side lists no network voice as local, and a voice that is not local is never chosen.
class ChannelSynthesizer implements Synthesizer {
  ChannelSynthesizer([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(phoneVoiceChannelName) {
    _attach();
    _requestLoad();
  }

  final MethodChannel _channel;
  final List<void Function()> _listeners = [];
  final Map<int, ({void Function() onEnd, void Function() onError})> _pending =
      {};
  List<SynthesisVoice> _voices = const [];
  bool _attached = false;
  bool _loaded = false;
  bool _loading = false;
  bool _loadAgain = false;
  int _nextId = 0;

  static bool _same(List<SynthesisVoice> a, List<SynthesisVoice> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i] as ChannelVoice;
      final y = b[i] as ChannelVoice;
      if (x.id != y.id || x.lang != y.lang || x.local != y.local) return false;
    }
    return true;
  }

  void _attach() {
    if (_attached) return;
    try {
      _channel.setMethodCallHandler(_onCall);
      _attached = true;
    } catch (_) {
      _attached = false;
    }
  }

  Future<dynamic> _onCall(MethodCall call) async {
    try {
      switch (call.method) {
        case 'voicesChanged':
          _requestLoad();
        case 'done':
          final args = call.arguments;
          if (args is Map) {
            final id = args['id'];
            if (id is int) _finish(id, args['ok'] == true);
          }
      }
    } catch (_) {}
    return null;
  }

  void _requestLoad() {
    if (_loading) {
      _loadAgain = true;
      return;
    }
    _loading = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('voices');
      if (raw is List) {
        final list = <SynthesisVoice>[];
        for (final e in raw) {
          if (e is! Map) continue;
          final id = e['id'];
          final lang = e['lang'];
          final local = e['local'];
          if (id is String && lang is String && local is bool) {
            list.add(ChannelVoice(id: id, lang: lang, local: local));
          }
        }
        _loaded = true;
        final changed = !_same(_voices, list);
        _voices = List.unmodifiable(list);
        if (changed) {
          for (final f in List.of(_listeners)) {
            try {
              f();
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      // A failed load keeps the voices already known.
    } finally {
      _loading = false;
      if (_loadAgain) {
        _loadAgain = false;
        _requestLoad();
      }
    }
  }

  @override
  List<SynthesisVoice> voices() {
    _attach();
    // One good load answers every later ask, also an empty one; only `voicesChanged` loads again.
    if (!_loaded && !_loading) _requestLoad();
    return _voices;
  }

  @override
  void onVoicesChanged(void Function() f) => _listeners.add(f);

  @override
  bool get busy => _pending.isNotEmpty;

  void _finish(int id, bool ok) {
    final callbacks = _pending.remove(id);
    if (callbacks == null) return;
    (ok ? callbacks.onEnd : callbacks.onError)();
  }

  @override
  void speak(
    String text,
    SynthesisVoice voice, {
    required void Function() onEnd,
    required void Function() onError,
  }) {
    if (voice is! ChannelVoice) {
      throw ArgumentError.value(voice, 'voice', 'not a ChannelVoice');
    }
    _attach();
    final id = _nextId++;
    _pending[id] = (onEnd: onEnd, onError: onError);
    try {
      _channel
          .invokeMethod<Object?>('speak', {
            'id': id,
            'text': text,
            'voice': voice.id,
          })
          .then((started) {
            if (started != true) _finish(id, false);
          }, onError: (Object _) => _finish(id, false));
    } catch (_) {
      _finish(id, false);
    }
  }

  @override
  void cancel() {
    _pending.clear();
    try {
      _channel
          .invokeMethod<Object?>('stop')
          .then((_) {}, onError: (Object _) {});
    } catch (_) {}
  }
}
