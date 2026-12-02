@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/pcm_graph.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/speech/recognition.dart';
import 'package:coqui_platform/src/web/web_audio_graph.dart';
import 'package:coqui_platform/src/web/web_platform.dart' show browserFacts;
import 'package:coqui_platform/src/web/web_recognizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

// The interop parts, in Chrome: `flutter test --platform chrome`.

class _Voice implements PcmVoice {
  @override
  set volume(double v) {}
  @override
  void stop() {}
  @override
  Future<void> get done => Completer<void>().future;
}

class _Sink implements PcmSink {
  final List<Float32List> got = [];
  @override
  PcmVoice play(
    Float32List pcm, {
    required int rate,
    required Duration delay,
    required bool loop,
    required double volume,
    required String key,
  }) {
    got.add(pcm);
    return _Voice();
  }
}

class _Zero extends Stopwatch {
  @override
  int get elapsedMicroseconds => 0;
}

/// The browser's own rendering of [sound] (an OfflineAudioContext at 44.1 kHz) and the phone build's
/// (a PcmGraph), from the same juego.js code.
Future<(Float32List, Float32List)> _both(
  void Function(SoundCore c) sound,
  double seconds,
) async {
  const rate = 44100;
  final n = (seconds * rate).ceil();
  final oc = web.OfflineAudioContext(1.toJS, n, rate);
  sound(SoundCore(() => WebAudioGraph(oc), random: math.Random(7).nextDouble));
  final web.AudioBuffer b = await oc.startRendering().toDart;
  final browser = b.getChannelData(0).toDart;
  final sink = _Sink();
  sound(
    SoundCore(
      () => PcmGraph(sink, sampleRate: rate.toDouble(), clock: _Zero()),
      random: math.Random(7).nextDouble,
    ),
  );
  await Future<void>.delayed(Duration.zero);
  final phone = Float32List(n);
  // the phone's voices, mixed at their start (all start at 0 here, or at their own `at`)
  for (final p in sink.got) {
    for (var i = 0; i < p.length && i < n; i++) {
      phone[i] += p[i];
    }
  }
  return (Float32List.fromList(browser), phone);
}

/// The difference as a share of the browser's signal (root mean square).
double _rel(Float32List a, Float32List b) {
  var d = 0.0, s = 0.0;
  for (var i = 0; i < a.length; i++) {
    d += (a[i] - b[i]) * (a[i] - b[i]);
    s += a[i] * a[i];
  }
  return math.sqrt(d / s);
}

void main() {
  group('the phone\'s rendering matches the browser\'s live formulas', () {
    final tones = <String, (double, double, String, double, double?)>{
      'SFX.right (triangle)': (784, .1, 'triangle', .14, null),
      'SFX.blip (sine, a rising ramp)': (520, .06, 'sine', .07, 640),
      'SFX.hop (square)': (320, .07, 'square', .025, 520),
      'SFX.creak (sawtooth)': (210, .5, 'sawtooth', .025, 120),
      'SFX.swoop (sine, falling)': (1800, .35, 'sine', .04, 600),
      'SFX.bonk (square, falling)': (600, .06, 'square', .05, 200),
    };
    for (final e in tones.entries) {
      test(e.key, () async {
        final (f0, dur, wave, vol, f1) = e.value;
        final (browser, phone) = await _both(
          (c) => c.tone(f0, 0, dur, wave, vol, f1),
          dur + .02,
        );
        final r = _rel(browser, phone);
        printOnFailure(
          '${e.key}: rms difference ${(r * 100).toStringAsFixed(2)} %',
        );
        expect(r, lessThan(.02));
      });
    }
    test(
      'SFX.trueno (the noise through the moving lowpass, its envelope)',
      () async {
        final (browser, phone) = await _both((c) => c.trueno(), 1.6);
        final r = _rel(browser, phone);
        printOnFailure(
          'trueno: rms difference ${(r * 100).toStringAsFixed(2)} %',
        );
        expect(r, lessThan(.02));
      },
    );
  });

  group('Web Audio by interop', () {
    test('a clip decodes, and its marks are its ClipInfo\'s', () async {
      final ctx = web.OfflineAudioContext(1.toJS, 44100, 44100);
      final core = SoundCore(() => WebAudioGraph(ctx));
      final wavBytes = _wav(44100, 1.0);
      final p = GraphClipPlayer(
        core: core,
        clipInfo: (id) => ClipInfo(
          id: id,
          who: 'narr',
          text: '',
          startMs: 100,
          endMs: 900,
          url: 'audio/$id.wav',
        ),
        base: Uri.parse('https://example.test/'),
        fetch: (_) async => wavBytes,
      );
      expect(await p.preload(['a']), isEmpty);
      final c = core.clips['a']!;
      expect(c.t0, .1);
      expect(c.t1, .9);
      expect(c.buf.duration, closeTo(1, .01));
    });

    test(
      'playAtRate slows playback in Web Audio without reading past endMs',
      () async {
        const sr = 22050;
        final ctx = web.OfflineAudioContext(1.toJS, sr, sr);
        final core = SoundCore(() => WebAudioGraph(ctx));
        final p = GraphClipPlayer(
          core: core,
          clipInfo: (id) => ClipInfo(
            id: id,
            who: 'narr',
            text: '',
            startMs: 0,
            endMs: 400,
            url: 'audio/$id.wav',
          ),
          base: Uri.parse('https://example.test/'),
          fetch: (_) async => _wav(sr, 1.0),
        );
        expect(await p.preload(['a']), isEmpty);
        // Overwrite buffer: first 0.4 s = +0.5, remaining 0.6 s = -0.5.
        final buf = core.clips['a']!.buf;
        final samples = Float32List(buf.length);
        final boundary = (0.4 * sr).round();
        for (var i = 0; i < samples.length; i++) {
          samples[i] = i < boundary ? 0.5 : -0.5;
        }
        buf.fill(0, samples);

        // At rate 0.5, 0.4 s of buffer plays for ~0.8 s without crossing into -0.5.
        unawaited(p.playAtRate('a', rate: 0.5));
        await Future<void>.delayed(Duration.zero);
        final rendered = await ctx.startRendering().toDart;
        final out = rendered.getChannelData(0).toDart;
        var positiveCount = 0;
        var negativeCount = 0;
        for (var i = 0; i < out.length; i++) {
          if (out[i] > 0.1) positiveCount++;
          if (out[i] < -0.1) negativeCount++;
        }
        expect(negativeCount, 0);
        expect(positiveCount, greaterThan((0.7 * sr).round()));
      },
    );

    test('a clip the browser cannot decode, and a clip with no ClipInfo, are reported; a retry tries again', () async {
      final core = SoundCore(
        () => WebAudioGraph(web.OfflineAudioContext(1.toJS, 44100, 44100)),
      );
      var served = Uint8List.fromList([1, 2, 3, 4]); // not audio
      var fetches = 0;
      final p = GraphClipPlayer(
        core: core,
        clipInfo: (id) => id == 'none'
            ? null
            : ClipInfo(
                id: id,
                who: 'narr',
                text: '',
                startMs: 0,
                endMs: 900,
                url: 'audio/$id.wav',
              ),
        base: Uri.parse('https://example.test/'),
        fetch: (_) async {
          fetches++;
          return served;
        },
      );
      expect(await p.preload(['bad', 'none', 'bad']), ['bad', 'none']);
      expect(fetches, 1);
      expect(core.clips, isEmpty);
      served = _wav(44100, 1.0);
      expect(await p.preload(['none', 'bad']), ['none']);
      expect(fetches, 2);
      expect(core.clips.keys, ['bad']);
      expect(await p.preload(['bad', 'none']), ['none']);
      expect(fetches, 2);
    });
  });

  group('speech recognition by interop', () {
    test('the browser has a recogniser here', () {
      expect(webRecognizerClass(), isNotNull);
    });
    test('a recognition in this browser ends with a clear result inside its limit', () async {
      final l = createSpeechListener();
      final sw = Stopwatch()..start();
      final t = l.listen(locale: 'es-US', limit: const Duration(seconds: 2));
      final r = await t.result.timeout(const Duration(seconds: 6));
      printOnFailure(
        'error ${r.error}, alternatives ${r.alternatives}, ${sw.elapsedMilliseconds} ms',
      );
      expect(r.error != null || r.alternatives.isNotEmpty, isTrue);
      expect(sw.elapsedMilliseconds, lessThan(2000 + 2500 + 500));
    });
  });

  group('WebRecognizer confidence & maxAlternatives (T3.1)', () {
    late JSFunction fakeCls;

    setUp(() {
      globalContext.callMethod<JSAny?>(
        'eval'.toJS,
        '''
        (function() {
          globalThis.__coquiFakeRecLast = null;
          globalThis.__CoquiFakeSpeechRecognition = function() {
            this.lang = '';
            this.interimResults = false;
            this.maxAlternatives = 1;
            this.continuous = false;
            this.onspeechstart = null;
            this.onspeechend = null;
            this.onaudioend = null;
            this.onresult = null;
            this.onerror = null;
            this.onend = null;
            globalThis.__coquiFakeRecLast = this;
          };
          globalThis.__CoquiFakeSpeechRecognition.prototype.start = function() {};
          globalThis.__CoquiFakeSpeechRecognition.prototype.stop = function() {};
          globalThis.__CoquiFakeSpeechRecognition.prototype.abort = function() {};
          globalThis.__coquiEmitResult = function(rec, resultLists) {
            var lists = resultLists.map(function(alts) {
              return {
                length: alts.length,
                item: function(i) { return alts[i]; }
              };
            });
            rec.onresult({
              results: {
                length: lists.length,
                item: function(i) { return lists[i]; }
              }
            });
          };
          globalThis.__coquiEmitEnd = function(rec) {
            rec.onend({});
          };
        })()
        '''
            .toJS,
      );
      fakeCls = globalContext.getProperty<JSFunction>(
        '__CoquiFakeSpeechRecognition'.toJS,
      );
    });

    tearDown(() {
      globalContext.callMethod<JSAny?>(
        'eval'.toJS,
        '''
        delete globalThis.__CoquiFakeSpeechRecognition;
        delete globalThis.__coquiFakeRecLast;
        delete globalThis.__coquiEmitResult;
        delete globalThis.__coquiEmitEnd;
        '''
            .toJS,
      );
    });

    RecognizerSpeechListener makeListener() => RecognizerSpeechListener(
      makeRecognizer: () => WebRecognizer(fakeCls),
      online: () async => true,
      micDenied: () async => false,
      unavailableThisSession: () => false,
      markUnavailable: () {},
      afterRecognition: () {},
      nowMs: () => 0,
    );

    void emitRawResult(String jsExpr) {
      globalContext.callMethod<JSAny?>(
        'eval'.toJS,
        'globalThis.__coquiEmitResult(globalThis.__coquiFakeRecLast, $jsExpr)'
            .toJS,
      );
    }

    void emitEnd() {
      globalContext.callMethod<JSAny?>(
        'eval'.toJS,
        'globalThis.__coquiEmitEnd(globalThis.__coquiFakeRecLast)'.toJS,
      );
    }

    test('WebRecognizer directly enforces maxAlternatives: 1 and extracts confidence', () {
      final rec = WebRecognizer(fakeCls);
      List<String>? gotAlts;
      double? gotConf;
      var called = false;
      rec.maxAlternatives = 1;
      rec.onresult = (alts, conf) {
        called = true;
        gotAlts = alts;
        gotConf = conf;
      };
      final jsRec = globalContext.getProperty<JSObject>(
        '__coquiFakeRecLast'.toJS,
      );
      expect(
        (jsRec.getProperty<JSNumber>('maxAlternatives'.toJS)).toDartInt,
        1,
      );

      emitRawResult(
        '[[{transcript: "pollo", confidence: 0.91}, {transcript: "bollo", confidence: 0.6}, {transcript: "rollo", confidence: 0.4}]]',
      );
      expect(called, isTrue);
      expect(gotAlts, ['pollo']);
      expect(gotConf, 0.91);
    });

    test('listener maxAlternatives: 1 writes JS maxAlternatives=1, caps alternatives, and preserves confidence', () async {
      final listener = makeListener();
      final turn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
        maxAlternatives: 1,
      );
      final jsRec = globalContext.getProperty<JSObject>(
        '__coquiFakeRecLast'.toJS,
      );
      expect(
        (jsRec.getProperty<JSNumber>('maxAlternatives'.toJS)).toDartInt,
        1,
      );

      emitRawResult(
        '[[{transcript: "pollo", confidence: 0.91}, {transcript: "bollo", confidence: 0.72}, {transcript: "rollo", confidence: 0.55}]]',
      );
      emitEnd();

      final res = await turn.result;
      expect(res.alternatives, ['pollo']);
      expect(res.topGuess, 'pollo');
      expect(res.confidence, 0.91);
    });

    test('default maxAlternatives (5) preserves multiple alternatives in order and populates confidence from item(0)', () async {
      final listener = makeListener();
      final turn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
      );
      final jsRec = globalContext.getProperty<JSObject>(
        '__coquiFakeRecLast'.toJS,
      );
      expect(
        (jsRec.getProperty<JSNumber>('maxAlternatives'.toJS)).toDartInt,
        5,
      );

      emitRawResult(
        '[[{transcript: "casa", confidence: 0.84}, {transcript: "caza", confidence: 0.62}, {transcript: "cosa", confidence: 0.41}]]',
      );
      emitEnd();

      final res = await turn.result;
      expect(res.alternatives, ['casa', 'caza', 'cosa']);
      expect(res.topGuess, 'casa');
      expect(res.confidence, 0.84);
    });

    test('normalizes 0, negative, NaN, Infinity, undefined confidence to null and clamps > 1.0', () async {
      final listener = makeListener();
      for (final jsConf in ['0', '-1', 'NaN', 'Infinity', 'undefined']) {
        final turn = listener.listen(
          locale: 'es-US',
          limit: const Duration(seconds: 6),
        );
        emitRawResult('[[{transcript: "hola", confidence: $jsConf}]]');
        emitEnd();
        final res = await turn.result;
        expect(res.alternatives, ['hola'], reason: 'jsConf=$jsConf');
        expect(res.topGuess, 'hola', reason: 'jsConf=$jsConf');
        expect(res.confidence, isNull, reason: 'jsConf=$jsConf');
      }

      final clampedTurn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
      );
      emitRawResult('[[{transcript: "hola", confidence: 1.5}]]');
      emitEnd();
      final clampedRes = await clampedTurn.result;
      expect(clampedRes.confidence, 1.0);
    });

    test('empty e.results and empty SpeechRecognitionResult safely return empty list and null confidence', () async {
      final listener = makeListener();

      final emptyResultsTurn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
      );
      emitRawResult('[]');
      emitEnd();
      final emptyResultsRes = await emptyResultsTurn.result;
      expect(emptyResultsRes.alternatives, isEmpty);
      expect(emptyResultsRes.topGuess, isNull);
      expect(emptyResultsRes.confidence, isNull);

      final emptyListTurn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
      );
      emitRawResult('[[]]');
      emitEnd();
      final emptyListRes = await emptyListTurn.result;
      expect(emptyListRes.alternatives, isEmpty);
      expect(emptyListRes.topGuess, isNull);
      expect(emptyListRes.confidence, isNull);
    });

    test('digit transcript passes through verbatim', () async {
      final listener = makeListener();
      final turn = listener.listen(
        locale: 'es-US',
        limit: const Duration(seconds: 6),
        maxAlternatives: 1,
      );
      emitRawResult('[[{transcript: "3", confidence: 0.88}]]');
      emitEnd();
      final res = await turn.result;
      expect(res.alternatives, ['3']);
      expect(res.topGuess, '3');
      expect(res.confidence, 0.88);
    });
  });

  group('storage, haptics, AppInfo', () {
    test(
      'localStorage: the old keys are read where the old app left them',
      () async {
        web.window.localStorage.setItem('coqui.juego.ult', '{"x":"b"}');
        web.window.localStorage.setItem('coqui.palabras.v1', '{"v":1}');
        final s = await openStorage();
        expect(s.space('juego').read('ult'), '{"x":"b"}');
        expect(s.progress.read('coqui.palabras.v1'), '{"v":1}');
        await s.space('leer').write('tam', '2');
        expect(web.window.localStorage.getItem('coqui.leer.tam'), '2');
        expect(web.window.localStorage.getItem('coqui.juego.ult'), '{"x":"b"}');
        await s.space('leer').delete('tam');
        expect(web.window.localStorage.getItem('coqui.leer.tam'), isNull);
        expect(web.window.localStorage.getItem('coqui.juego.ult'), '{"x":"b"}');
      },
    );
    test('AppInfo and a tick, in this browser', () {
      final i = createAppInfo();
      expect(i.isWeb, isTrue);
      expect(i.isIos, isFalse);
      expect(i.installed, browserFacts().standalone);
      createHaptics().tick();
    });
  });
}

/// A mono 16-bit WAV of a 440 Hz tone.
Uint8List _wav(int rate, double seconds) {
  final n = (rate * seconds).round();
  final b = ByteData(44 + n * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setInt16(
      44 + 2 * i,
      (8000 * math.sin(2 * math.pi * 440 * i / rate)).round(),
      Endian.little,
    );
  }
  return b.buffer.asUint8List();
}
