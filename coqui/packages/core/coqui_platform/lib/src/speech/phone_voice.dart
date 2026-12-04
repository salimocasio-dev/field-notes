import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart' show PhoneVoice;

/// One voice of the device's speech synthesis, as far as choosing one needs.
abstract interface class SynthesisVoice {
  /// The voice's language tag as the platform reports it (`es-US`, `es_US`).
  String get lang;

  /// Whether the voice runs on the device (works offline, costs nothing).
  bool get local;
}

/// The device's speech synthesis. The web's is the browser's own, by interop; the tests' is a fake.
///
/// Any member may throw: [SynthesisPhoneVoice] guards every call.
abstract interface class Synthesizer {
  List<SynthesisVoice> voices();

  /// [f] runs whenever the list of voices may have changed.
  void onVoicesChanged(void Function() f);

  /// Whether something is being said or waits to be said, also text this voice did not start.
  bool get busy;

  /// Starts saying [text] at once. Exactly one of the callbacks runs when it is over.
  void speak(
    String text,
    SynthesisVoice voice, {
    required void Function() onEnd,
    required void Function() onError,
  });

  /// Stops all speech. The platform may then call a callback of the text it stopped.
  void cancel();
}

const _americas = {
  '419', 'ar', 'bo', 'cl', 'co', 'cr', 'cu', 'do', 'ec', 'gt', 'hn', 'mx', //
  'ni', 'pa', 'pe', 'pr', 'py', 'sv', 'us', 'uy', 've',
};

/// The Americas in the order a learner of US or Puerto Rican Spanish wants them.
const _americasOrder = ['us', 'mx', '419', 'pr', 'co'];

final _regionTag = RegExp(r'^(?:[a-z]{2}|\d{3})$');

({String tag, String language, String region}) _parse(String raw) {
  final tag = raw.trim().replaceAll('_', '-').toLowerCase();
  final parts = tag.split('-');
  var region = '';
  for (final p in parts.skip(1)) {
    if (_regionTag.hasMatch(p)) {
      region = p;
      break;
    }
  }
  return (tag: tag, language: parts.first, region: region);
}

/// The offline voice that says [locale] best, or null.
///
/// Network voices are never chosen. Order: the same tag, else the same language. For a Spanish
/// locale of the Americas, the Americas come first (US, MX, 419, PR, CO, any other), then plain
/// `es`, then Spain. Otherwise the platform's own order of the language, whose first is the
/// natural voice on Apple devices.
SynthesisVoice? chooseVoice(Iterable<SynthesisVoice> voices, String locale) {
  final want = _parse(locale);
  if (want.language.isEmpty) return null;
  final americas = want.language == 'es' && _americas.contains(want.region);
  SynthesisVoice? best;
  var bestRank = 1 << 30;
  for (final v in voices) {
    final int rank;
    try {
      if (!v.local) continue;
      final have = _parse(v.lang);
      if (have.language.isEmpty) continue;
      if (have.tag == want.tag) return v;
      if (have.language != want.language) continue;
      if (!americas) {
        rank = 0;
      } else {
        final i = _americasOrder.indexOf(have.region);
        rank = i >= 0
            ? i
            : _americas.contains(have.region)
            ? _americasOrder.length
            : have.region.isEmpty
            ? _americasOrder.length + 1
            : _americasOrder.length + 2;
      }
    } catch (_) {
      continue;
    }
    if (rank < bestRank) {
      best = v;
      bestRank = rank;
    }
  }
  return best;
}

/// A browser can swallow an utterance without any event, so a text is given up after this.
Duration _defaultLimit(String text) =>
    Duration(milliseconds: 10000 + 250 * text.length);

class _Turn {
  final done = Completer<bool>();
  Timer? timer;
}

/// The contract's [PhoneVoice] on a [Synthesizer]: the choice of voice, one text at a time, and
/// the guarantee that every [speak] completes and nothing throws.
///
/// [speak] calls the synthesizer's own speak before it returns: a browser lets speech start only
/// inside the learner's tap.
class SynthesisPhoneVoice implements PhoneVoice {
  SynthesisPhoneVoice(this._synth, {Duration Function(String text)? limit})
    : _limit = limit ?? _defaultLimit {
    try {
      _synth.onVoicesChanged(_refresh);
    } catch (_) {}
    _refresh();
  }

  final Synthesizer _synth;
  final Duration Function(String text) _limit;
  List<SynthesisVoice> _voices = const [];
  _Turn? _turn;

  void _refresh() {
    try {
      _voices = List.of(_synth.voices());
    } catch (_) {
      _voices = const [];
    }
  }

  // Older Safari has no voiceschanged: while nothing is known, ask again. Once known, only the
  // event refreshes.
  SynthesisVoice? _pick(String locale) {
    if (_voices.isEmpty) _refresh();
    return chooseVoice(_voices, locale);
  }

  bool _busy() {
    try {
      return _synth.busy;
    } catch (_) {
      return false;
    }
  }

  void _cancel() {
    try {
      _synth.cancel();
    } catch (_) {}
  }

  void _settle(_Turn turn, bool said) {
    if (turn.done.isCompleted) return;
    turn.timer?.cancel();
    turn.timer = null;
    if (identical(_turn, turn)) _turn = null;
    turn.done.complete(said);
  }

  @override
  bool canSpeak(String locale) {
    try {
      return _pick(locale) != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> speak(String text, {required String locale}) {
    try {
      return _speak(text, locale);
    } catch (_) {
      return Future.value(false);
    }
  }

  Future<bool> _speak(String text, String locale) {
    // The old turn ends before cancel: Safari ends it and Chrome errors it, both on cancel.
    final previous = _turn;
    if (previous != null) _settle(previous, false);
    // No cancel when idle: some browsers swallow a speak that follows a needless cancel.
    if (previous != null || _busy()) _cancel();
    if (text.trim().isEmpty) return Future.value(false);
    final voice = _pick(locale);
    if (voice == null) return Future.value(false);
    final turn = _Turn();
    _turn = turn;
    try {
      _synth.speak(
        text,
        voice,
        onEnd: () => _settle(turn, true),
        onError: () => _settle(turn, false),
      );
    } catch (_) {
      _settle(turn, false);
      return turn.done.future;
    }
    if (!turn.done.isCompleted) {
      Duration limit;
      try {
        limit = _limit(text);
      } catch (_) {
        limit = _defaultLimit(text);
      }
      turn.timer = Timer(limit, () {
        if (!identical(_turn, turn)) return;
        _settle(turn, false);
        _cancel();
      });
    }
    return turn.done.future;
  }

  @override
  Future<void> stop() {
    final turn = _turn;
    if (turn != null) {
      _settle(turn, false);
      _cancel();
    }
    return Future.value();
  }
}
