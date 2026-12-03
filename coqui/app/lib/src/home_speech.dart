/// The Town's microphone: the platform's recogniser, closed while the Town is not what shows.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

/// The error code of a turn closed here, the Web Speech name of an abort.
const String _aborted = 'aborted';

/// The Town stays alive while a part is open, so a listening started in a room would otherwise be graded, and could
/// answer with sound, under the part. Set [active] to false when the Town is left: the turn under way is cancelled and
/// ends as aborted at once, whatever the recogniser gives later, and no new one opens the microphone.
class HomeSpeech implements SpeechListener {
  HomeSpeech(this._inner);

  final SpeechListener _inner;
  final Set<_HomeTurn> _live = {};
  bool _active = true;

  /// Whether the Town is what shows.
  set active(bool value) {
    _active = value;
    if (!value) abort();
  }

  /// Ends every turn under way as aborted.
  void abort() {
    for (final turn in _live.toList()) {
      turn.abort();
    }
    _live.clear();
  }

  @override
  Future<bool> available() => _inner.available();

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    // the Town was left while `available()` was being asked
    if (!_active) return _HomeTurn.aborted();
    final turn = _HomeTurn(
      _inner.listen(
        locale: locale,
        limit: limit,
        maxAlternatives: maxAlternatives,
      ),
    );
    _live.add(turn);
    unawaited(
      turn.result.then<void>(
        (_) => _live.remove(turn),
        onError: (Object _) => _live.remove(turn),
      ),
    );
    return turn;
  }
}

/// One turn: the recogniser's, until it is aborted.
class _HomeTurn implements SpeechTurn {
  _HomeTurn(SpeechTurn inner) : _inner = inner {
    unawaited(
      inner.speechEnd.then<void>(
        (_) => _endSpeech(),
        onError: (Object _) => _endSpeech(),
      ),
    );
    unawaited(
      inner.result.then<void>(
        _finish,
        onError: (Object error, StackTrace stack) {
          if (!_result.isCompleted) _result.completeError(error, stack);
        },
      ),
    );
  }

  _HomeTurn.aborted() : _inner = null {
    _finish(SpeechResult(error: _aborted));
  }

  final SpeechTurn? _inner;
  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  void _endSpeech() {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
  }

  // each of the two completes once: what comes after is ignored
  void _finish(SpeechResult result) {
    _endSpeech();
    if (!_result.isCompleted) _result.complete(result);
  }

  void abort() {
    _finish(SpeechResult(error: _aborted));
    _inner?.cancel();
  }

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() => _inner?.cancel();
}
