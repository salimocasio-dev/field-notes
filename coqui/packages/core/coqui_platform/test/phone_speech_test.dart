@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/io/phone_speech.dart';
import 'package:coqui_platform/src/speech/plugin_errors.dart';
import 'package:coqui_platform/src/speech/recognition.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native side, as the channel plugin presents it: every event is tagged with its session id,
/// there is one callback per kind, `listening` goes out before `listen()` completes, and a test can
/// deliver any session's events at any time.
class _FakeNative implements SpeechPlugin {
  bool permission = true;
  bool initResult = true;
  void Function(int, String)? onStatus;
  void Function(int, List<String>, double?, bool, bool)? onResult;
  void Function(int, {String? error, String status})? onOutcome;

  /// Every `listen`, in order.
  final List<({int sessionId, bool onDevice, String localeId})> listens = [];

  /// What the plugin was asked, with the fake clock's time.
  final List<String> log = [];
  int Function() now = () => 0;

  /// Answer `listening` for each session as soon as it starts (before `listen()` completes).
  bool autoListening = true;

  /// Then finish each session by itself: its result, `notListening` and its one outcome.
  bool autoFinish = true;
  bool throwOnDevice = false;
  bool throwAlways = false;

  /// What `listen` throws: [throwWith] if set, else a PlatformException with [throwCode].
  String throwCode = 'error_listen_failed';
  Object? throwWith;
  String? errorOnDeviceMsg;
  String? errorAlwaysMsg;
  List<String> alternates = ['hola'];
  double confidence = 1.0;
  bool hasRating = true;

  List<bool> get onDeviceCalls => [for (final l in listens) l.onDevice];
  int get lastSession => listens.last.sessionId;

  @override
  Future<bool> get hasPermission async => permission;

  @override
  Future<bool> initialize({
    required void Function(int sessionId, String status) onStatus,
    required void Function(
      int sessionId,
      List<String> alternates,
      double? confidence,
      bool hasConfidenceRating,
      bool isFinal,
    )
    onResult,
    required void Function(int sessionId, {String? error, String status})
    onOutcome,
  }) async {
    this.onStatus = onStatus;
    this.onResult = onResult;
    this.onOutcome = onOutcome;
    initializeCalls++;
    final hold = holdInitialize;
    if (hold != null) await hold;
    return initResult;
  }

  @override
  Future<void> listen({
    required int sessionId,
    required String localeId,
    required bool onDevice,
  }) async {
    listens.add((sessionId: sessionId, onDevice: onDevice, localeId: localeId));
    log.add('${now()}:listen:$sessionId');
    // A new listen ends the running session.
    if (_current != 0) {
      _cancelled.add(_current);
    }
    _current = sessionId;
    if (throwAlways) throw throwWith ?? PlatformException(code: throwCode);
    if (throwOnDevice && onDevice) {
      throw PlatformException(code: 'error_language_unavailable');
    }
    if (autoListening) status(sessionId, 'listening');
    final hold = holdListenReply;
    if (hold != null) await hold;
    if (!autoFinish) return;
    final error = errorAlwaysMsg ?? (onDevice ? errorOnDeviceMsg : null);
    scheduleMicrotask(() {
      if (error != null) {
        outcome(sessionId, error: error);
        return;
      }
      status(sessionId, 'notListening');
      result(sessionId);
      outcome(sessionId);
    });
  }

  /// The session the native side is running; a cancel that names another one does nothing.
  int _current = 0;
  final Set<int> _cancelled = {};

  /// When set, `initialize()` answers only after this future; [initializeCalls] counts the calls.
  Future<void>? holdInitialize;
  int initializeCalls = 0;

  /// Whether the native side has a session running (listened and not cancelled).
  bool get running => _current != 0;

  /// When set, `listen()` completes only after this future (a slow native reply).
  Future<void>? holdListenReply;

  @override
  Future<void> stop({int? sessionId}) async =>
      log.add('${now()}:stop:${sessionId ?? '-'}');

  @override
  Future<void> cancel({int? sessionId}) async {
    log.add('${now()}:cancel:${sessionId ?? '-'}');
    if (sessionId == null || sessionId == _current) {
      if (_current != 0) _cancelled.add(_current);
      _current = 0;
    }
  }

  /// A status as the native side sends it: nothing goes out for a session that was cancelled.
  void status(int id, String s) {
    if (_cancelled.contains(id)) return;
    onStatus?.call(id, s);
  }

  /// A status that was already on its way when its session was cancelled.
  void lateStatus(int id, String s) => onStatus?.call(id, s);

  void result(int id, [List<String>? alts]) {
    if (_cancelled.contains(id)) return;
    lateResult(id, alts);
  }

  void lateResult(int id, [List<String>? alts]) =>
      onResult?.call(id, alts ?? alternates, confidence, hasRating, true);

  void outcome(int id, {String? error}) =>
      onOutcome?.call(id, error: error, status: 'done');
}

Future<void> _pump() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// One recogniser with every callback written into [ev].
class _Rec {
  _Rec(PhoneSpeech phone) : r = phone.recognizer() {
    r.lang = 'es-US';
    r.onaudiostart = () => ev.add('audiostart');
    r.onattemptstart = () => ev.add('attemptstart');
    r.onspeechend = () => ev.add('speechend');
    r.onaudioend = () => ev.add('audioend');
    r.onresult = (a, c) => ev.add('result:${a.join('|')}');
    r.onerror = (e) => ev.add('error:$e');
    r.onend = () => ev.add('end');
  }

  final Recognizer r;
  final List<String> ev = [];

  int count(String e) => ev.where((x) => x == e).length;
  int get ends => count('end');
}

/// Timers on a clock the test moves.
class _Clock {
  int ms = 0;
  final List<_Tm> _timers = [];

  Timer start(Duration d, void Function() f) {
    final t = _Tm(ms + d.inMilliseconds, f);
    _timers.add(t);
    return t;
  }

  int get activeTimers => _timers.where((t) => t.active).length;

  Future<void> advanceTo(int target) async {
    while (true) {
      final due = _timers.where((t) => t.active && t.due <= target).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      ms = due.first.due;
      due.first.fire();
      await _pump();
    }
    ms = target;
  }
}

class _Tm implements Timer {
  _Tm(this.due, this.f);
  final int due;
  final void Function() f;
  bool active = true;

  void fire() {
    active = false;
    f();
  }

  @override
  void cancel() => active = false;

  @override
  bool get isActive => active;

  @override
  int get tick => 0;
}

const _six = Duration(seconds: 6);

void main() {
  group('PhoneSpeech onDevice & DNS probe (S10 / N7)', () {
    test('source file does not hardcode www.google.com DNS probe', () {
      final source = File('lib/src/io/phone_speech.dart').readAsStringSync();
      expect(source, isNot(contains('www.google.com')));
    });

    test(
      'online() returns true with 0 DNS lookups when on-device is supported',
      () async {
        final lookups = <String>[];
        final phone = PhoneSpeech(
          lookupHost: (host) async {
            lookups.add(host);
            return false;
          },
          plugin: _FakeNative(),
        );
        expect(await phone.online(), isTrue);
        expect(lookups, isEmpty);
      },
    );

    test(
      'online() skips DNS lookup by default even when on-device is unsupported',
      () async {
        final lookups = <String>[];
        final phone = PhoneSpeech(
          onDeviceSupported: ({localeId}) async => false,
          lookupHost: (host) async {
            lookups.add(host);
            return false;
          },
          plugin: _FakeNative(),
        );
        expect(await phone.online(), isTrue);
        expect(lookups, isEmpty);
      },
    );

    test('online() uses explicit networkProbeHost only when on-device is unsupported', () async {
      final lookups = <String>[];
      final phone = PhoneSpeech(
        networkProbeHost: 'speech.example.test',
        onDeviceSupported: ({localeId}) async => false,
        lookupHost: (host) async {
          lookups.add(host);
          return false;
        },
        plugin: _FakeNative(),
      );
      expect(await phone.online(), isFalse);
      expect(lookups, ['speech.example.test']);
    });

    test('listen prefers onDevice: true when supported', () async {
      final plugin = _FakeNative();
      final phone = PhoneSpeech(plugin: plugin);
      final listener = phone.listener();
      expect(await listener.available(), isTrue);

      final res = await listener.listen(locale: 'es-US', limit: _six).result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.listens, hasLength(1));
      expect(plugin.listens.single.onDevice, isTrue);
      expect(plugin.listens.single.localeId, 'es-US');
    });

    test(
      'falls back to onDevice: false when listen throws and remembers locale',
      () async {
        final plugin = _FakeNative()..throwOnDevice = true;
        final listener = PhoneSpeech(plugin: plugin).listener();

        final res1 = await listener.listen(locale: 'es-US', limit: _six).result;
        expect(res1.alternatives, ['hola']);
        expect(res1.error, isNull);
        expect(plugin.onDeviceCalls, [true, false]);

        // Subsequent turn for the same locale skips onDevice: true immediately.
        final res2 = await listener.listen(locale: 'es-US', limit: _six).result;
        expect(res2.alternatives, ['hola']);
        expect(plugin.onDeviceCalls, [true, false, false]);
      },
    );

    test('falls back to onDevice: false on an onDevice error outcome without marking speech unavailable', () async {
      final plugin = _FakeNative()
        ..errorOnDeviceMsg = 'error_language_unavailable';
      final listener = PhoneSpeech(plugin: plugin).listener();

      final res = await listener.listen(locale: 'es-PR', limit: _six).result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.onDeviceCalls, [true, false]);
      expect(await listener.available(), isTrue);
    });

    test('a late done of the failed session does not finish the turn before its fallback completes', () async {
      final plugin = _FakeNative()
        ..errorOnDeviceMsg = 'error_language_unavailable'
        ..autoFinish = false;
      final listener = PhoneSpeech(plugin: plugin).listener();
      final turn = listener.listen(locale: 'es-MX', limit: _six);
      var done = false;
      unawaited(turn.result.then((_) => done = true));
      await _pump();
      final a = plugin.lastSession;
      plugin.outcome(a, error: 'error_language_unavailable');
      await _pump();
      plugin.outcome(a); // A's terminal arrives after the fallback began
      await _pump();
      expect(done, isFalse);
      final b = plugin.lastSession;
      plugin.status(b, 'notListening');
      plugin.result(b);
      plugin.outcome(b);
      final res = await turn.result;
      expect(res.alternatives, ['hola']);
      expect(res.error, isNull);
      expect(plugin.onDeviceCalls, [true, false]);
    });

    test(
      'retries only once even when fallback also reports an error',
      () async {
        final plugin = _FakeNative()
          ..errorAlwaysMsg = 'error_language_unavailable';
        final listener = PhoneSpeech(plugin: plugin).listener();

        final res = await listener.listen(locale: 'es-AR', limit: _six).result;
        expect(res.error, 'language-not-supported');
        expect(plugin.onDeviceCalls, [true, false]);
      },
    );

    for (final code in ['error_assets_not_installed', 'error_listen_failed']) {
      test(
        'falls back to onDevice: false on $code, remembers locale, and stays available',
        () async {
          final plugin = _FakeNative()..errorOnDeviceMsg = code;
          final listener = PhoneSpeech(plugin: plugin).listener();

          final res1 = await listener
              .listen(locale: 'es-PR', limit: _six)
              .result;
          expect(res1.alternatives, ['hola']);
          expect(res1.error, isNull);
          expect(plugin.onDeviceCalls, [true, false]);
          expect(await listener.available(), isTrue);

          final res2 = await listener
              .listen(locale: 'es-PR', limit: _six)
              .result;
          expect(res2.alternatives, ['hola']);
          expect(res2.error, isNull);
          expect(plugin.onDeviceCalls, [true, false, false]);
        },
      );
    }

    test('listen always failing with error_listen_failed ends the turn with service-not-allowed (was "aborted")', () async {
      final plugin = _FakeNative()..throwAlways = true;
      final listener = PhoneSpeech(plugin: plugin).listener();
      final res = await listener.listen(locale: 'es-US', limit: _six).result;
      expect(res.error, 'service-not-allowed');
      expect(plugin.onDeviceCalls, [true, false]);
      expect(await listener.available(), isFalse);
    });

    test('an on-device listen failing with error_language_not_supported retries once; the fallback failing the same way ends language-not-supported and the mic is unavailable', () async {
      final plugin = _FakeNative()
        ..throwAlways = true
        ..throwCode = 'error_language_not_supported';
      final listener = PhoneSpeech(plugin: plugin).listener();
      expect(await listener.available(), isTrue);
      final res = await listener.listen(locale: 'es-US', limit: _six).result;
      expect(res.error, 'language-not-supported');
      expect(plugin.onDeviceCalls, [true, false]);
      expect(await listener.available(), isFalse);
    });

    test('a listen error that is not an on-device error ends with its own name and no retry', () async {
      final plugin = _FakeNative()
        ..throwAlways = true
        ..throwCode = 'error_permission';
      final listener = PhoneSpeech(plugin: plugin).listener();
      final res = await listener.listen(locale: 'es-US', limit: _six).result;
      expect(res.error, 'not-allowed');
      expect(speechErrorKindOf(res), SpeechErrorKind.permissionDenied);
      expect(plugin.onDeviceCalls, [true]);
      plugin.permission = false; // what the phone says once it refused
      expect(await listener.available(), isFalse);
    });

    for (final failure in <Object>[
      MissingPluginException('no native side'),
      Exception('plain'),
    ]) {
      test(
        'a ${failure.runtimeType} on a listen that is not on-device ends with service-not-allowed',
        () async {
          final plugin = _FakeNative()
            ..throwAlways = true
            ..throwWith = failure;
          final listener = PhoneSpeech(
            plugin: plugin,
            onDeviceSupported: ({localeId}) async => false,
          ).listener();
          final res = await listener
              .listen(locale: 'es-US', limit: _six)
              .result;
          expect(res.error, 'service-not-allowed');
          expect(plugin.onDeviceCalls, [false]);
        },
      );
    }

    test('permission refused: not-allowed; initialise refused with permission: service-not-allowed', () async {
      final denied = _FakeNative()
        ..permission = false
        ..initResult = false;
      final res1 = await PhoneSpeech(plugin: denied)
          .listener()
          .listen(locale: 'es-US', limit: _six)
          .result;
      expect(res1.error, 'not-allowed');
      expect(denied.listens, isEmpty);

      final noRecogniser = _FakeNative()..initResult = false;
      final res2 = await PhoneSpeech(plugin: noRecogniser)
          .listener()
          .listen(locale: 'es-US', limit: _six)
          .result;
      expect(res2.error, 'service-not-allowed');
    });

    test('the plugin is asked for no pause and no length: listen carries only session, locale and onDevice', () async {
      final plugin = _FakeNative()..errorOnDeviceMsg = 'error_listen_failed';
      final listener = PhoneSpeech(plugin: plugin).listener();
      await listener.listen(locale: 'es-US', limit: _six).result;
      expect(plugin.onDeviceCalls, [true, false]);
      expect(plugin.listens.map((l) => l.sessionId).toSet(), hasLength(2));
      expect(plugin.listens.map((l) => l.localeId), ['es-US', 'es-US']);
    });
  });

  group('PhoneSpeech confidence & maxAlternatives (T3.1)', () {
    Future<SpeechResult> run(
      _FakeNative plugin, {
      int max = 5,
      String locale = 'es-US',
    }) =>
        PhoneSpeech(plugin: plugin)
            .listener()
            .listen(locale: locale, limit: _six, maxAlternatives: max)
            .result;

    test('preserves positive confidence and sets topGuess', () async {
      final res = await run(_FakeNative()..confidence = 0.86);
      expect(res.alternatives, ['hola']);
      expect(res.topGuess, 'hola');
      expect(res.confidence, 0.86);
    });

    test('maps a missing confidence (-1.0) to null', () async {
      final res = await run(
        _FakeNative()
          ..confidence = -1.0
          ..hasRating = false,
      );
      expect(res.alternatives, ['hola']);
      expect(res.confidence, isNull);
    });

    test(
      'normalizes 0.0, negative, NaN, Infinity to null and clamps > 1.0',
      () async {
        for (final raw in [0.0, -0.5, double.nan, double.infinity]) {
          final res = await run(_FakeNative()..confidence = raw);
          expect(res.confidence, isNull, reason: 'raw=$raw');
        }
        expect((await run(_FakeNative()..confidence = 1.35)).confidence, 1.0);
      },
    );

    test('a rating that is not one means no confidence', () async {
      final res = await run(
        _FakeNative()
          ..confidence = 0.8
          ..hasRating = false,
      );
      expect(res.confidence, isNull);
    });

    test(
      'maxAlternatives: 1 returns only the first alternate and top confidence',
      () async {
        final res = await run(
          _FakeNative()
            ..alternates = ['casa', 'caza', 'cosa', 'pasa', 'tasa']
            ..confidence = 0.91,
          max: 1,
        );
        expect(res.alternatives, ['casa']);
        expect(res.topGuess, 'casa');
        expect(res.confidence, 0.91);
      },
    );

    test('default maxAlternatives (5) preserves up to 5 alternates with confidence and topGuess', () async {
      final res = await run(
        _FakeNative()
          ..alternates = ['uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis']
          ..confidence = 0.84,
      );
      expect(res.alternatives, ['uno', 'dos', 'tres', 'cuatro', 'cinco']);
      expect(res.topGuess, 'uno');
      expect(res.confidence, 0.84);
    });

    test(
      'empty alternates yields empty list, topGuess null, confidence null',
      () async {
        final res = await run(_FakeNative()..alternates = const []);
        expect(res.alternatives, isEmpty);
        expect(res.topGuess, isNull);
        expect(res.confidence, isNull);
      },
    );

    test(
      'digit transcript passes through verbatim (no hardcoded mapping)',
      () async {
        final res = await run(
          _FakeNative()
            ..alternates = ['3']
            ..confidence = 0.95,
          max: 1,
        );
        expect(res.alternatives, ['3']);
        expect(res.topGuess, '3');
        expect(res.confidence, 0.95);
      },
    );

    test(
      'onDevice fallback preserves confidence and maxAlternatives: 1',
      () async {
        final plugin = _FakeNative()
          ..errorOnDeviceMsg = 'error_language_unavailable'
          ..alternates = ['agua', 'hagua']
          ..confidence = 0.89;
        final res = await run(plugin, max: 1, locale: 'es-PR');
        expect(plugin.onDeviceCalls, [true, false]);
        expect(res.alternatives, ['agua']);
        expect(res.topGuess, 'agua');
        expect(res.confidence, 0.89);
        expect(res.error, isNull);
      },
    );
  });

  group('session ordering (the five tagged orders, then error before terminal)', () {
    late _FakeNative n;
    late PhoneSpeech phone;

    setUp(() {
      n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false;
      phone = PhoneSpeech(plugin: n);
    });

    /// Starts [r] and waits until its session is asking the plugin to listen.
    Future<int> started(_Rec r, {int listens = 1}) async {
      r.r.start();
      await _pump();
      expect(n.listens, hasLength(listens));
      return n.lastSession;
    }

    test('(a) a delayed done from A, after the retry started and before B listens, is dropped', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.outcome(a, error: 'error_assets_not_installed'); // A fails: retry B
      await _pump();
      expect(n.listens, hasLength(2));
      expect(n.onDeviceCalls, [true, false]);
      final b = n.lastSession;
      n.outcome(a); // A's late terminal
      n.lateStatus(a, 'notListening');
      await _pump();
      expect(r.ev, ['attemptstart']);
      expect(r.ends, 0); // B is not finished
      n.status(b, 'listening');
      n.status(b, 'notListening');
      n.result(b);
      n.outcome(b);
      expect(r.ev, [
        'attemptstart',
        'audiostart',
        'speechend',
        'audioend',
        'result:hola',
        'end',
      ]);
    });

    test(
      '(b) B listening, notListening, done: audiostart once, end once',
      () async {
        final r = _Rec(phone);
        final a = await started(r);
        n.outcome(a, error: 'error_listen_failed');
        await _pump();
        final b = n.lastSession;
        n.status(b, 'listening');
        n.status(b, 'listening'); // at most once per attempt
        n.status(b, 'notListening');
        n.outcome(b);
        n.outcome(b);
        expect(r.count('audiostart'), 1);
        expect(r.ends, 1);
        expect(r.ev, [
          'attemptstart',
          'audiostart',
          'speechend',
          'audioend',
          'end',
        ]);
      },
    );

    test(
      '(b) the first attempt too, with the status "done" the old plugin sent',
      () async {
        final r = _Rec(phone);
        final a = await started(r);
        n.status(a, 'listening');
        n.status(a, 'notListening');
        n.status(a, 'done');
        n.status(a, 'done');
        expect(r.ev, ['audiostart', 'speechend', 'audioend', 'end']);
      },
    );

    test('(c) cancel, a new start at once, then the cancelled session\'s late done: dropped; the new attempt works', () async {
      final r1 = _Rec(phone);
      final a = await started(r1);
      n.status(a, 'listening');
      r1.r.abort(); // the turn's cancel
      final r2 = _Rec(phone);
      r2.r.start();
      await _pump();
      expect(n.listens, hasLength(2));
      final b = n.lastSession;
      expect(b, isNot(a));
      n.outcome(a); // late
      n.lateStatus(a, 'notListening');
      await _pump();
      expect(r2.ev, isEmpty);
      expect(r2.ends, 0);
      expect(r1.ends, 1);
      n.status(b, 'listening');
      n.outcome(b);
      expect(r2.ev, ['audiostart', 'end']);
      expect(r1.ends, 1);
    });

    test('(c) A\'s held listen reply, a cancelled turn, B listening, then A\'s reply: no cancel without B\'s id reaches the plugin and B keeps working', () async {
      final hold = Completer<void>();
      n.holdListenReply = hold.future;
      final r1 = _Rec(phone);
      final a = await started(r1);
      r1.r.abort(); // the turn is cancelled while A's reply is still held
      n.holdListenReply = null;
      final r2 = _Rec(phone);
      r2.r.start();
      await _pump();
      expect(n.listens, hasLength(2));
      final b = n.lastSession;
      n.status(b, 'listening');
      final base = n.log.length;
      hold.complete(); // A's listen() now answers, on an ended recogniser
      await _pump();
      final since = n.log.sublist(base);
      expect(since, hasLength(1));
      expect(since.single, endsWith(':cancel:$a')); // tagged with A's own id
      expect(
        since.any((l) => l.endsWith(':cancel:-') || l.endsWith(':cancel:$b')),
        isFalse,
      );
      expect(r2.ev, ['audiostart']);
      n.status(b, 'notListening');
      n.outcome(b);
      expect(r2.ev, ['audiostart', 'speechend', 'audioend', 'end']);
    });

    test('(d) A\'s late notListening, done, error and transcript after B listens are dropped; B delivers its own', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      final b = n.lastSession;
      n.status(b, 'listening');
      n.lateStatus(a, 'notListening');
      n.outcome(a);
      n.outcome(a, error: 'error_network');
      n.lateResult(a, ['de A']);
      await _pump();
      expect(r.ev, ['attemptstart', 'audiostart']);
      n.result(b, ['de B']);
      n.status(b, 'notListening');
      n.outcome(b);
      expect(r.ev, [
        'attemptstart',
        'audiostart',
        'result:de B',
        'speechend',
        'audioend',
        'end',
      ]);
      expect(r.ends, 1);
    });

    test('(e) A\'s retryable error after A\'s terminal is dropped once sealed: no retry, no onerror, no second end', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.status(a, 'listening');
      n.outcome(a);
      expect(r.ends, 1);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.listens, hasLength(1));
      expect(r.ev, ['audiostart', 'end']);
    });

    test('(e) sealed A, and the next turn already live: its error does not touch it', () async {
      final r1 = _Rec(phone);
      final a = await started(r1);
      n.status(a, 'listening');
      n.outcome(a);
      final r2 = _Rec(phone);
      final b = await started(r2, listens: 2);
      n.status(b, 'listening');
      n.outcome(a, error: 'error_assets_not_installed');
      n.outcome(a, error: 'error_permission');
      await _pump();
      expect(n.listens, hasLength(2));
      expect(r2.ev, ['audiostart']);
      expect(r1.ev, ['audiostart', 'end']);
    });

    test('(e) A live, its terminal came before any listening, then its retryable error: retry B starts and works', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.outcome(a); // dropped by the gate: A never listened
      await _pump();
      expect(r.ends, 0);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      final b = n.lastSession;
      n.status(b, 'listening');
      n.status(b, 'notListening');
      n.outcome(b);
      expect(r.ev, [
        'attemptstart',
        'audiostart',
        'speechend',
        'audioend',
        'end',
      ]);
    });

    test('(f) listening, then error_assets_not_installed: exactly one fallback; B listening and done end the turn once', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.status(a, 'listening');
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      expect(
        r.ends,
        0,
      ); // the terminal came with the error and was consumed by the retry
      expect(r.ev.where((e) => e.startsWith('error')), isEmpty);
      final b = n.lastSession;
      n.status(b, 'listening');
      n.status(b, 'notListening');
      n.outcome(b);
      await _pump();
      expect(n.listens, hasLength(2));
      expect(r.ends, 1);
      expect(r.count('attemptstart'), 1);
      expect(r.count('audiostart'), 2); // A's and B's, each once
    });

    for (final code in [
      'error_permission',
      'error_speech_recognizer_request_not_authorized',
    ]) {
      test(
        '(g) listening, then $code: end once with not-allowed, mic unavailable, no retry',
        () async {
          final r = _Rec(phone);
          final a = await started(r);
          n.status(a, 'listening');
          n.outcome(a, error: code);
          await _pump();
          expect(n.listens, hasLength(1));
          expect(r.ev, ['audiostart', 'error:not-allowed', 'end']);
        },
      );

      test(
        '(g) the turn: $code marks the microphone unavailable until it is granted again (#1354)',
        () async {
          final plugin = _FakeNative()..errorAlwaysMsg = code;
          final listener = PhoneSpeech(plugin: plugin).listener();
          expect(await listener.available(), isTrue);
          final res = await listener
              .listen(locale: 'es-US', limit: _six)
              .result;
          expect(res.error, 'not-allowed');
          expect(speechErrorKindOf(res), SpeechErrorKind.permissionDenied);
          expect(plugin.listens, hasLength(1));
          plugin.permission = false; // revoked
          expect(await listener.available(), isFalse);
          expect(await listener.available(), isFalse);
          plugin.permission =
              true; // restored in Settings: the re-probe clears the latch
          expect(await listener.available(), isTrue);
        },
      );
    }

    test(
      '(h) a superseded task A\'s outcome after B started is dropped whole',
      () async {
        final r = _Rec(phone);
        final a = await started(r);
        n.status(a, 'listening');
        n.outcome(a, error: 'error_assets_not_installed');
        await _pump();
        final b = n.lastSession;
        n.outcome(a, error: 'error_network');
        n.outcome(a, error: 'error_permission');
        n.outcome(a);
        await _pump();
        expect(r.ev, ['audiostart', 'attemptstart']);
        expect(n.listens, hasLength(2));
        n.status(b, 'listening');
        n.outcome(b);
        expect(r.ends, 1);
        expect(r.ev.where((e) => e.startsWith('error')), isEmpty);
      },
    );

    test(
      'an error that is not retryable ends the turn once with its web name',
      () async {
        final r = _Rec(phone);
        final a = await started(r);
        n.status(a, 'listening');
        n.outcome(a, error: 'error_no_match');
        expect(r.ev, ['audiostart', 'error:no-speech', 'end']);
      },
    );

    test('a terminal with no error from a session that never listened is left to the watchdog', () async {
      final r = _Rec(phone);
      final a = await started(r);
      n.outcome(a);
      await _pump();
      expect(r.ev, isEmpty);
    });
  });

  group('end of speech', () {
    test('a failed session sends no end of speech; the fallback\'s own end completes speechEnd', () async {
      final n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false;
      final listener = PhoneSpeech(plugin: n).listener();
      final turn = listener.listen(locale: 'es-US', limit: _six);
      var speechEnded = false;
      unawaited(turn.speechEnd.then((_) => speechEnded = true));
      await _pump();
      final a = n.lastSession;
      n.status(a, 'listening');
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      expect(speechEnded, isFalse);
      final b = n.lastSession;
      n.status(b, 'listening');
      await _pump();
      expect(speechEnded, isFalse);
      n.status(b, 'notListening');
      await _pump();
      expect(speechEnded, isTrue);
      n.result(b);
      n.outcome(b);
      expect((await turn.result).alternatives, ['hola']);
    });
  });

  group('no fallback once the turn\'s audio is over', () {
    late _FakeNative n;
    late _Clock clock;
    late SpeechListener listener;

    setUp(() {
      clock = _Clock();
      n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false
        ..now = (() => clock.ms);
      listener = PhoneSpeech(
        plugin: n,
        startTimer: clock.start,
        nowMs: () => clock.ms.toDouble(),
      ).listener();
    });

    Future<void> expectEndedWithoutRetry(SpeechTurn turn) async {
      final res = await turn.result;
      expect(res.error, 'no-speech');
      expect(n.listens, hasLength(1)); // no second listen
      expect(await listener.available(), isTrue);
      // the next turn goes straight to the network recogniser
      final next = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      next.cancel();
    }

    test('listening, stop6 at 6 s, then the assets error during the grace: ends once with no-speech', () async {
      final turn = listener.listen(locale: 'es-US', limit: _six);
      var results = 0;
      unawaited(turn.result.then((_) => results++));
      await _pump();
      final a = n.lastSession;
      n.status(a, 'listening');
      await clock.advanceTo(6000);
      expect(n.log.last, '6000:stop:$a');
      await clock.advanceTo(7000);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      await expectEndedWithoutRetry(turn);
      expect(results, 1);
    });

    test('listening, notListening, then the assets error: ends with no-speech, no retry', () async {
      final turn = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      final a = n.lastSession;
      n.status(a, 'listening');
      await clock.advanceTo(2000);
      n.status(a, 'notListening');
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      await expectEndedWithoutRetry(turn);
    });

    test('before the audio is over the single retry stays (order f)', () async {
      final turn = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      final a = n.lastSession;
      n.status(a, 'listening');
      await clock.advanceTo(2000);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      final b = n.lastSession;
      n.status(b, 'listening');
      n.status(b, 'notListening');
      n.result(b);
      n.outcome(b);
      expect((await turn.result).alternatives, ['hola']);
    });
  });

  group('ownership is taken when start() is called', () {
    test('(i) A listening; B starts and is cancelled before any yield: both aborted, A\'s native session released, nothing left running', () async {
      final clock = _Clock();
      final n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false
        ..now = (() => clock.ms);
      final listener = PhoneSpeech(
        plugin: n,
        startTimer: clock.start,
        nowMs: () => clock.ms.toDouble(),
      ).listener();
      final a = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      n.status(n.lastSession, 'listening');
      expect(n.running, isTrue);
      final base = n.log.length;
      final b = listener.listen(locale: 'es-US', limit: _six);
      b.cancel(); // before B has yielded
      await _pump();
      expect((await a.result).error, 'aborted');
      expect((await b.result).error, 'aborted');
      final since = n.log.sublist(base);
      expect(since.where((l) => l.contains(':listen:')), isEmpty);
      expect(since.where((l) => l.endsWith(':cancel:-')), isNotEmpty);
      expect(since.where((l) => !l.endsWith(':cancel:-')), isEmpty);
      expect(n.running, isFalse);
      await clock.advanceTo(20000);
      expect(n.listens, hasLength(1)); // no further listen, ever
      expect(n.running, isFalse);
      expect(clock.activeTimers, 0);
      expect(await listener.available(), isTrue);
    });

    test('(ii) first use with A\'s initialize reply held: B shares the one initialize, only B listens, A ends aborted', () async {
      final hold = Completer<void>();
      final n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false
        ..holdInitialize = hold.future;
      final listener = PhoneSpeech(plugin: n).listener();
      final a = listener.listen(locale: 'es-US', limit: _six);
      final b = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      expect(n.initializeCalls, 1);
      expect(n.listens, isEmpty);
      expect((await a.result).error, 'aborted'); // superseded at once
      hold.complete();
      await _pump();
      expect(n.initializeCalls, 1);
      expect(n.listens, hasLength(1)); // B only
      final id = n.lastSession;
      n.status(id, 'listening');
      n.status(id, 'notListening');
      n.result(id, ['de B']);
      n.outcome(id);
      final res = await b.result;
      expect(res.alternatives, ['de B']);
      expect(res.error, isNull);
      expect(n.initializeCalls, 1);
    });

    test(
      'a failed initialize is not remembered: the next turn asks again',
      () async {
        final n = _FakeNative()..initResult = false;
        final listener = PhoneSpeech(plugin: n).listener();
        expect(
          (await listener.listen(locale: 'es-US', limit: _six).result).error,
          isNotNull,
        );
        n.initResult = true;
        final res = await listener.listen(locale: 'es-US', limit: _six).result;
        expect(n.initializeCalls, 2);
        expect(res.alternatives, ['hola']);
      },
    );
  });

  group('an old turn never touches the live one', () {
    late _FakeNative n;
    late SpeechListener listener;

    setUp(() {
      n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false;
      listener = PhoneSpeech(plugin: n).listener();
    });

    Future<void> bDelivers(SpeechTurn b) async {
      final id = n.lastSession;
      n.status(id, 'listening');
      n.status(id, 'notListening');
      n.result(id, ['de B']);
      n.outcome(id);
      final res = await b.result;
      expect(res.alternatives, ['de B']);
      expect(res.error, isNull);
    }

    test('start A, start B, cancel A: B returns its own transcript', () async {
      final a = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      final b = listener.listen(locale: 'es-US', limit: _six);
      await _pump();
      a.cancel();
      await _pump();
      expect((await a.result).error, 'aborted');
      expect(n.listens, hasLength(2));
      await bDelivers(b);
      expect(await listener.available(), isTrue);
    });

    test('start A, start B and cancel A before anything has run: B returns its own transcript', () async {
      final a = listener.listen(locale: 'es-US', limit: _six);
      final b = listener.listen(locale: 'es-US', limit: _six);
      a.cancel();
      await _pump();
      expect((await a.result).error, 'aborted');
      expect(n.listens, hasLength(1)); // A never asked the plugin to listen
      await bDelivers(b);
    });

    test(
      'start A, then B without cancelling A: A ends aborted at once, B works',
      () async {
        final a = listener.listen(locale: 'es-US', limit: _six);
        await _pump();
        n.status(n.lastSession, 'listening');
        final b = listener.listen(locale: 'es-US', limit: _six);
        await _pump();
        // no timer has moved: A ended by being superseded, not by its watchdog
        final res = await a.result;
        expect(res.error, 'aborted');
        expect(await listener.available(), isTrue);
        await bDelivers(b);
      },
    );
  });

  group('timing through the phone adapter, on a fake clock', () {
    late _FakeNative n;
    late _Clock clock;
    late PhoneSpeech phone;
    late SpeechListener listener;

    setUp(() {
      clock = _Clock();
      n = _FakeNative()
        ..autoListening = false
        ..autoFinish = false
        ..now = (() => clock.ms);
      phone = PhoneSpeech(
        plugin: n,
        startTimer: clock.start,
        nowMs: () => clock.ms.toDouble(),
      );
      listener = phone.listener();
    });

    test('delayed B (listening at 8 s): nothing at 11 s, stop at 14 s, abort at 16.5 s', () async {
      final turn = listener.listen(locale: 'es-US', limit: _six);
      SpeechResult? res;
      unawaited(turn.result.then((r) => res = r));
      await _pump();
      final a = n.lastSession;
      await clock.advanceTo(2000);
      n.outcome(a, error: 'error_assets_not_installed'); // A fails at 2 s
      await _pump();
      expect(n.onDeviceCalls, [true, false]);
      final b = n.lastSession;
      final base = n.log.length; // everything the plugin is asked from here on
      List<String> since() => n.log.sublist(base);
      await clock.advanceTo(8000);
      n.status(b, 'listening');
      await clock.advanceTo(11000);
      expect(since(), isEmpty); // nothing at 11 s: no pause, no cancel, no stop
      await clock.advanceTo(13999);
      expect(since(), isEmpty);
      await clock.advanceTo(14000);
      expect(since(), ['14000:stop:$b']);
      await clock.advanceTo(16499);
      expect(res, isNull);
      expect(since(), ['14000:stop:$b']);
      await clock.advanceTo(16500);
      expect(since(), ['14000:stop:$b', '16500:cancel:-']); // the abort
      expect(res!.error, 'aborted');
    });

    test('silent B: the watchdog ends it at 14 s (2 s + 12 s) with audio-capture, the mic still available (#1354)', () async {
      final turn = listener.listen(locale: 'es-US', limit: _six);
      SpeechResult? res;
      unawaited(turn.result.then((r) => res = r));
      await _pump();
      final a = n.lastSession;
      await clock.advanceTo(2000);
      n.outcome(a, error: 'error_assets_not_installed');
      await _pump();
      expect(n.listens, hasLength(2));
      await clock.advanceTo(12000); // A's old watchdog would fire here
      expect(res, isNull);
      await clock.advanceTo(13999);
      expect(res, isNull);
      expect(await listener.available(), isTrue);
      await clock.advanceTo(14000);
      expect(res!.error, 'audio-capture');
      expect(speechErrorKindOf(res!), SpeechErrorKind.captureTimeout);
      expect(await listener.available(), isTrue);
      expect(n.log.where((l) => l.contains(':stop:')), isEmpty);
    });

    test(
      'a first attempt that listens at once keeps its 6 s from the listening',
      () async {
        final turn = listener.listen(locale: 'es-US', limit: _six);
        SpeechResult? res;
        unawaited(turn.result.then((r) => res = r));
        await _pump();
        final a = n.lastSession;
        await clock.advanceTo(3000);
        n.status(a, 'listening');
        await clock.advanceTo(8999);
        expect(n.log.where((l) => l.contains(':stop:')), isEmpty);
        await clock.advanceTo(9000);
        expect(n.log.last, '9000:stop:$a');
        n.result(a);
        n.status(a, 'notListening');
        n.outcome(a);
        await _pump();
        expect(res!.alternatives, ['hola']);
        expect(res!.error, isNull);
      },
    );
  });

  group('transient native failures never turn speaking off (#1354)', () {
    for (final (code, kind) in [
      ('error_network', SpeechErrorKind.network),
      ('error_server_disconnected', SpeechErrorKind.network),
      ('error_audio_error', SpeechErrorKind.audioCapture),
      ('error_busy', SpeechErrorKind.interrupted),
      (
        'error_speech_recognizer_connection_interrupted',
        SpeechErrorKind.interrupted,
      ),
    ]) {
      test('$code: a retryable end; the next turn listens and hears', () async {
        final plugin = _FakeNative()..errorAlwaysMsg = code;
        final listener = PhoneSpeech(plugin: plugin).listener();
        expect(await listener.available(), isTrue);
        final res = await listener.listen(locale: 'es-US', limit: _six).result;
        expect(speechErrorKindOf(res), kind);
        expect(speechErrorKindOf(res).retryable, isTrue);
        expect(await listener.available(), isTrue);
        plugin.errorAlwaysMsg = null;
        final next = await listener.listen(locale: 'es-US', limit: _six).result;
        expect(next.alternatives, ['hola']);
        expect(next.error, isNull);
      });
    }
  });
}
