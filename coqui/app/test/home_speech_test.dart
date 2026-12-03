// [HomeSpeech]: the Town's turns end as aborted when the Town is left, once, whatever the recogniser gives later, and
// nothing opens the microphone while it is away.
import 'dart:async';

import 'package:app/src/home_speech.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/held_speech.dart';

SpeechTurn _listen(HomeSpeech speech) =>
    speech.listen(locale: 'es-PR', limit: const Duration(seconds: 5));

void main() {
  test(
    'while the Town shows, a turn gives what the recogniser gives',
    () async {
      final inner = HeldSpeech();
      final speech = HomeSpeech(inner);
      expect(await speech.available(), isTrue);

      final turn = _listen(speech);
      var ended = false;
      unawaited(turn.speechEnd.then((_) => ended = true));
      inner.turns.single.heard(['silla']);
      final result = await turn.result;
      expect(result.alternatives, ['silla']);
      expect(result.error, isNull);
      expect(ended, isTrue);
      expect(inner.turns.single.cancelled, 0);

      // a turn that is over is not cancelled when the Town is left
      speech.active = false;
      expect(inner.turns.single.cancelled, 0);
    },
  );

  test('leaving cancels the turn and ends it as aborted, once', () async {
    final inner = HeldSpeech();
    final speech = HomeSpeech(inner);
    final turn = _listen(speech);
    var results = 0;
    var ends = 0;
    unawaited(turn.result.then((_) => results++));
    unawaited(turn.speechEnd.then((_) => ends++));

    speech.active = false;
    expect(inner.turns.single.cancelled, 1);
    expect((await turn.result).error, 'aborted');
    await turn.speechEnd;

    // the recogniser answers all the same: ignored
    inner.turns.single.heard(['silla']);
    speech.abort();
    await pumpEventQueue();
    expect((await turn.result).error, 'aborted');
    expect((await turn.result).alternatives, isEmpty);
    expect(results, 1);
    expect(ends, 1);
    expect(inner.turns.single.cancelled, 1);
  });

  test('every turn under way is ended', () async {
    final inner = HeldSpeech();
    final speech = HomeSpeech(inner);
    final first = _listen(speech);
    final second = _listen(speech);
    speech.abort();
    expect((await first.result).error, 'aborted');
    expect((await second.result).error, 'aborted');
    expect(inner.turns.map((t) => t.cancelled), [1, 1]);
  });

  test('while the Town is away the microphone is never opened', () async {
    final inner = HeldSpeech();
    final speech = HomeSpeech(inner)..active = false;
    final turn = _listen(speech);
    expect((await turn.result).error, 'aborted');
    await turn.speechEnd;
    turn.cancel();
    expect(inner.turns, isEmpty);

    // back at the Town it listens again
    speech.active = true;
    _listen(speech);
    expect(inner.turns, hasLength(1));
  });

  test('the room\'s own cancel is the recogniser\'s', () async {
    final inner = HeldSpeech();
    final speech = HomeSpeech(inner);
    final turn = _listen(speech);
    turn.cancel();
    expect(inner.turns.single.cancelled, 1);
    inner.turns.single.finish(SpeechResult(error: 'aborted'));
    expect((await turn.result).error, 'aborted');
  });
}
