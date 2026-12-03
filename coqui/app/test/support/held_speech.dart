// A recogniser whose results wait for the test, and which a cancel does not stop: the worst a platform may do.
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';

class HeldSpeech implements SpeechListener {
  /// Every turn opened, in order.
  final List<HeldTurn> turns = [];

  @override
  Future<bool> available() async => true;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) {
    final turn = HeldTurn();
    turns.add(turn);
    return turn;
  }
}

class HeldTurn implements SpeechTurn {
  final Completer<SpeechResult> _result = Completer();
  final Completer<void> _speechEnd = Completer();

  /// How many times [cancel] was called.
  int cancelled = 0;

  /// The recogniser answers.
  void finish(SpeechResult result) {
    if (!_speechEnd.isCompleted) _speechEnd.complete();
    if (!_result.isCompleted) _result.complete(result);
  }

  /// The recogniser heard [alternatives].
  void heard(List<String> alternatives) =>
      finish(SpeechResult(alternatives: alternatives, msToSound: 120));

  @override
  Future<SpeechResult> get result => _result.future;

  @override
  Future<void> get speechEnd => _speechEnd.future;

  @override
  void cancel() => cancelled++;
}
