import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/speech/plugin_errors.dart';
import 'package:coqui_platform/src/speech/recognition.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/dev_speech.dart';

/// A recogniser that keeps what it was set to and lets the test fire its events.
class FakeRecognizer implements Recognizer {
  final Map<String, Object> set = {};
  final List<String> calls = [];
  void Function()? speechstart,
      speechend,
      audioend,
      audiostart,
      attemptstart,
      end;
  void Function(List<String>, double?)? result;
  void Function(String?)? error;
  bool throwOnStart = false;

  @override
  set lang(String v) => set['lang'] = v;
  @override
  set interimResults(bool v) => set['interimResults'] = v;
  @override
  set maxAlternatives(int v) => set['maxAlternatives'] = v;
  @override
  set continuous(bool v) => set['continuous'] = v;
  @override
  set onspeechstart(void Function()? f) => speechstart = f;
  @override
  set onspeechend(void Function()? f) => speechend = f;
  @override
  set onaudioend(void Function()? f) => audioend = f;
  @override
  set onaudiostart(void Function()? f) => audiostart = f;
  @override
  set onattemptstart(void Function()? f) => attemptstart = f;
  @override
  set onresult(void Function(List<String>, double?)? f) => result = f;
  @override
  set onerror(void Function(String?)? f) => error = f;
  @override
  set onend(void Function()? f) => end = f;

  @override
  void start() {
    calls.add('start');
    if (throwOnStart) throw StateError('no');
  }

  @override
  void stop() => calls.add('stop');

  @override
  void abort() => calls.add('abort');
}

/// A latch that counts how often it is set.
class _CountingLatch extends MemorySpeechLatch {
  int marks = 0;

  @override
  void set(SpeechErrorKind reason) {
    marks++;
    super.set(reason);
  }
}

SpeechErrorKind _kind(SpeechResult r) => speechErrorKindOf(r);

/// Timers the test fires by hand, and a clock it moves.
class _Rig {
  _Rig({this.hasRecognizer = true, this.makeThrows = false}) {
    listener = RecognizerSpeechListener(
      makeRecognizer: hasRecognizer
          ? () {
              if (makeThrows) throw StateError('not allowed');
              return rec = FakeRecognizer();
            }
          : null,
      online: () async => online,
      micDenied: () async => denied,
      micGranted: () async => granted,
      onlineNow: () => online,
      latch: latch,
      afterRecognition: () => resumes++,
      nowMs: () => now,
      startTimer: (d, f) {
        final t = _T(d, f);
        timers.add(t);
        return t;
      },
    );
  }

  final bool hasRecognizer, makeThrows;
  late final RecognizerSpeechListener listener;
  FakeRecognizer? rec;
  bool online = true, denied = false, granted = false;
  final _CountingLatch latch = _CountingLatch();
  bool get nodisp => latch.reason != null;
  int get marks => latch.marks;
  int resumes = 0;
  double now = 1000;
  final List<_T> timers = [];

  SpeechTurn listen() =>
      listener.listen(locale: 'es-US', limit: const Duration(seconds: 6));

  /// Fires the oldest timer still running.
  void fire() => timers.firstWhere((t) => t.isActive).fire();
}

class _T implements Timer {
  _T(this.d, this.f);
  final Duration d;
  final void Function() f;
  bool _active = true;

  void fire() {
    _active = false;
    f();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

void main() {
  group(
    'settings (docs/hablar/01-decisiones.md, "What counts as heard right")',
    () {
      test('the language passed in, interimResults false, 5 alternatives, continuous false', () {
        final r = _Rig();
        r.listen();
        expect(r.rec!.set, {
          'lang': 'es-US',
          'interimResults': false,
          'maxAlternatives': 5,
          'continuous': false,
        });
        expect(r.rec!.calls, ['start']);
      });
      test('no language is chosen here: whatever is passed goes through', () {
        final r = _Rig();
        r.listener.listen(
          locale: 'es-PR',
          limit: const Duration(seconds: 6),
          maxAlternatives: 3,
        );
        expect(r.rec!.set['lang'], 'es-PR');
        expect(r.rec!.set['maxAlternatives'], 3);
      });
      test('stop() at the limit, abort() 2.5 s later', () {
        final r = _Rig();
        r.listen();
        expect(r.timers.single.d, SpeechSettings.preAudioStart);
        expect(
          r.timers.where((t) => t.d == const Duration(seconds: 6)),
          isEmpty,
        );
        r.rec!.audiostart!();
        expect(r.timers.last.d, const Duration(seconds: 6));
        r.fire();
        expect(r.rec!.calls, ['start', 'stop']);
        expect(r.timers.last.d, const Duration(milliseconds: 2500));
        expect(SpeechSettings.grace, const Duration(milliseconds: 2500));
      });
    },
  );

  group('results', () {
    test(
      'the last result\'s alternatives; ms from the start to speechstart',
      () async {
        final r = _Rig();
        final t = r.listen();
        var ended = false;
        unawaited(t.speechEnd.then((_) => ended = true));
        r.now += 712.4;
        r.rec!.speechstart!();
        r.now += 300;
        r.rec!.speechstart!(); // only the first counts
        r.rec!.speechend!();
        await Future<void>.delayed(Duration.zero);
        expect(ended, isTrue);
        r.rec!.result!(['hola abuela', 'ola abuela'], null);
        r.rec!.end!();
        final res = await t.result;
        expect(res.alternatives, ['hola abuela', 'ola abuela']);
        expect(res.error, isNull);
        expect(res.msToSound, 712);
        expect(res.confidence, isNull);
        expect(res.topGuess, 'hola abuela');
        expect(r.resumes, 1); // the iPhone guard
        expect(r.timers.every((x) => !x.isActive), isTrue);
      },
    );
    test('audioend also starts processing', () async {
      final r = _Rig();
      final t = r.listen();
      var ended = false;
      unawaited(t.speechEnd.then((_) => ended = true));
      r.rec!.audioend!();
      await Future<void>.delayed(Duration.zero);
      expect(ended, isTrue);
    });
    test('an error: its code; no speechstart: no ms', () async {
      final r = _Rig();
      final t = r.listen();
      r.rec!.error!('no-speech');
      r.rec!.end!();
      final res = await t.result;
      expect(res.alternatives, isEmpty);
      expect(res.error, 'no-speech');
      expect(res.msToSound, isNull);
      expect(r.nodisp, isFalse);
    });
    test('an error event with no code is "error"', () async {
      final r = _Rig();
      final t = r.listen();
      r.rec!.error!(null);
      r.rec!.end!();
      expect((await t.result).error, 'error');
    });
    test('only "end" ends it; later events change nothing', () async {
      final r = _Rig();
      final t = r.listen();
      r.rec!.result!(['sí'], 0.9);
      r.rec!.end!();
      r.rec!.result!(['no'], 0.2);
      r.rec!.end!();
      final res = await t.result;
      expect(res.alternatives, ['sí']);
      expect(res.confidence, 0.9);
      expect(r.resumes, 1);
    });
  });

  group('confidence & maxAlternatives (T3.1)', () {
    test('preserves valid confidence and clamps > 1.0', () async {
      for (final (raw, expected) in [(0.87, 0.87), (1.0, 1.0), (1.4, 1.0)]) {
        final r = _Rig();
        final t = r.listen();
        r.rec!.result!(['hola'], raw);
        r.rec!.end!();
        final res = await t.result;
        expect(res.confidence, expected, reason: 'raw=$raw');
        expect(res.topGuess, 'hola');
      }
    });

    test('normalizes 0, negative, NaN, Infinity, and null to null', () async {
      for (final raw in [0.0, -1.0, double.nan, double.infinity, null]) {
        final r = _Rig();
        final t = r.listen();
        r.rec!.result!(['hola'], raw);
        r.rec!.end!();
        final res = await t.result;
        expect(res.confidence, isNull, reason: 'raw=$raw');
        expect(res.topGuess, 'hola');
      }
    });

    test('multiple onresult calls before onend replace alternatives and confidence', () async {
      final r1 = _Rig();
      final t1 = r1.listen();
      r1.rec!.result!(['uno'], 0.45);
      r1.rec!.result!(['dos', 'tos'], 0.92);
      r1.rec!.end!();
      final res1 = await t1.result;
      expect(res1.alternatives, ['dos', 'tos']);
      expect(res1.confidence, 0.92);

      // Latest null confidence clears prior confidence.
      final r2 = _Rig();
      final t2 = r2.listen();
      r2.rec!.result!(['uno'], 0.8);
      r2.rec!.result!(['dos'], null);
      r2.rec!.end!();
      final res2 = await t2.result;
      expect(res2.alternatives, ['dos']);
      expect(res2.confidence, isNull);

      // Latest empty alternatives clears prior confidence even if raw != null.
      final r3 = _Rig();
      final t3 = r3.listen();
      r3.rec!.result!(['uno'], 0.8);
      r3.rec!.result!(const [], 0.95);
      r3.rec!.end!();
      final res3 = await t3.result;
      expect(res3.alternatives, isEmpty);
      expect(res3.topGuess, isNull);
      expect(res3.confidence, isNull);
    });

    test('listen(maxAlternatives: 1) sets recognizer maxAlternatives=1 and caps emitted list', () async {
      final r = _Rig();
      final t = r.listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
        maxAlternatives: 1,
      );
      expect(r.rec!.set['maxAlternatives'], 1);
      r.rec!.result!(['pollo', 'bollo', 'rollo'], 0.91);
      r.rec!.end!();
      final res = await t.result;
      expect(res.alternatives, ['pollo']);
      expect(res.topGuess, 'pollo');
      expect(res.confidence, 0.91);
    });

    test('maxAlternatives <= 0 clamps defensively to 1', () async {
      for (final asked in [0, -3]) {
        final r = _Rig();
        final t = r.listener.listen(
          locale: 'es-US',
          limit: const Duration(seconds: 6),
          maxAlternatives: asked,
        );
        expect(r.rec!.set['maxAlternatives'], 1, reason: 'asked=$asked');
        r.rec!.result!(['uno', 'dos'], 0.77);
        r.rec!.end!();
        final res = await t.result;
        expect(res.alternatives, ['uno']);
        expect(res.topGuess, 'uno');
        expect(res.confidence, 0.77);
      }
    });

    test(
      'error and cancel results keep confidence == null and topGuess == null',
      () async {
        final rErr = _Rig();
        final tErr = rErr.listen();
        rErr.rec!.error!('no-speech');
        rErr.rec!.end!();
        final errRes = await tErr.result;
        expect(errRes.error, 'no-speech');
        expect(errRes.confidence, isNull);
        expect(errRes.topGuess, isNull);

        final rCan = _Rig();
        final tCan = rCan.listen();
        tCan.cancel();
        final canRes = await tCan.result;
        expect(canRes.error, 'aborted');
        expect(canRes.confidence, isNull);
        expect(canRes.topGuess, isNull);
      },
    );

    test(
      'digit transcript passes through verbatim (language-agnostic)',
      () async {
        final r = _Rig();
        final t = r.listener.listen(
          locale: 'es-US',
          limit: const Duration(seconds: 6),
          maxAlternatives: 1,
        );
        r.rec!.result!(['3'], 0.88);
        r.rec!.end!();
        final res = await t.result;
        expect(res.alternatives, ['3']);
        expect(res.topGuess, '3');
        expect(res.confidence, 0.88);
      },
    );
  });

  group('the time limit', () {
    test('the recogniser ends after stop(): its own result', () async {
      final r = _Rig();
      final t = r.listen();
      r.rec!.audiostart!();
      r.fire(); // 6 s: stop()
      r.rec!.result!(['gracias'], null);
      r.rec!.end!();
      final res = await t.result;
      expect(res.alternatives, ['gracias']);
      expect(res.error, isNull);
    });
    test('it never ends: aborted 2.5 s after stop(), with "aborted"; it cannot hang', () async {
      final r = _Rig();
      final t = r.listen();
      var ended = false;
      unawaited(t.speechEnd.then((_) => ended = true));
      r.rec!.audiostart!();
      r.fire(); // 6 s
      await Future<void>.delayed(Duration.zero);
      expect(ended, isTrue); // processing shows at the stop
      r.fire(); // 8.5 s
      expect(r.rec!.calls, ['start', 'stop', 'abort']);
      final res = await t.result;
      expect(res.error, 'aborted');
      expect(res.alternatives, isEmpty);
      expect(r.resumes, 1);
    });
    test(
      'aborted at the grace with a result already in: the result, no error',
      () async {
        final r = _Rig();
        final t = r.listen();
        r.rec!.audiostart!();
        r.fire();
        r.rec!.result!(['adiós'], null);
        r.fire();
        final res = await t.result;
        expect(res.alternatives, ['adiós']);
        expect(res.error, isNull);
      },
    );
  });

  group('per-attempt timers', () {
    const six = Duration(seconds: 6);

    test('stop6 is armed at onaudiostart, not at start()', () {
      final r = _Rig();
      r.listen();
      expect(r.timers.single.d, SpeechSettings.preAudioStart);
      expect(SpeechSettings.preAudioStart, const Duration(seconds: 12));
      // no stop at the limit without audiostart
      expect(r.timers.where((t) => t.d == six), isEmpty);
      expect(r.rec!.calls, ['start']);
      r.rec!.audiostart!();
      expect(r.timers.last.d, six);
      expect(r.timers.last.isActive, isTrue);
      r.fire();
      expect(r.rec!.calls, ['start', 'stop']);
    });

    test('a second onaudiostart in one attempt arms no second stop6', () {
      final r = _Rig();
      r.listen();
      r.rec!.audiostart!();
      r.rec!.audiostart!();
      expect(r.timers.where((t) => t.d == six), hasLength(1));
    });

    test('12 s without audiostart: audio-capture, a capture timeout of this turn only (#1354)', () async {
      final r = _Rig();
      final t = r.listen();
      r.fire(); // the watchdog
      final res = await t.result;
      expect(res.error, 'audio-capture');
      expect(res.error, isNot('aborted'));
      expect(_kind(res), SpeechErrorKind.captureTimeout);
      expect(_kind(res).retryable, isTrue);
      expect(r.rec!.calls, ['start', 'abort']);
      expect(r.marks, 0);
      expect(r.nodisp, isFalse);
      expect(await r.listener.available(), isTrue);
      expect(r.resumes, 1);
      // nothing fires after the turn is over
      r.rec!.end!();
      r.rec!.audiostart!();
      r.rec!.error!('network');
      expect(r.marks, 0);
      expect(r.resumes, 1);
      expect(r.rec!.calls, ['start', 'abort']);
      expect(r.timers.every((x) => !x.isActive), isTrue);
    });

    test('a turn finished before 12 s never fires the watchdog', () async {
      final r = _Rig();
      final t = r.listen();
      final watchdog = r.timers.single;
      r.rec!.result!(['hola'], null);
      r.rec!.end!();
      expect((await t.result).error, isNull);
      expect(watchdog.isActive, isFalse);
      watchdog.fire(); // a stale callback, if one were ever delivered
      expect(r.marks, 0);
      expect(r.rec!.calls, ['start']);
    });

    test(
      'a turn finished after audiostart cancels stop6 and force too',
      () async {
        final r = _Rig();
        final t = r.listen();
        r.rec!.audiostart!();
        r.fire(); // stop6 -> force armed
        r.rec!.result!(['hola'], null);
        r.rec!.end!();
        await t.result;
        expect(r.timers.every((x) => !x.isActive), isTrue);
      },
    );

    test('cancel() before audiostart leaves no watchdog', () async {
      final r = _Rig();
      final t = r.listen();
      final watchdog = r.timers.single;
      t.cancel();
      expect(watchdog.isActive, isFalse);
      expect((await t.result).error, 'aborted');
      watchdog.fire();
      expect(r.marks, 0);
      expect(r.rec!.calls, ['start', 'abort']);
    });

    test(
      "onattemptstart re-arms: the old attempt's timers never fire",
      () async {
        final r = _Rig();
        final t = r.listen();
        final watchdogA = r.timers.single;
        r.rec!.audiostart!();
        final stop6A = r.timers.last;
        r.rec!.attemptstart!();
        expect(watchdogA.isActive, isFalse);
        expect(stop6A.isActive, isFalse);
        final watchdogB = r.timers.last;
        expect(watchdogB.d, SpeechSettings.preAudioStart);
        expect(watchdogB.isActive, isTrue);
        stop6A.fire(); // stale
        watchdogA.fire(); // stale
        expect(r.rec!.calls, ['start']);
        expect(r.marks, 0);
        // B's own audiostart gets a full limit of its own
        r.rec!.audiostart!();
        expect(watchdogB.isActive, isFalse);
        final stop6B = r.timers.last;
        expect(stop6B.d, six);
        stop6B.fire();
        expect(r.rec!.calls, ['start', 'stop']);
        r.rec!.result!(['hola'], null);
        r.rec!.end!();
        expect((await t.result).alternatives, ['hola']);
      },
    );

    test(
      "a silent retry hits its own watchdog, not the first attempt's",
      () async {
        final r = _Rig();
        final t = r.listen();
        final watchdogA = r.timers.single;
        r.rec!.attemptstart!();
        final watchdogB = r.timers.last;
        watchdogA.fire(); // stale: nothing
        expect(r.marks, 0);
        watchdogB.fire();
        final res = await t.result;
        expect(res.error, 'audio-capture');
        expect(_kind(res), SpeechErrorKind.captureTimeout);
        expect(r.marks, 0);
      },
    );
  });

  group('cannot start', () {
    test('the recogniser cannot be made: service-not-allowed', () async {
      final r = _Rig(makeThrows: true);
      final res = await r.listen().result;
      expect(res.error, 'service-not-allowed');
      expect(_kind(res), SpeechErrorKind.serviceUnavailable);
      expect(r.resumes, 1);
      expect(r.nodisp, isTrue);
    });
    test('start() throws: aborted', () async {
      final r = _Rig();
      final l = RecognizerSpeechListener(
        makeRecognizer: () => FakeRecognizer()..throwOnStart = true,
        online: () async => true,
        micDenied: () async => false,
        latch: MemorySpeechLatch(),
        afterRecognition: () => r.resumes++,
        nowMs: () => 0,
      );
      final res = await l
          .listen(locale: 'es-US', limit: const Duration(seconds: 6))
          .result;
      expect(res.error, 'aborted');
      expect(_kind(res), SpeechErrorKind.interrupted);
    });
  });

  group('cancel', () {
    test(
      'aborts the recogniser, resumes the sound, ends at once with "aborted"',
      () async {
        final r = _Rig();
        final t = r.listen();
        t.cancel();
        expect(r.rec!.calls, ['start', 'abort']);
        expect(r.resumes, 1);
        expect((await t.result).error, 'aborted');
        r.rec!.end!(); // the browser's end comes later: nothing changes
        expect(r.resumes, 1);
        expect(r.timers.every((x) => !x.isActive), isTrue);
      },
    );
  });

  group('available', () {
    test('a recogniser, online, the mic not denied', () async {
      expect(await _Rig().listener.available(), isTrue);
    });
    test('no recogniser', () async {
      expect(await _Rig(hasRecognizer: false).listener.available(), isFalse);
    });
    test('offline', () async {
      final r = _Rig()..online = false;
      expect(await r.listener.available(), isFalse);
    });
    test('the microphone denied', () async {
      final r = _Rig()..denied = true;
      expect(await r.listener.available(), isFalse);
    });
    test('the permission query fails: not denied', () async {
      final l = RecognizerSpeechListener(
        makeRecognizer: FakeRecognizer.new,
        online: () async => true,
        micDenied: () => Future.error(StateError('no query')),
        latch: MemorySpeechLatch(),
        afterRecognition: () {},
        nowMs: () => 0,
      );
      expect(await l.available(), isTrue);
    });
    for (final code in SpeechSettings.unavailableErrors) {
      test('after "$code", not for the rest of the session', () async {
        final r = _Rig();
        final t = r.listen();
        r.rec!.error!(code);
        r.rec!.end!();
        expect((await t.result).error, code);
        expect(r.nodisp, isTrue);
        expect(await r.listener.available(), isFalse);
      });
    }
    test('"no-speech", "aborted", "network" and "audio-capture" never latch the session (#1354)', () async {
      for (final code in ['no-speech', 'aborted', 'network', 'audio-capture']) {
        final r = _Rig();
        final t = r.listen();
        r.rec!.error!(code);
        r.rec!.end!();
        await t.result;
        expect(r.nodisp, isFalse, reason: code);
      }
    });
    test('the unavailable codes: refused permission, disabled service, unsupported language (#1354)', () {
      expect(SpeechSettings.unavailableErrors, {
        'not-allowed',
        'service-not-allowed',
        'language-not-supported',
      });
      for (final code in SpeechSettings.unavailableErrors) {
        expect(classifySpeechError(code).disablesSession, isTrue, reason: code);
      }
    });
  });

  group('error taxonomy and zero-penalty recovery (#1354)', () {
    Future<SpeechResult> endWith(_Rig r, String code) async {
      final t = r.listen();
      r.rec!.error!(code);
      r.rec!.end!();
      return t.result;
    }

    test('a transient "network" failure: retryable, no latch, the next turn listens', () async {
      final r = _Rig();
      final res = await endWith(r, 'network');
      expect(res.error, 'network');
      expect(_kind(res), SpeechErrorKind.network);
      expect(_kind(res).retryable, isTrue);
      expect(_kind(res).disablesSession, isFalse);
      expect(r.marks, 0);
      expect(await r.listener.available(), isTrue);
      final t = r.listen();
      r.rec!.result!(['hola'], null);
      r.rec!.end!();
      expect((await t.result).alternatives, ['hola']);
    });

    test('"network" while offline is offline: unavailable until back online, never latched', () async {
      final r = _Rig()..online = false;
      final res = await endWith(r, 'network');
      expect(res.error, 'network');
      expect(_kind(res), SpeechErrorKind.offline);
      expect(r.marks, 0);
      expect(await r.listener.available(), isFalse);
      r.online = true;
      expect(await r.listener.available(), isTrue);
    });

    test(
      'a single "audio-capture" from the recogniser: this turn only',
      () async {
        final r = _Rig();
        final res = await endWith(r, 'audio-capture');
        expect(_kind(res), SpeechErrorKind.audioCapture);
        expect(_kind(res).retryable, isTrue);
        expect(r.marks, 0);
        expect(await r.listener.available(), isTrue);
      },
    );

    test('permission denied latches; the re-probe clears it once the permission is granted', () async {
      final r = _Rig();
      final res = await endWith(r, 'not-allowed');
      expect(_kind(res), SpeechErrorKind.permissionDenied);
      expect(r.latch.reason, SpeechErrorKind.permissionDenied);
      expect(
        await r.listener.available(),
        isFalse,
      ); // the permission is not granted
      expect(r.nodisp, isTrue);
      r.granted = true; // restored
      expect(await r.listener.available(), isTrue);
      expect(r.nodisp, isFalse);
    });

    test('a latch of an older build (reason unknown) clears on a granted permission', () async {
      final r = _Rig()..latch.set(SpeechErrorKind.other);
      expect(await r.listener.available(), isFalse);
      r.granted = true;
      expect(await r.listener.available(), isTrue);
    });

    test('a disabled service or an unsupported language stays latched, permission or not', () async {
      for (final code in ['service-not-allowed', 'language-not-supported']) {
        final r = _Rig()..granted = true;
        final res = await endWith(r, code);
        expect(_kind(res).disablesSession, isTrue, reason: code);
        expect(await r.listener.available(), isFalse, reason: code);
        expect(r.nodisp, isTrue, reason: code);
      }
    });

    test('a re-probe that throws keeps the latch', () async {
      final l = RecognizerSpeechListener(
        makeRecognizer: FakeRecognizer.new,
        online: () async => true,
        micDenied: () async => false,
        micGranted: () => Future.error(StateError('no query')),
        latch: MemorySpeechLatch()..set(SpeechErrorKind.permissionDenied),
        afterRecognition: () {},
        nowMs: () => 0,
      );
      expect(await l.available(), isFalse);
    });

    test('a turn that ends cleanly clears whatever was latched', () async {
      final r = _Rig()..latch.set(SpeechErrorKind.languageUnsupported);
      final t = r.listen();
      r.rec!.result!(['hola'], null);
      r.rec!.end!();
      await t.result;
      expect(r.nodisp, isFalse);
    });

    test('cancel is "cancelled"; a recogniser abort or busy is "interrupted"; neither latches', () async {
      final r = _Rig();
      final t = r.listen();
      t.cancel();
      final cancelled = await t.result;
      expect(cancelled.error, 'aborted');
      expect(_kind(cancelled), SpeechErrorKind.cancelled);
      expect(_kind(cancelled).retryable, isFalse);
      final busy = await endWith(r, webSpeechError('error_busy'));
      expect(busy.error, 'aborted');
      expect(_kind(busy), SpeechErrorKind.interrupted);
      expect(_kind(busy).retryable, isTrue);
      expect(r.marks, 0);
      expect(await r.listener.available(), isTrue);
    });

    test(
      'stopped at its limit and never ended: "aborted", a result timeout',
      () async {
        final r = _Rig();
        final t = r.listen();
        r.rec!.audiostart!();
        r.fire(); // the limit
        r.fire(); // the grace
        final res = await t.result;
        expect(res.error, 'aborted');
        expect(_kind(res), SpeechErrorKind.resultTimeout);
        expect(r.marks, 0);

        // only an empty result before the limit: still a result timeout, retryable
        final r2 = _Rig();
        final t2 = r2.listen();
        r2.rec!.audiostart!();
        r2.rec!.result!(<String>[], null);
        r2.fire(); // the limit
        r2.fire(); // the grace
        final res2 = await t2.result;
        expect(res2.alternatives, isEmpty);
        expect(res2.error, 'aborted');
        expect(_kind(res2), SpeechErrorKind.resultTimeout);
        expect(_kind(res2).retryable, isTrue);
      },
    );

    test(
      'stale results and errors after the turn is over change nothing',
      () async {
        final r = _Rig();
        final t = r.listen();
        t.cancel();
        r.rec!.result!(['tarde'], .9);
        r.rec!.error!('not-allowed');
        r.rec!.end!();
        final res = await t.result;
        expect(res.alternatives, isEmpty);
        expect(_kind(res), SpeechErrorKind.cancelled);
        expect(r.marks, 0);

        final r2 = _Rig();
        final t2 = r2.listen();
        r2.rec!.result!(['hola'], null);
        r2.rec!.end!();
        final first = await t2.result;
        r2.rec!.error!('network');
        r2.rec!.result!(['adiós'], null);
        expect(first.alternatives, ['hola']);
        expect(first.error, isNull);
        expect(_kind(first), SpeechErrorKind.none);
        expect(r2.marks, 0);
      },
    );

    test('the kinds of the Web Speech names', () {
      expect(classifySpeechError(null), SpeechErrorKind.none);
      expect(classifySpeechError('no-speech'), SpeechErrorKind.noSpeech);
      expect(classifySpeechError('aborted'), SpeechErrorKind.interrupted);
      expect(classifySpeechError('network'), SpeechErrorKind.network);
      expect(
        classifySpeechError('network', online: false),
        SpeechErrorKind.offline,
      );
      expect(
        classifySpeechError('audio-capture'),
        SpeechErrorKind.audioCapture,
      );
      expect(
        classifySpeechError('not-allowed'),
        SpeechErrorKind.permissionDenied,
      );
      expect(
        classifySpeechError('service-not-allowed'),
        SpeechErrorKind.serviceUnavailable,
      );
      expect(
        classifySpeechError('language-not-supported'),
        SpeechErrorKind.languageUnsupported,
      );
      expect(classifySpeechError('bad-grammar'), SpeechErrorKind.other);
      // a plain SpeechResult (a fake's) is read from its name
      expect(
        speechErrorKindOf(SpeechResult(error: 'network')),
        SpeechErrorKind.network,
      );
    });
  });

  group('the phone plugin\'s errors, as the web\'s names', () {
    test('misses and unavailable', () {
      expect(webSpeechError('error_no_match'), 'no-speech');
      expect(webSpeechError('error_speech_timeout'), 'no-speech');
      expect(webSpeechError('error_network'), 'network');
      expect(webSpeechError('error_permission'), 'not-allowed');
      expect(webSpeechError('error_audio_error'), 'audio-capture');
      expect(
        webSpeechError('error_language_unavailable'),
        'language-not-supported',
      );
      expect(webSpeechError('error_busy'), 'aborted');
      expect(webSpeechError('something_new'), 'something_new');
    });
  });

  group('dev page speech recogniser (N2.5)', () {
    test('defaults to Language.spanish.recognitionLocale (es-US)', () async {
      final r = _Rig();
      final future = runDevSpeech(r.listener);
      while (r.rec == null) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(r.rec!.set['lang'], Language.spanish.recognitionLocale);
      expect(r.rec!.set['lang'], 'es-US');
      r.rec!.result!(['hola'], 0.93);
      r.rec!.end!();
      final probe = await future;
      expect(probe.report['locale'], 'es-US');
      expect(probe.report['confidence'], 0.93);
      expect(probe.summary, contains('listen(es-US, 6 s)'));
    });

    test(
      'uses custom non-Spanish Language.recognitionLocale (ar-EG)',
      () async {
        final arabic = Language(
          code: 'ar',
          englishName: 'Arabic',
          nativeName: 'العربية',
          recognitionLocale: 'ar-EG',
          direction: LanguageDirection.rtl,
          script: 'Arab',
          partnerName: 'Nadia',
          callAgentId: 'agent_test_arabic_001',
          micWords: const {
            'ready': 'r',
            'listening': 'l',
            'thinking': 't',
            'theySpeak': 's',
            'right': 'ok',
            'notYet': 'no',
          },
          tabNames: const {
            'library': '1',
            'words': '2',
            'map': '3',
            'speak': '4',
            'me': '5',
          },
        );
        final r = _Rig();
        final future = runDevSpeech(r.listener, language: arabic);
        while (r.rec == null) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(r.rec!.set['lang'], 'ar-EG');
        r.rec!.result!(['أهلاً'], null);
        r.rec!.end!();
        final probe = await future;
        expect(probe.report['locale'], 'ar-EG');
        expect(probe.summary, contains('listen(ar-EG, 6 s)'));
      },
    );
  });
}
