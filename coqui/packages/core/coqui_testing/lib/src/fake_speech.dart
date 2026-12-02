import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

/// A scripted recogniser in the shape of today's `?mic=stub:<r1>|<r2>|...` (juego.js, habStub and habEmpieza;
/// docs/hablar/01-decisiones.md). `?mic=off` is `available: false`.
///
/// Each [listen] takes the next result, in order; when they run out, he says nothing ("none"). A result is
/// alternatives split by "/", or "none" (no speech), or "error:<code>". The stub keeps the old stub's own pace:
/// alternatives: the first sound at 120 ms, the end of speech at 300 ms, the result at 420 ms; "none":
/// error "no-speech" at 500 ms; "error:<code>": that code (or "error") at 150 ms. `instant: true` makes every
/// wait zero. [SpeechTurn.cancel] ends a turn with error "aborted", as the recogniser reports an abort.
///
/// Supports optional scripted [confidences] parallel to [results], or full
/// [SpeechResult] sequences via [FakeSpeechListener.scripted]. Both string and
/// scripted results cap returned alternatives to [listen]'s `maxAlternatives`
/// (creating fresh [SpeechResult] instances so caller-supplied results are never
/// mutated), enabling top-1 (`maxAlternatives: 1`) vs multi-alternative tests.
///
/// What it does not do: no microphone, no locale, no time limit (the real recogniser stops at [listen]'s
/// `limit`), no alternatives beyond the ones scripted.
class FakeSpeechListener implements SpeechListener {
  FakeSpeechListener({
    List<String> results = const [],
    List<double?> confidences = const [],
    List<SpeechResult>? scriptedResults,
    this.isAvailable = true,
    this.instant = false,
  }) : results = [...results],
       confidences = [...confidences],
       scriptedResults = scriptedResults == null ? null : [...scriptedResults] {
    if (scriptedResults != null &&
        (results.isNotEmpty || confidences.isNotEmpty)) {
      throw ArgumentError(
        'Cannot combine scriptedResults with results or confidences.',
      );
    }
  }

  /// `?mic=stub:` text: the results joined by "|".
  factory FakeSpeechListener.stub(
    String spec, {
    List<double?> confidences = const [],
    bool instant = false,
  }) => FakeSpeechListener(
    results: spec.isEmpty ? const [] : spec.split('|'),
    confidences: confidences,
    instant: instant,
  );

  /// Scripted [SpeechResult] sequence preserving alternatives, confidence, and
  /// timing metadata.
  factory FakeSpeechListener.scripted(
    List<SpeechResult> results, {
    bool isAvailable = true,
    bool instant = false,
  }) => FakeSpeechListener(
    scriptedResults: results,
    isAvailable: isAvailable,
    instant: instant,
  );

  /// The results still to come, in order.
  final List<String> results;

  /// Optional scripted confidences parallel to [results].
  final List<double?> confidences;

  /// Optional scripted [SpeechResult] entries used instead of [results].
  final List<SpeechResult>? scriptedResults;

  /// What [available] answers.
  bool isAvailable;

  /// Every wait zero.
  final bool instant;

  /// How many results have been used (juego.js: HAB.si).
  int used = 0;

  /// Every listen, in order, with what it was asked.
  final List<({String locale, Duration limit, int maxAlternatives})> listens =
      [];

  @override
  Future<bool> available() async => isAvailable;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    listens.add((
      locale: locale,
      limit: limit,
      maxAlternatives: maxAlternatives,
    ));
    final cap = maxAlternatives < 0 ? 0 : maxAlternatives;
    if (scriptedResults != null) {
      if (used < scriptedResults!.length) {
        final scripted = scriptedResults![used++];
        return _FakeSpeechTurn.scripted(scripted, instant, cap);
      }
      used++;
      return _FakeSpeechTurn.noSpeech(instant);
    }
    final index = used;
    final r = index < results.length ? results[index] : 'none';
    final confidence = index < confidences.length ? confidences[index] : null;
    used++;
    return _FakeSpeechTurn(r, instant, confidence: confidence, cap: cap);
  }
}

class _FakeSpeechTurn implements SpeechTurn {
  _FakeSpeechTurn(
    String r,
    bool instant, {
    double? confidence,
    required int cap,
  }) {
    Duration ms(int v) => instant ? Duration.zero : Duration(milliseconds: v);
    if (r == 'none') {
      _later(ms(500), () => _finish(SpeechResult(error: 'no-speech')));
    } else if (r.startsWith('error:')) {
      final code = r.substring(6);
      _later(
        ms(150),
        () => _finish(SpeechResult(error: code.isEmpty ? 'error' : code)),
      );
    } else {
      final alts = r.split('/').take(cap).toList();
      _later(ms(300), _endSpeech);
      _later(
        ms(420),
        () => _finish(
          SpeechResult(
            alternatives: alts,
            msToSound: 120,
            confidence: confidence,
          ),
        ),
      );
    }
  }

  _FakeSpeechTurn.scripted(SpeechResult scripted, bool instant, int cap) {
    Duration ms(int v) => instant ? Duration.zero : Duration(milliseconds: v);
    if (scripted.error != null) {
      final delay = scripted.error == 'no-speech' ? 500 : 150;
      _later(
        ms(delay),
        () => _finish(
          SpeechResult(
            error: scripted.error,
            msToSound: scripted.msToSound,
            confidence: scripted.confidence,
          ),
        ),
      );
    } else {
      _later(ms(300), _endSpeech);
      _later(
        ms(420),
        () => _finish(
          SpeechResult(
            alternatives: scripted.alternatives.take(cap).toList(),
            msToSound: scripted.msToSound,
            confidence: scripted.confidence,
          ),
        ),
      );
    }
  }

  _FakeSpeechTurn.noSpeech(bool instant) {
    final delay = instant ? Duration.zero : const Duration(milliseconds: 500);
    _later(delay, () => _finish(SpeechResult(error: 'no-speech')));
  }

  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();
  final List<Timer> _timers = [];

  void _later(Duration d, void Function() f) => _timers.add(Timer(d, f));

  void _endSpeech() {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
  }

  void _finish(SpeechResult r) {
    _endSpeech();
    if (!_result.isCompleted) _result.complete(r);
  }

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() {
    for (final t in _timers) {
      t.cancel();
    }
    _finish(SpeechResult(error: 'aborted'));
  }
}
