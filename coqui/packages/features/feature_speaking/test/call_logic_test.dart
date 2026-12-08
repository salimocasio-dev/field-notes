// The call without a screen, on the scripted fake call of coqui_testing: one test for each check of
// historia/tools/llamada_check.py (its name is in the test's name), and the rest of what llamada.js does.
//
// The call's clock is a FakeClock the test moves together with the fake call's own timers (CallRig.elapse).
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/call_rig.dart';
import 'support/scripted_call.dart';

// The seven words of La casa in the stub's three learner lines, in the order the page records them
// (the order of the place's words: "Hola. Bien, gracias." gives hola, gracias, bien, and so on).
const stubWords = ['hola', 'gracias', 'bien', 'sí', 'jugo', 'quiero', 'adiós'];

/// A rig with the controller opened, as the screen opens it.
Future<CallRig> opened({Set<String> stub = const {}}) async {
  final rig = await CallRig.create(stub: stub);
  rig.controller.open();
  return rig;
}

/// The states the call went through, from now.
List<CallState> watch(CallController c) {
  final seq = <CallState>[c.state];
  c.addListener(() {
    if (seq.last != c.state) seq.add(c.state);
  });
  return seq;
}

/// The call's time in ms when the next text is sent, noted as the test moves on.
class SentClock {
  SentClock(this.rig, this.t0);
  final CallRig rig;
  final int t0;
  final List<int> at = [];
  int _seen = 0;

  void look() {
    while (_seen < rig.call.sent.length) {
      at.add(rig.clock.now - t0);
      _seen++;
    }
  }
}

void main() {
  group('the natural call', () {
    testWidgets(
      'natural call: states idle > connecting > danny > (you > proc > danny)... > done, ends by itself after the goodbye (fin)',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        final seq = watch(c);
        expect(c.state, CallState.idle);
        c.start();
        expect(c.state, CallState.connecting);
        await rig.until(tester, () => c.state == CallState.done);
        expect(seq.sublist(0, 3), [
          CallState.idle,
          CallState.connecting,
          CallState.danny,
        ]);
        expect(seq.last, CallState.done);
        expect(
          seq.where((s) => s == CallState.proc).length,
          greaterThanOrEqualTo(3),
        );
        expect(c.why, 'fin');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(rig.call.ended, isTrue);
        expect(c.busy, isFalse);
        rig.dispose();
      },
    );

    testWidgets(
      'natural call: (fin) went out under 90 s of call time and the call ended under 2 minutes (timer), its minutes agree with the timer and it says 7 words said',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        final t0 = rig.clock.now;
        final sent = SentClock(rig, t0);
        c.start();
        await rig.until(tester, () {
          sent.look();
          return c.state == CallState.done;
        });
        final fa = sent.at.first / 1000;
        expect(fa, greaterThan(0));
        expect(fa, lessThan(90));
        final parts = c.timerText.split(':');
        final secs = int.parse(parts[0]) * 60 + int.parse(parts[1]);
        expect(secs, lessThan(120));
        final min = secs / 60 + 0.5;
        expect(
          c.summaryLine,
          '${min.floor() < 1 ? 1 : min.floor()} min · 7 words said',
        );
        expect(c.said, stubWords);
        rig.dispose();
      },
    );

    testWidgets(
      "the learner's goodbye: (fin) once, at once, the call ends after Danny's goodbye",
      (tester) async {
        // llamada_check: "the learner's 'Hasta mañana.' at under a minute: (fin) sent once at once, the call ends after
        // Danny's goodbye (why=fin), 'hasta mañana' counted as a word said"
        final rig = await opened(stub: {'hasta'});
        final c = rig.controller;
        final t0 = rig.clock.now;
        final sent = SentClock(rig, t0);
        c.start();
        await rig.until(tester, () {
          sent.look();
          return c.state == CallState.done;
        });
        expect(c.why, 'fin');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(sent.at.first, lessThan(60000));
        expect(rig.call.ended, isTrue);
        expect(c.said, contains('hasta mañana'));
        rig.dispose();
      },
    );

    testWidgets(
      "Danny's own goodbye: the call ends when his line is over (not at the 15 s cap), nothing is sent, why=fin",
      (tester) async {
        final rig = await opened(stub: {'dannybye'});
        final c = rig.controller;
        c.start();
        // the walk until Danny's third line begins (the learner says nothing more)
        await rig.until(
          tester,
          () => rig.call.log.where((m) => m == 'speaking').length >= 3,
        );
        final lineBegan = rig.clock.now;
        await rig.until(tester, () => c.state == CallState.done, maxMs: 20000);
        final dt = rig.clock.now - lineBegan;
        expect(c.why, 'fin');
        expect(rig.call.sent, isEmpty);
        expect(rig.call.ended, isTrue);
        expect(rig.call.log.where((m) => m == 'speaking').length, 3);
        expect(dt, lessThan(5000));
        rig.dispose();
      },
    );

    testWidgets(
      "the goodbye loop: the learner's goodbye, Danny goes on saying goodbyes every 3 s: (fin) once, the call ends after the first goodbye line, one goodbye line heard in all",
      (tester) async {
        final rig = await opened(stub: {'loop'});
        final c = rig.controller;
        final t0 = rig.clock.now;
        final sent = SentClock(rig, t0);
        c.start();
        await rig.until(tester, () {
          sent.look();
          return rig.call.sent.contains(CallTexts.sendEnd);
        });
        final finAt = rig.clock.now;
        await rig.until(tester, () => c.state == CallState.done, maxMs: 20000);
        final dt = rig.clock.now - finAt;
        await rig.elapse(tester, 4000);
        expect(c.why, 'fin');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(rig.call.ended, isTrue);
        expect(rig.call.log.where((m) => m == 'speaking').length, 3);
        expect(dt, lessThan(5000));
        expect(c.state, CallState.done);
        rig.dispose();
      },
    );

    testWidgets(
      "the goodbye loop after Danny's own goodbye: the call ends after his first goodbye line, nothing is sent, no second goodbye line",
      (tester) async {
        final rig = await opened(stub: {'dannybye', 'loop'});
        final c = rig.controller;
        c.start();
        await rig.until(
          tester,
          () => rig.call.log.where((m) => m == 'speaking').length >= 3,
        );
        final began = rig.clock.now;
        await rig.until(tester, () => c.state == CallState.done, maxMs: 20000);
        final dt = rig.clock.now - began;
        await rig.elapse(tester, 4000);
        expect(c.why, 'fin');
        expect(rig.call.sent, isEmpty);
        expect(rig.call.ended, isTrue);
        expect(rig.call.log.where((m) => m == 'speaking').length, 3);
        expect(dt, lessThan(5000));
        rig.dispose();
      },
    );

    testWidgets(
      'no answer to (fin): the page ends the call 15 s later (why=cap)',
      (tester) async {
        final rig = await opened(stub: {'nofin'});
        final c = rig.controller;
        c.start();
        await rig.until(
          tester,
          () => rig.call.sent.contains(CallTexts.sendEnd),
        );
        final finAt = rig.clock.now;
        await rig.until(tester, () => c.state == CallState.done, maxMs: 30000);
        final dt = rig.clock.now - finAt;
        expect(c.why, 'cap');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(rig.call.ended, isTrue);
        expect(dt, inInclusiveRange(finCapMs, finCapMs + 100));
        rig.dispose();
      },
    );
  });

  group('the limits', () {
    testWidgets(
      '6-minute rule: (fin) sent once at 6 call-minutes, the call ends when Danny has said goodbye (why=fin, before 7 min)',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        expect(c.effectiveFinAtSeconds, 360);
        expect(c.effectiveMaxAtSeconds, 420);
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await rig.elapse(tester, 100);
        // five minutes and fifty-nine seconds: nothing yet
        rig.clock.advance(const Duration(seconds: 359));
        c.tick();
        expect(rig.call.sent, isEmpty);
        rig.clock.advance(const Duration(seconds: 1));
        c.tick();
        expect(rig.call.sent, [CallTexts.sendEnd]);
        await rig.until(tester, () => c.state == CallState.done, maxMs: 10000);
        expect(c.why, 'fin');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(rig.call.ended, isTrue);
        final parts = c.timerText.split(':');
        expect(int.parse(parts[0]), lessThan(7));
        rig.dispose();
      },
    );

    testWidgets(
      '7-minute stop: (fin) sent at 6 min, the call ended by the page at 7 min even with no answer (why=max)',
      (tester) async {
        // The old check's clock ran 60 times faster while the 15 s cap stayed real, so 7 minutes came before the cap.
        // Here the cap is on the same clock; a clock that jumps (the page was asleep) reaches both limits in one step.
        final rig = await opened(stub: {'manual', 'nofin'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1');
        await rig.elapse(tester, 100);
        rig.clock.advance(const Duration(seconds: 421));
        c.tick();
        expect(c.state, CallState.done);
        expect(c.why, 'max');
        expect(rig.call.sent, [CallTexts.sendEnd]);
        expect(rig.call.ended, isTrue);
        rig.dispose();
      },
    );

    testWidgets(
      '2-minute call soft (fin) at 180 s (sent once) and natural goodbye finish (why == fin)',
      (tester) async {
        final h = await _createMultiCallHarness(
          tester,
          callId: 'cocina_tomar',
          stub: {'manual'},
          withYou: true,
        );
        final c = h.controller;
        expect(c.effectiveFinAtSeconds, 180);
        expect(c.effectiveMaxAtSeconds, 240);

        h.clock.advance(const Duration(seconds: 179));
        c.tick();
        expect(h.call.sent, isEmpty);
        expect(c.ending, isFalse);

        h.clock.advance(const Duration(seconds: 1));
        c.tick();
        expect(h.call.sent, [CallTexts.sendEnd]);
        expect(c.ending, isTrue);

        h.clock.advance(const Duration(seconds: 1));
        c.tick();
        expect(h.call.sent, [CallTexts.sendEnd]);

        await _pumpControllerUntil(
          tester,
          c,
          h.clock,
          () => c.state == CallState.done,
        );
        expect(c.state, CallState.done);
        expect(c.why, 'fin');
        expect(h.call.sent, [CallTexts.sendEnd]);
        expect(h.call.ended, isTrue);
        h.dispose();
      },
    );

    testWidgets(
      '2-minute call hard-stop at 240 s when unanswered (why == max)',
      (tester) async {
        final h = await _createMultiCallHarness(
          tester,
          callId: 'cocina_tomar',
          stub: {'manual', 'nofin'},
        );
        final c = h.controller;

        h.clock.advance(const Duration(seconds: 239));
        c.tick();
        expect(h.call.sent, [CallTexts.sendEnd]);
        expect(c.state, isNot(CallState.done));

        h.clock.advance(const Duration(seconds: 1));
        c.tick();
        expect(c.state, CallState.done);
        expect(c.why, 'max');
        expect(h.call.sent, [CallTexts.sendEnd]);
        expect(h.call.ended, isTrue);
        h.dispose();
      },
    );

    testWidgets(
      '6-minute call caps at 360 s soft (fin) and 420 s hard-stop (why == max)',
      (tester) async {
        final soft = await _createMultiCallHarness(
          tester,
          callId: 'cocina_long',
          stub: {'manual'},
          withYou: true,
        );
        expect(soft.controller.effectiveFinAtSeconds, 360);
        expect(soft.controller.effectiveMaxAtSeconds, 420);

        soft.clock.advance(const Duration(seconds: 359));
        soft.controller.tick();
        expect(soft.call.sent, isEmpty);

        soft.clock.advance(const Duration(seconds: 1));
        soft.controller.tick();
        expect(soft.call.sent, [CallTexts.sendEnd]);

        await _pumpControllerUntil(
          tester,
          soft.controller,
          soft.clock,
          () => soft.controller.state == CallState.done,
        );
        expect(soft.controller.state, CallState.done);
        expect(soft.controller.why, 'fin');
        soft.dispose();

        final hard = await _createMultiCallHarness(
          tester,
          callId: 'cocina_long',
          stub: {'manual', 'nofin'},
        );
        hard.clock.advance(const Duration(seconds: 419));
        hard.controller.tick();
        expect(hard.call.sent, [CallTexts.sendEnd]);
        expect(hard.controller.state, isNot(CallState.done));

        hard.clock.advance(const Duration(seconds: 1));
        hard.controller.tick();
        expect(hard.controller.state, CallState.done);
        expect(hard.controller.why, 'max');
        expect(hard.call.ended, isTrue);
        hard.dispose();
      },
    );

    testWidgets('clamping minutes < 1 to 1 (120 s soft, 180 s hard)', (
      tester,
    ) async {
      final soft = await _createMultiCallHarness(
        tester,
        callId: 'cocina_zero',
        stub: {'manual'},
        withYou: true,
      );
      expect(soft.controller.effectiveFinAtSeconds, 120);
      expect(soft.controller.effectiveMaxAtSeconds, 180);

      soft.clock.advance(const Duration(seconds: 119));
      soft.controller.tick();
      expect(soft.call.sent, isEmpty);

      soft.clock.advance(const Duration(seconds: 1));
      soft.controller.tick();
      expect(soft.call.sent, [CallTexts.sendEnd]);

      await _pumpControllerUntil(
        tester,
        soft.controller,
        soft.clock,
        () => soft.controller.state == CallState.done,
      );
      expect(soft.controller.state, CallState.done);
      expect(soft.controller.why, 'fin');
      soft.dispose();

      final hard = await _createMultiCallHarness(
        tester,
        callId: 'cocina_zero',
        stub: {'manual', 'nofin'},
      );
      hard.clock.advance(const Duration(seconds: 179));
      hard.controller.tick();
      expect(hard.call.sent, [CallTexts.sendEnd]);
      expect(hard.controller.state, isNot(CallState.done));

      hard.clock.advance(const Duration(seconds: 1));
      hard.controller.tick();
      expect(hard.controller.state, CallState.done);
      expect(hard.controller.why, 'max');
      hard.dispose();
    });
  });

  group('the tap and what it starts', () {
    testWidgets(
      'connecting: shows at once, label Calling…; the call is started once, from the tap, the lock is on',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        expect(c.label, 'Start call');
        expect(c.busy, isFalse);
        c.start();
        c.start(); // a second tap does nothing
        expect(c.state, CallState.connecting);
        expect(c.label, 'Calling…');
        expect(c.busy, isTrue);
        await tester.pump();
        expect(rig.call.starts, 1);
        rig.dispose();
      },
    );

    testWidgets('the tap stops every other sound before the microphone opens', (
      tester,
    ) async {
      final rig = await opened(stub: {'manual'});
      rig.controller.start();
      await tester.pump();
      expect(rig.clips.stops, 1);
      expect(rig.clips.loops, [('rain', false)]);
      rig.dispose();
    });

    testWidgets(
      'variables: place, job, minutes 5, opening; words_open = every place word of La casa (50, in the list order); words_heard empty; the six variables, no more',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        rig.controller.start();
        await tester.pump();
        final v = rig.call.variables!;
        expect(v.keys.toSet(), {
          'place',
          'job',
          'words_open',
          'words_heard',
          'minutes',
          'opening',
        });
        expect(v['place'], 'La casa');
        expect(v['minutes'], '5');
        expect(v['job'], startsWith('Say hello'));
        expect(v['opening'], isNotEmpty);
        expect(v['words_open']!.split(', '), rig.casaWords);
        expect(rig.casaWords.length, 50);
        expect(v['words_heard'], '');
        expect(rig.call.brief!.placeId, 'casa');
        rig.dispose();
      },
    );
  });

  group('the screen of the call, state by state', () {
    testWidgets(
      'danny: state, label Danny, the rings reach as far as his voice is loud; the timer shows 00:00 at the start',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        rig.call.go('connect');
        await rig.elapse(tester, 120);
        expect(c.state, CallState.danny);
        expect(c.label, 'Danny');
        expect(c.timerText, '00:00');
        rig.call.go('danny1');
        await rig.elapse(tester, 100);
        expect(c.dannyLine, '¡Hola! Soy Danny. ¿Cómo estás?');
        expect(c.lineMuted, isFalse);
        // 1.3 + min(1, .15 * 4) * .6
        expect(c.wave, closeTo(1.66, 1e-9));
        rig.dispose();
      },
    );

    testWidgets(
      'you: the ring thickness follows the microphone level (quiet 3 px, talking more than 5 px); the dots come after he went quiet for 0.6 s; every change of state shows within 200 ms',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1');
        await rig.elapse(tester, 2000);
        // within 200 ms of its cause
        rig.call.go('you1');
        await tester.pump();
        expect(c.state, CallState.you);
        expect(c.label, 'Your turn');
        expect(c.ring, 3);
        rig.call.go('talk1');
        await rig.elapse(tester, 500);
        expect(c.ring, greaterThan(5));
        rig.call.go('quiet1');
        final quietAt = rig.clock.now;
        await rig.until(tester, () => c.state == CallState.proc, maxMs: 3000);
        final after = rig.clock.now - quietAt;
        expect(c.label, 'One moment');
        expect(after, inInclusiveRange(550, 750));
        rig.call.go('heard1');
        await tester.pump();
        expect(c.heardLine, 'Hola. Bien, gracias.');
        rig.call.go('danny2');
        await tester.pump();
        expect(c.state, CallState.danny);
        rig.dispose();
      },
    );

    testWidgets(
      "show_picture('puerta') changes the picture; a key that is not a word of the place, or a word with no picture, is ignored",
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        expect(c.pictureWord, 'casa');
        expect(c.pictureShown, isTrue);
        c.start();
        await tester.pump();
        rig.call.go('connect');
        await rig.elapse(tester, 200);
        rig.call.emit(const Tool('show_picture', {'picture': 'zzz'}));
        rig.call.emit(const Tool('show_picture', {'picture': 'bizcocho'}));
        await rig.elapse(tester, 100);
        expect(c.pictureWord, 'casa');
        rig.call.emit(const Tool('show_picture', {'picture': 'Puerta'}));
        await rig.elapse(tester, 100);
        expect(c.pictureWord, 'puerta');
        expect(c.picturePair, isNotNull);
        // other names of the argument the old page took
        rig.call.emit(const Tool('show_picture', {'key': 'ventana'}));
        await rig.elapse(tester, 100);
        expect(c.pictureWord, 'ventana');
        // 'jugo' is a word of La casa and the sample course has no picture for it: the picture stays
        rig.call.emit(const Tool('show_picture', {'picture': 'jugo'}));
        await rig.elapse(tester, 100);
        expect(c.pictureWord, 'ventana');
        rig.dispose();
      },
    );
  });

  group('Help, the X and the ways out', () {
    testWidgets('Help sends (ayuda), says so, and the note goes after 5 s', (
      tester,
    ) async {
      final rig = await opened(stub: {'manual'});
      final c = rig.controller;
      c.start();
      await tester.pump();
      rig.call
        ..go('connect')
        ..go('danny1')
        ..go('you1');
      await rig.elapse(tester, 300);
      c.help();
      expect(rig.call.sent, [CallTexts.sendHelp]);
      expect(c.note, 'Danny will say it again, slowly.');
      expect(c.helpPressed, isTrue);
      await rig.elapse(tester, 650);
      expect(c.helpPressed, isFalse);
      expect(c.note, isNotEmpty);
      await rig.elapse(tester, 4500);
      expect(c.note, isEmpty);
      rig.dispose();
    });

    testWidgets("Help before the call is live does nothing", (tester) async {
      final rig = await opened(stub: {'manual'});
      final c = rig.controller;
      c.help();
      c.start();
      await tester.pump();
      c.help();
      expect(rig.call.sent, isEmpty);
      rig.dispose();
    });

    testWidgets(
      "the learner's 'Adiós.' at under a minute sends (fin) at once, after the Help message",
      (tester) async {
        final rig = await opened(stub: {'manual', 'nofin'});
        final c = rig.controller;
        final t0 = rig.clock.now;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await rig.elapse(tester, 1000);
        c.help();
        rig.call.emit(const Heard('Adiós.'));
        await tester.pump();
        expect(rig.call.sent, [CallTexts.sendHelp, CallTexts.sendEnd]);
        expect(rig.clock.now - t0, lessThan(60000));
        expect(c.ending, isTrue);
        expect(rig.call.ended, isFalse);
        rig.dispose();
      },
    );

    testWidgets(
      'the timer counts (mm:ss), and the X ends the live call with the summary: 1 min, the words said, the call ended, the lock released, the minutes counted',
      (tester) async {
        final rig = await opened(stub: {'manual', 'nofin'});
        final c = rig.controller;
        final before = rig.progress.minutes;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await rig.elapse(tester, 3200);
        expect(c.timerText, '00:03');
        rig.call.emit(const Heard('Hola. Bien, gracias.'));
        await tester.pump();
        c.closeX();
        expect(c.state, CallState.done);
        expect(c.summaryLine, '1 min · 3 words said');
        expect(c.said, ['hola', 'gracias', 'bien']);
        expect(c.why, 'x');
        expect(rig.call.ended, isTrue);
        expect(c.busy, isFalse);
        expect(rig.progress.minutes, greaterThan(before));
        expect(rig.progress.minutes - before, closeTo(3.2 / 60, 0.01));
        expect(rig.closes, 0, reason: 'the summary stays until Back to Hablar');
        c.close();
        expect(rig.closes, 1);
        expect(c.closed, isTrue);
        rig.dispose();
      },
    );

    testWidgets('the X ends it with "1 word said" in the singular', (
      tester,
    ) async {
      final rig = await opened(stub: {'manual'});
      final c = rig.controller;
      c.start();
      await tester.pump();
      rig.call
        ..go('connect')
        ..go('danny1')
        ..go('you1');
      await rig.elapse(tester, 500);
      rig.call.emit(const Heard('Hola.'));
      await tester.pump();
      c.closeX();
      expect(c.summaryLine, '1 min · 1 word said');
      rig.dispose();
    });

    testWidgets(
      'X before the call starts closes the screen; the lock is free; the call can be opened again',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        c.closeX();
        expect(c.closed, isTrue);
        expect(rig.closes, 1);
        expect(c.busy, isFalse);
        expect(rig.call.starts, 0);
        // "the call can be opened again": a new screen, a new controller, idle
        rig.controller = rig.newController()..open();
        expect(rig.controller.state, CallState.idle);
        expect(rig.controller.closed, isFalse);
        rig.dispose();
      },
    );

    testWidgets(
      'X while calling: hang up before it picks up; the screen is gone, the lock free, the late answer is ended at once and nothing shows',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        expect(c.state, CallState.connecting);
        expect(c.busy, isTrue);
        c.closeX();
        expect(c.closed, isTrue);
        expect(rig.closes, 1);
        expect(c.busy, isFalse);
        rig.call.go('connect'); // the late answer
        await rig.elapse(tester, 300);
        expect(rig.call.ended, isTrue);
        expect(
          c.state,
          CallState.connecting,
          reason: 'nothing shows after the X',
        );
        expect(c.ticking, isFalse);
        rig.dispose();
      },
    );

    testWidgets(
      'Danny ends the call: summary, why=disc, lock free; a second tap on the disc did nothing',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1');
        await rig.elapse(tester, 300);
        rig.call.go('end');
        await rig.elapse(tester, 100);
        expect(rig.call.starts, 1);
        expect(c.state, CallState.done);
        expect(c.why, 'disc');
        expect(c.busy, isFalse);
        expect(c.ticking, isFalse);
        rig.dispose();
      },
    );

    testWidgets(
      'pagehide while live: ends the session, clears the timers, frees the lock, counts the minutes',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        final before = rig.progress.minutes;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1');
        await rig.elapse(tester, 1200);
        c.pageHide();
        expect(rig.call.ended, isTrue);
        expect(c.busy, isFalse);
        expect(c.ticking, isFalse);
        expect(rig.progress.minutes, greaterThan(before));
        // no timers of the call left: nothing moves any more
        final saves = rig.progress.saves;
        await rig.elapse(tester, 20000);
        expect(rig.progress.saves, saves);
        expect(rig.call.sent, isEmpty);
        rig.dispose();
      },
    );

    testWidgets('leaving the screen in a live call does what pagehide did', (
      tester,
    ) async {
      final rig = await opened(stub: {'manual'});
      final c = rig.controller;
      c.start();
      await tester.pump();
      rig.call
        ..go('connect')
        ..go('danny1');
      await rig.elapse(tester, 1200);
      c.leave();
      expect(rig.call.ended, isTrue);
      expect(rig.progress.minutes, greaterThan(0));
      rig.dispose();
    });
  });

  group('the errors', () {
    testWidgets(
      'refused microphone: one plain line and the X; the X closes it, the lock is free',
      (tester) async {
        final rig = await opened(stub: {'mic'});
        final c = rig.controller;
        c.start();
        await rig.until(tester, () => c.state == CallState.err, maxMs: 3000);
        expect(
          c.errorLine,
          'The microphone is off. Allow it in your browser to call.',
        );
        expect(c.busy, isFalse);
        c.closeX();
        expect(c.closed, isTrue);
        expect(rig.closes, 1);
        rig.dispose();
      },
    );

    for (final e in {
      CallStartFailure.dailyLimit: (SpeakWording.callsDoneToday),
      CallStartFailure.authRequired: (SpeakWording.callsNotOpenForYou),
      CallStartFailure.serviceBusy: (SpeakWording.partnerBusy),
    }.entries) {
      testWidgets('${e.key}: the calm line and the back button, no retry', (
        tester,
      ) async {
        final rig = await CallRig.create(
          stub: {'manual'},
          startError: CallStartError(e.key, 'refused'),
        );
        final c = rig.controller..open();
        c.start();
        await rig.until(tester, () => c.state == CallState.err, maxMs: 3000);
        expect(c.errorLine, e.value(rig.course.language.partnerName));
        expect(c.errorBack, isTrue);
        expect(c.busy, isFalse);
        expect(rig.call.starts, 1);
        await rig.elapse(tester, 2000);
        expect(rig.call.starts, 1);
        c.closeX();
        expect(c.closed, isTrue);
        rig.dispose();
      });
    }

    testWidgets('a generic failed start has no back button', (tester) async {
      final rig = await CallRig.create(
        stub: {'manual'},
        startError: const CallStartError(CallStartFailure.failed, 'nope'),
      );
      final c = rig.controller..open();
      c.start();
      await rig.until(tester, () => c.state == CallState.err, maxMs: 3000);
      expect(c.errorLine, CallTexts.notStarted);
      expect(c.errorBack, isFalse);
      rig.dispose();
    });

    testWidgets('failed start: a plain line', (tester) async {
      final rig = await opened(stub: {'fail'});
      final c = rig.controller;
      c.start();
      await rig.until(tester, () => c.state == CallState.err, maxMs: 3000);
      expect(
        c.errorLine,
        'The call did not start. Check your connection and try again.',
      );
      expect(c.busy, isFalse);
      c.closeX();
      expect(rig.closes, 1);
      rig.dispose();
    });

    testWidgets(
      'without the library: the tap gives "The voice part did not load. Check your connection and try again.", the X closes, the lock is free',
      (tester) async {
        final rig = await CallRig.create(
          stub: {'manual'},
          startError: Exception(
            'LibraryError: The voice library did not load.',
          ),
        );
        final c = rig.controller..open();
        c.start();
        await rig.until(tester, () => c.state == CallState.err, maxMs: 3000);
        expect(
          c.errorLine,
          'The voice part did not load. Check your connection and try again.',
        );
        expect(c.busy, isFalse);
        c.closeX();
        expect(c.closed, isTrue);
        rig.dispose();
      },
    );

    testWidgets('the place has no stories to read: the call does not start', (
      tester,
    ) async {
      // llamada.js: palabrasDe gives nothing (no story can be read): "The call did not start..."
      final rig = await CallRig.create(stub: {'manual'});
      rig.course.readable = false;
      final c = rig.controller..open();
      c.start();
      await tester.pump();
      await tester.pump();
      expect(c.state, CallState.err);
      expect(
        c.errorLine,
        'The call did not start. Check your connection and try again.',
      );
      expect(rig.call.starts, 0);
      expect(c.busy, isFalse);
      rig.dispose();
    });

    testWidgets(
      'the connection drops before it connects: the microphone line when the error says so, else the plain one',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        rig.call.emit(const CallError('Permission denied by the browser'));
        rig.call.emit(const Ended('user'));
        await tester.pump();
        expect(c.state, CallState.err);
        expect(
          c.errorLine,
          'The microphone is off. Allow it in your browser to call.',
        );
        final rig2 = await opened(stub: {'manual'});
        final c2 = rig2.controller;
        c2.start();
        await tester.pump();
        rig2.call.emit(const CallError('socket closed'));
        rig2.call.emit(const Ended('agent'));
        await tester.pump();
        expect(
          c2.errorLine,
          'The call did not start. Check your connection and try again.',
        );
        rig.dispose();
        rig2.dispose();
      },
    );
  });

  group('the words said, the minutes', () {
    testWidgets(
      'mouth records saved: each of the 7 matched words 0/0 -> 1/1, nothing else recorded, ms given',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        final before = rig.progress.minutes;
        for (final w in stubWords) {
          expect(rig.progress.word(w)?.mouth.n ?? 0, 0);
        }
        c.start();
        await rig.until(tester, () => c.state == CallState.done);
        final calls = rig.progress.answers;
        expect(calls.length, 7);
        expect([for (final a in calls) a[0]], stubWords);
        expect(calls.every((a) => a[1] == 'mouth' && a[2] == true), isTrue);
        expect(calls.every((a) => a[3] == null || a[3] is int), isTrue);
        for (final w in stubWords) {
          final m = rig.progress.word(w)!.mouth;
          expect([m.n, m.bien], [1, 1]);
        }
        // minutes listened went up with the call
        expect(rig.progress.minutes, greaterThan(before));
        rig.dispose();
      },
    );

    testWidgets(
      'a speaking turn is open when the line comes: ms is how long he took to start speaking',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1');
        await rig.elapse(tester, 500);
        rig.call.go('you1');
        await rig.elapse(tester, 300);
        rig.call.go('talk1');
        await rig.elapse(tester, 300);
        rig.call.go('quiet1');
        await rig.elapse(tester, 1000);
        rig.call.emit(const Heard('gracias'));
        await tester.pump();
        // the turn began at you1; he was loud from the next 50 ms step after talk1 (300 ms on)
        expect(rig.progress.answers, [
          ['gracias', 'mouth', true, 300],
        ]);
        rig.dispose();
      },
    );

    testWidgets('our own (ayuda) and (fin) coming back are not his words', (
      tester,
    ) async {
      final rig = await opened(stub: {'manual'});
      final c = rig.controller;
      c.start();
      await tester.pump();
      rig.call
        ..go('connect')
        ..go('danny1');
      await rig.elapse(tester, 300);
      rig.call.emit(const Heard('(ayuda)'));
      rig.call.emit(const Heard('(fin) hola'));
      rig.call.emit(const Heard('  (casa)'));
      await tester.pump();
      expect(rig.progress.answers, isEmpty);
      expect(c.heardLine, '');
      rig.dispose();
    });

    testWidgets(
      'natural finish adds learning minutes and never marks a streak day',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        rig.clock.advance(const Duration(days: 2));
        final before = rig.progress.minutes;
        final today = DateTime.fromMillisecondsSinceEpoch(rig.clock.nowMs());
        expect(rig.progress.streak, 0);
        expect(rig.progress.minutesOn(today), 0);

        c.start();
        await rig.until(tester, () => c.state == CallState.done);

        expect(rig.progress.minutes, greaterThan(before));
        expect(
          rig.progress.minutesOn(today),
          closeTo(rig.progress.minutes - before, 1e-9),
        );
        expect(rig.progress.streak, 0);
        rig.dispose();
      },
    );

    testWidgets(
      'closing a live call via X or pageHide adds learning minutes and never marks a streak day',
      (tester) async {
        // Subcase A: closeX
        final xRig = await opened(stub: {'manual', 'nofin'});
        final xCtrl = xRig.controller;
        xRig.clock.advance(const Duration(days: 2));
        final xBefore = xRig.progress.minutes;
        final xToday = DateTime.fromMillisecondsSinceEpoch(xRig.clock.nowMs());
        expect(xRig.progress.streak, 0);
        xCtrl.start();
        await tester.pump();
        xRig.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await xRig.elapse(tester, 3200);
        xCtrl.closeX();
        expect(xRig.progress.minutes - xBefore, closeTo(3.2 / 60, 0.01));
        expect(xRig.progress.minutesOn(xToday), closeTo(3.2 / 60, 0.01));
        expect(xRig.progress.streak, 0);
        xRig.dispose();

        // Subcase B: pageHide
        final hideRig = await opened(stub: {'manual'});
        final hideCtrl = hideRig.controller;
        hideRig.clock.advance(const Duration(days: 2));
        final hideBefore = hideRig.progress.minutes;
        final hideToday = DateTime.fromMillisecondsSinceEpoch(
          hideRig.clock.nowMs(),
        );
        expect(hideRig.progress.streak, 0);
        hideCtrl.start();
        await tester.pump();
        hideRig.call
          ..go('connect')
          ..go('danny1');
        await hideRig.elapse(tester, 1200);
        hideCtrl.pageHide();
        expect(hideRig.progress.minutes - hideBefore, closeTo(1.2 / 60, 0.01));
        expect(hideRig.progress.minutesOn(hideToday), closeTo(1.2 / 60, 0.01));
        expect(hideRig.progress.streak, 0);
        hideRig.dispose();
      },
    );
  });

  group('call completion persistence and live-readiness gating', () {
    testWidgets(
      'natural finish calls progress.markCallDone and persists across export/import',
      (tester) async {
        final rig = await opened();
        final c = rig.controller;
        expect(rig.progress.callDone('casa'), isFalse);
        c.start();
        await rig.until(tester, () => c.state == CallState.done);
        expect(c.why, 'fin');
        expect(rig.progress.callDone('casa'), isTrue);

        final restored = FakeProgressStore(json: rig.progress.export());
        expect(restored.callDone('casa'), isTrue);
        rig.dispose();
      },
    );

    testWidgets(
      'ending a live call with X after a learner turn marks the call done; mid-call drop after Heard marks done; instant X, drop without Heard, abort, and failed start do not',
      (tester) async {
        // X after a learner turn (Heard transcript) marks the call done.
        final engaged = await opened(stub: {'manual'});
        engaged.controller.start();
        await tester.pump();
        engaged.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await engaged.elapse(tester, 200);
        engaged.call.emit(const Heard('Hola.'));
        await tester.pump();
        engaged.controller.closeX();
        expect(engaged.controller.state, CallState.done);
        expect(engaged.controller.why, 'x');
        expect(engaged.progress.callDone('casa'), isTrue);
        engaged.dispose();

        // X after mic speech onset (_Turn.spoke) also marks the call done.
        final spokeMic = await opened(stub: {'manual'});
        spokeMic.controller.start();
        await tester.pump();
        spokeMic.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await spokeMic.elapse(tester, 100);
        spokeMic.call.go('talk1');
        await spokeMic.elapse(tester, 200);
        spokeMic.controller.closeX();
        expect(spokeMic.controller.why, 'x');
        expect(spokeMic.progress.callDone('casa'), isTrue);
        spokeMic.dispose();

        // Instant X ~200 ms after connect with zero learner turns does NOT mark done.
        final instantX = await opened(stub: {'manual'});
        instantX.controller.start();
        await tester.pump();
        instantX.call
          ..go('connect')
          ..go('danny1');
        await instantX.elapse(tester, 200);
        instantX.controller.closeX();
        expect(instantX.controller.state, CallState.done);
        expect(instantX.controller.why, 'x');
        expect(instantX.progress.callDone('casa'), isFalse);
        instantX.dispose();

        // Mid-call session error + disconnect (why == 'disc') after Heard
        // marks the call done and records disconnectReason.
        final dropped = await opened(stub: {'manual'});
        dropped.controller.start();
        await tester.pump();
        dropped.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await dropped.elapse(tester, 200);
        dropped.call.emit(const Heard('Hola.'));
        await tester.pump();
        dropped.call.emit(const CallError('socket closed'));
        dropped.call.emit(const Ended('agent'));
        await tester.pump();
        expect(dropped.controller.state, CallState.done);
        expect(dropped.controller.why, 'disc');
        expect(dropped.controller.disconnectReason, 'agent');
        expect(dropped.progress.callDone('casa'), isTrue);
        dropped.dispose();

        // Aborting before connect does NOT mark done.
        final aborted = await opened(stub: {'manual'});
        aborted.controller.start();
        await tester.pump();
        aborted.controller.closeX();
        expect(aborted.progress.callDone('casa'), isFalse);
        aborted.dispose();

        // Failed start does NOT mark done.
        final failed = await opened(stub: {'mic'});
        failed.controller.start();
        await failed.until(
          tester,
          () => failed.controller.state == CallState.err,
          maxMs: 3000,
        );
        expect(failed.progress.callDone('casa'), isFalse);
        failed.dispose();
      },
    );

    testWidgets('explicit callId marks only that callId done in CallsCatalog', (
      tester,
    ) async {
      final course = _MultiCallCourse();
      await course.load();
      final clock = FakeClock();
      final progress = RecordingProgress(clock: clock);
      for (final id
          in course.places.firstWhere((p) => p.id == 'cocina').stories) {
        progress.storyFinished(StoryResult(id: id));
      }
      final call = ScriptedCall(stub: {'manual'});
      final controller = CallController(
        session: call,
        clock: clock,
        course: course,
        progress: progress,
        placeId: 'cocina',
        callId: 'cocina_tomar',
      )..open();
      controller.start();
      await tester.pump();
      call
        ..go('connect')
        ..go('danny1')
        ..go('you1');
      clock.advance(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      controller.tick();
      call.emit(const Heard('Quiero agua.'));
      await tester.pump();
      controller.finish('fin');
      expect(progress.callDone('cocina_tomar'), isTrue);
      expect(progress.callDone('cocina_main'), isFalse);
      controller.dispose();
      call.dispose();
    });

    test('isCallBriefLive and resolveCallBrief reject empty or whitespace openings', () async {
      final course = _MultiCallCourse();
      await course.load();
      expect(
        isCallBriefLive(
          CallBrief(
            id: 'empty',
            placeId: 'casa',
            minutes: 2,
            job: 'Job',
            opening: '',
          ),
        ),
        isFalse,
      );
      expect(
        isCallBriefLive(
          CallBrief(
            id: 'blank',
            placeId: 'casa',
            minutes: 2,
            job: 'Job',
            opening: '   \n\t  ',
          ),
        ),
        isFalse,
      );
      expect(
        resolveCallBrief(course, 'cocina', 'cocina_tomar')?.id,
        'cocina_tomar',
      );
      expect(resolveCallBrief(course, 'cocina', 'cocina_unauthored'), isNull);
      expect(resolveCallBrief(course, 'parque'), isNull);
    });
  });

  group('T07-03: dropped-call completion & disconnectReason', () {
    testWidgets(
      'Ended(error) and Ended(agent) after Heard mark call done and record disconnectReason',
      (tester) async {
        for (final reason in ['error', 'agent']) {
          final rig = await opened(stub: {'manual'});
          final c = rig.controller;
          c.start();
          await tester.pump();
          rig.call
            ..go('connect')
            ..go('danny1')
            ..go('you1');
          await rig.elapse(tester, 200);
          rig.call.emit(const Heard('Hola.'));
          await tester.pump();
          rig.call.emit(Ended(reason));
          await tester.pump();
          expect(c.state, CallState.done);
          expect(c.why, 'disc');
          expect(c.disconnectReason, reason);
          expect(rig.progress.callDone('casa'), isTrue);
          rig.dispose();
        }
      },
    );

    testWidgets(
      'transport drop with zero Heard (including mic-onset-only and synthetic (ayuda)-only) does NOT mark call done',
      (tester) async {
        // 1. Mic onset only (no Heard)
        final micOnly = await opened(stub: {'manual'});
        micOnly.controller.start();
        await tester.pump();
        micOnly.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await micOnly.elapse(tester, 100);
        micOnly.call.go('talk1');
        await micOnly.elapse(tester, 200);
        micOnly.call.emit(const Ended('error'));
        await tester.pump();
        expect(micOnly.controller.state, CallState.done);
        expect(micOnly.controller.why, 'disc');
        expect(micOnly.controller.disconnectReason, 'error');
        expect(micOnly.progress.callDone('casa'), isFalse);
        micOnly.dispose();

        // 2. Synthetic (ayuda) only (no real learner Heard)
        final ayudaOnly = await opened(stub: {'manual'});
        ayudaOnly.controller.start();
        await tester.pump();
        ayudaOnly.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await ayudaOnly.elapse(tester, 100);
        ayudaOnly.call.emit(const Heard('(ayuda)'));
        ayudaOnly.call.emit(const Ended(''));
        await tester.pump();
        expect(ayudaOnly.controller.state, CallState.done);
        expect(ayudaOnly.controller.why, 'disc');
        expect(ayudaOnly.controller.disconnectReason, isNull);
        expect(ayudaOnly.progress.callDone('casa'), isFalse);
        ayudaOnly.dispose();
      },
    );
  });

  group('T07-26: handshake deadline', () {
    testWidgets(
      'controller times out after handshakeTimeoutMs when Connected never arrives after start',
      (tester) async {
        final rig = await opened(stub: {'manual'});
        final c = rig.controller;
        c.start();
        expect(c.ticking, isTrue);
        expect(c.busy, isTrue);
        await tester.pump();

        await rig.elapse(tester, handshakeTimeoutMs - 50);
        expect(c.state, CallState.connecting);
        expect(c.ticking, isTrue);

        await rig.elapse(tester, 50);
        expect(c.state, CallState.err);
        expect(c.errorLine, CallTexts.handshakeTimedOut);
        expect(c.errorBack, isTrue);
        expect(rig.call.ended, isTrue);
        expect(c.ticking, isFalse);
        expect(c.busy, isFalse);

        // Late Connected() is ignored after timeout.
        rig.call.go('connect');
        await tester.pump();
        expect(c.state, CallState.err);
        rig.dispose();
      },
    );

    testWidgets(
      'controller times out when session.start hangs and cancels cleanly when Connected arrives before deadline',
      (tester) async {
        // 1. session.start hangs
        final hangingCall = _HangingCallSession();
        final clock1 = FakeClock();
        final course1 = FixtureCourse();
        await course1.load();
        final progress1 = RecordingProgress(clock: clock1);
        for (final id in course1.places.first.stories) {
          progress1.storyFinished(StoryResult(id: id));
        }
        final c1 = CallController(
          session: hangingCall,
          clock: clock1,
          course: course1,
          progress: progress1,
          placeId: 'casa',
        )..open();
        c1.start();
        await tester.pump();
        expect(c1.ticking, isTrue);

        clock1.advance(const Duration(milliseconds: handshakeTimeoutMs));
        c1.tick();
        await tester.pump();
        expect(c1.state, CallState.err);
        expect(c1.errorLine, CallTexts.handshakeTimedOut);
        expect(c1.errorBack, isTrue);
        expect(hangingCall.endedCalls, 1);
        expect(c1.ticking, isFalse);
        expect(c1.busy, isFalse);
        c1.dispose();

        // 2. Connected arrives before deadline: deadline cancelled cleanly
        final rig = await opened(stub: {'manual'});
        final c2 = rig.controller;
        c2.start();
        await tester.pump();
        await rig.elapse(tester, 1000);
        rig.call.go('connect');
        await tester.pump();
        expect(c2.state, CallState.danny);
        await rig.elapse(tester, handshakeTimeoutMs + 1000);
        expect(c2.state, CallState.danny);
        rig.dispose();
      },
    );
  });

  group('T07-10: honest empty-vocabulary error', () {
    testWidgets(
      'empty focus_words, empty place stories, and mismatched place show CallTexts.noCallWords with errorBack=true while read failure shows CallTexts.notStarted',
      (tester) async {
        for (final mode in [
          _VocabMode.emptyFocusWords,
          _VocabMode.emptyPlaceStories,
          _VocabMode.mismatchedPlace,
        ]) {
          final course = _VocabCourse(mode);
          await course.load();
          course.overrideStories = true;
          final clock = FakeClock();
          final progress = RecordingProgress(clock: clock);
          for (final id in course.places.first.stories) {
            progress.storyFinished(StoryResult(id: id));
          }
          // When place has 0 stories, unlock check blocks; use a place with 1 story for empty/mismatch,
          // and test emptyPlaceStories via loadPlaceCallWords directly as well.
          if (mode == _VocabMode.emptyPlaceStories) {
            final res = await loadPlaceCallWords(course, course.places.first);
            expect(res.words, isEmpty);
            expect(res.readFailed, isFalse);
            continue;
          }
          final call = ScriptedCall(stub: {'manual'});
          final c = CallController(
            session: call,
            clock: clock,
            course: course,
            progress: progress,
            placeId: 'casa',
          )..open();
          await c.start();
          expect(c.state, CallState.err, reason: '$mode');
          expect(c.errorLine, CallTexts.noCallWords, reason: '$mode');
          expect(c.errorLine, isNot(contains('Check your connection')));
          expect(c.errorBack, isTrue, reason: '$mode');
          expect(call.starts, 0);
          c.dispose();
          call.dispose();
        }
      },
    );
  });

  group('T07-16: direct-route unlock threshold enforcement', () {
    testWidgets(
      'locked main call (0 or 10/11 stories) and locked short call block start() and open in calm error state',
      (tester) async {
        for (final count in [0, 10]) {
          final rig = await CallRig.create(casa: count, stub: {'manual'});
          final c = rig.controller;
          expect(c.unlocked, isFalse);
          expect(c.available, isFalse);
          c.open();
          expect(c.state, CallState.err);
          expect(c.errorBack, isTrue);
          expect(
            c.errorLine,
            SpeakWording.callOpensWhenYouFinish(
              'De visita en la casa',
              'La casa',
            ),
          );
          await c.start();
          expect(rig.call.starts, 0);
          rig.dispose();
        }

        // Start called directly without open() on locked controller also blocked
        final unopen = await CallRig.create(casa: 0, stub: {'manual'});
        await unopen.controller.start();
        expect(unopen.call.starts, 0);
        unopen.dispose();

        // Locked short call (cocina_tomar requires 3 stories in 9-story place)
        final course = _MultiCallCourse();
        await course.load();
        final clock = FakeClock();
        final progress = RecordingProgress(clock: clock);
        final call = ScriptedCall(stub: {'manual'});
        final shortLocked = CallController(
          session: call,
          clock: clock,
          course: course,
          progress: progress,
          placeId: 'cocina',
          callId: 'cocina_tomar',
        );
        expect(shortLocked.unlocked, isFalse);
        expect(shortLocked.available, isFalse);
        shortLocked.open();
        expect(shortLocked.state, CallState.err);
        expect(shortLocked.errorBack, isTrue);
        expect(
          shortLocked.errorLine,
          contains('¿Qué quieres tomar? opens after story'),
        );
        await shortLocked.start();
        expect(call.starts, 0);
        shortLocked.dispose();
        call.dispose();
      },
    );
  });

  group('I7: calm last-minute warning before cutoff', () {
    testWidgets(
      '6:00 warning on 5-min call, Help-note restoration, and 3:00 warning on 2-min call',
      (tester) async {
        final rig = await opened(stub: {'manual', 'nofin'});
        final c = rig.controller;
        expect(c.warningAtSeconds, 360);
        c.start();
        await tester.pump();
        rig.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await rig.elapse(tester, 100);

        rig.clock.advance(const Duration(seconds: 359));
        c.tick();
        expect(c.lastMinuteWarning, isFalse);
        expect(c.note, isEmpty);

        rig.clock.advance(const Duration(seconds: 1));
        c.tick();
        expect(c.lastMinuteWarning, isTrue);
        expect(c.note, SpeakWording.callLastMinuteNote);

        // Help overrides note temporarily, then restores last-minute note after 5 s
        c.help();
        expect(c.note, CallTexts.helpNoteFor('Danny'));
        rig.clock.advance(const Duration(seconds: 5));
        c.tick();
        expect(c.note, SpeakWording.callLastMinuteNote);
        rig.dispose();

        // 2-minute call: warningAtSeconds == 180 (3:00 before 4:00 max)
        final h = await _createMultiCallHarness(
          tester,
          callId: 'cocina_tomar',
          stub: {'manual', 'nofin'},
        );
        expect(h.controller.warningAtSeconds, 180);
        h.clock.advance(const Duration(seconds: 179));
        h.controller.tick();
        expect(h.controller.lastMinuteWarning, isFalse);

        h.clock.advance(const Duration(seconds: 1));
        h.controller.tick();
        expect(h.controller.lastMinuteWarning, isTrue);
        expect(h.controller.note, SpeakWording.callLastMinuteNote);
        h.dispose();
      },
    );
  });
}

Future<void> _pumpControllerUntil(
  WidgetTester tester,
  CallController controller,
  FakeClock clock,
  bool Function() done, {
  int maxMs = 10000,
  int stepMs = 50,
}) async {
  var elapsed = 0;
  while (!done() && elapsed < maxMs) {
    clock.advance(Duration(milliseconds: stepMs));
    await tester.pump(Duration(milliseconds: stepMs));
    if (controller.ticking) controller.tick();
    elapsed += stepMs;
  }
}

class _MultiCallHarness {
  _MultiCallHarness({
    required this.clock,
    required this.call,
    required this.controller,
  });

  final FakeClock clock;
  final ScriptedCall call;
  final CallController controller;

  void dispose() {
    controller.dispose();
    call.dispose();
  }
}

Future<_MultiCallHarness> _createMultiCallHarness(
  WidgetTester tester, {
  required String callId,
  required Set<String> stub,
  bool withYou = false,
}) async {
  final course = _MultiCallCourse();
  await course.load();
  final clock = FakeClock();
  final progress = RecordingProgress(clock: clock);
  for (final id in course.places.firstWhere((p) => p.id == 'cocina').stories) {
    progress.storyFinished(StoryResult(id: id));
  }
  final call = ScriptedCall(stub: stub);
  final controller = CallController(
    session: call,
    clock: clock,
    course: course,
    progress: progress,
    placeId: 'cocina',
    callId: callId,
  )..open();
  controller.start();
  await tester.pump();
  call
    ..go('connect')
    ..go('danny1');
  if (withYou) call.go('you1');
  await tester.pump();
  controller.tick();
  return _MultiCallHarness(clock: clock, call: call, controller: controller);
}

class _MultiCallCourse extends FixtureCourse implements CallsCatalog {
  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (places.any((p) => p.id == 'cocina' && p.stories.contains(id))) {
      return const {
        'place': 'La cocina',
        'focus_words': ['agua', 'jugo'],
      };
    }
    return super.story(id);
  }

  final Map<String, List<CallBrief>> _calls = {
    'cocina': [
      CallBrief(
        id: 'cocina_tomar',
        placeId: 'cocina',
        title: '¿Qué quieres tomar?',
        jobEn: 'Say what you want to drink.',
        minutes: 2,
        job: 'Ask for a drink.',
        opening: '¡Hola! ¿Qué quieres tomar?',
        isMain: false,
      ),
      CallBrief(
        id: 'cocina_unauthored',
        placeId: 'cocina',
        title: '¿Qué te gusta comer?',
        jobEn: 'Say what you like.',
        minutes: 2,
        job: 'Say what you like.',
        opening: '   ',
        isMain: false,
      ),
      CallBrief(
        id: 'cocina_main',
        placeId: 'cocina',
        title: 'Tengo hambre',
        jobEn: 'Order food.',
        minutes: 5,
        job: 'Order food.',
        opening: '¡Hola! ¿Tienes hambre?',
        isMain: true,
      ),
      CallBrief(
        id: 'cocina_long',
        placeId: 'cocina',
        title: 'En la cocina',
        jobEn: 'Talk about cooking.',
        minutes: 6,
        job: 'Cook together.',
        opening: '¡Hola! ¿Qué cocinamos hoy?',
        isMain: false,
      ),
      CallBrief(
        id: 'cocina_zero',
        placeId: 'cocina',
        title: 'Saludo',
        jobEn: 'Say hello.',
        minutes: 0,
        job: 'Quick hello.',
        opening: '¡Hola!',
        isMain: false,
      ),
    ],
    'parque': [
      CallBrief(
        id: 'parque_main',
        placeId: 'parque',
        title: 'El perro en el parque',
        jobEn: 'Talk about the park.',
        minutes: 5,
        job: 'Talk about the park.',
        opening: '',
        isMain: true,
      ),
    ],
  };

  @override
  List<CallBrief> callsFor(String placeId) => _calls[placeId] ?? const [];

  @override
  CallBrief? callFor(String placeId) {
    final list = callsFor(placeId);
    for (final c in list) {
      if (c.isMain) return c;
    }
    return list.isEmpty ? null : list.first;
  }
}

class _HangingCallSession extends ScriptedCall {
  _HangingCallSession() : super(stub: const {'manual'});
  int endedCalls = 0;

  @override
  Future<void> start(CallBrief brief, Map<String, String> variables) {
    starts++;
    return Completer<void>().future;
  }

  @override
  Future<void> end() {
    endedCalls++;
    return super.end();
  }
}

enum _VocabMode { emptyFocusWords, emptyPlaceStories, mismatchedPlace }

class _VocabCourse extends FixtureCourse {
  _VocabCourse(this.mode);
  final _VocabMode mode;
  bool overrideStories = false;

  @override
  List<Place> get places {
    if (overrideStories && mode == _VocabMode.emptyPlaceStories) {
      final first = super.places.first;
      return [
        Place(
          id: first.id,
          n: first.n,
          name: first.name,
          en: first.en,
          stories: const [],
        ),
        ...super.places.skip(1),
      ];
    }
    return super.places;
  }

  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (!overrideStories) return super.story(id);
    switch (mode) {
      case _VocabMode.emptyFocusWords:
        return const {'place': 'La casa', 'focus_words': <String>[]};
      case _VocabMode.emptyPlaceStories:
        return const {'place': 'La casa', 'focus_words': <String>[]};
      case _VocabMode.mismatchedPlace:
        return const {
          'place': 'El parque',
          'focus_words': ['perro'],
        };
    }
  }
}
