// The phone's voice beside the real player: what goes where, and that a voice that fails or never ends cannot hold a
// review.
import 'dart:async';

import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_review/src/logic/phone_voice.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/support/virtual_time.dart';

class _Voice {
  final List<(String, String)> said = [];
  int stops = 0;

  /// The lines still being said.
  final List<Completer<bool>> open = [];

  Future<bool> speak(String text, {required String locale}) {
    said.add((text, locale));
    final c = Completer<bool>();
    open.add(c);
    return c.future;
  }

  /// When set, a stop completes only when this does.
  Completer<void>? stopGate;

  /// When true, each stop waits for its own gate in [gates].
  bool gateEach = false;
  final List<Completer<void>> gates = [];

  Future<void> stop() async {
    stops++;
    if (gateEach) {
      final c = Completer<void>();
      gates.add(c);
      await c.future;
    }
    final g = stopGate;
    if (g != null) await g.future;
  }
}

({PhoneVoiceClips clips, FakeClipPlayer inner, _Voice voice, VirtualTime vt})
_make({bool voiced = true, bool Function(String locale)? canSpeak}) {
  final inner = FakeClipPlayer();
  final voice = _Voice();
  final vt = VirtualTime();
  final clips = PhoneVoiceClips(
    inner: inner,
    locale: 'es-US',
    wait: vt.wait,
    speakText: voiced ? voice.speak : null,
    stopSpeaking: voiced ? voice.stop : null,
    canSpeakText: canSpeak,
  );
  return (clips: clips, inner: inner, voice: voice, vt: vt);
}

/// What [f] has completed with so far, or null.
bool? Function() _watch(Future<bool> f) {
  bool? got;
  unawaited(f.then((v) => got = v));
  return () => got;
}

void main() {
  test('a spoken id names its text; a recorded one does not', () {
    expect(phoneVoiceText(phoneVoiceId('el zapato')), 'el zapato');
    expect(phoneVoiceText('casa_1'), isNull);
  });

  test(
    'a spoken id goes to the voice with the locale, the rest to the player',
    () async {
      final m = _make();
      expect(await m.clips.play('casa_1'), isTrue);
      expect(m.inner.played, ['casa_1']);
      expect(m.voice.said, isEmpty);

      final said = _watch(m.clips.play(phoneVoiceId('el zapato')));
      expect(m.voice.said, [('el zapato', 'es-US')]);
      expect(m.inner.played, ['casa_1']);
      expect(said(), isNull);
      m.voice.open.single.complete(true);
      await m.vt.settle();
      expect(said(), isTrue);
      // the limit passing later stops nothing
      await m.vt.runUntil(() => false);
      expect(m.voice.stops, 0);
    },
  );

  test('preload hands recordings to the player and reports spoken ids with no voice', () async {
    final with_ = _make();
    with_.inner.failing = {'b'};
    expect(await with_.clips.preload(['a', 'voz:uno', 'b']), ['b']);
    expect(with_.inner.preloaded, ['a', 'b']);

    for (final without in [
      _make(voiced: false),
      _make(canSpeak: (_) => false),
    ]) {
      without.inner.failing = {'b'};
      expect(await without.clips.preload(['voz:uno', 'a', 'b', 'voz:uno']), [
        'voz:uno',
        'b',
      ]);
      expect(without.inner.preloaded, ['a', 'b']);
      expect(without.clips.hasVoice, isFalse);
      expect(await without.clips.play('voz:uno'), isFalse);
      expect(without.voice.said, isEmpty);
    }
  });

  test('muted: the voice is not asked, and muting stops it', () async {
    final m = _make();
    final said = _watch(m.clips.play('voz:uno'));
    m.clips.muted = true;
    expect(m.inner.muted, isTrue);
    await m.vt.settle();
    expect(said(), isFalse);
    expect(m.voice.stops, 1);

    expect(await m.clips.play('voz:dos'), isFalse);
    expect(m.voice.said, [('uno', 'es-US')]);
    m.clips.muted = false;
    expect(m.inner.muted, isFalse);
  });

  test('a voice that throws, at once or later, says nothing', () async {
    final vt = VirtualTime();
    for (final SpeakText speak in [
      (text, {required locale}) => throw StateError('no voice'),
      (text, {required locale}) => Future.error(StateError('no voice')),
    ]) {
      final clips = PhoneVoiceClips(
        inner: FakeClipPlayer(),
        locale: 'es-US',
        wait: vt.wait,
        speakText: speak,
      );
      expect(await clips.play('voz:uno'), isFalse);
    }
  });

  test('a voice that never ends is given up after a limit that grows with the line', () async {
    final m = _make();
    final short = _watch(m.clips.play('voz:uno'));
    await m.vt.advance(4000 + 150 * 3 - 1);
    expect(short(), isNull);
    await m.vt.advance(1);
    expect(short(), isFalse);
    expect(m.voice.stops, 1);

    final given = _watch(
      m.clips.play('voz:uno', limit: const Duration(seconds: 1)),
    );
    await m.vt.advance(1000);
    expect(given(), isFalse);
    expect(m.voice.stops, 2);
  });

  test(
    'stop ends both, and an older limit does not cut a newer line',
    () async {
      final m = _make();
      final first = _watch(m.clips.play('voz:uno'));
      await m.vt.advance(2000);
      await m.clips.stop();
      expect(m.inner.stops, 1);
      expect(m.voice.stops, 1);
      expect(first(), isFalse);

      final second = _watch(m.clips.play('voz:dos y tres'));
      // past the first line's limit, not the second's
      await m.vt.advance(3000);
      expect(second(), isNull);
      expect(m.voice.stops, 1);
      m.voice.open.last.complete(true);
      await m.vt.settle();
      expect(second(), isTrue);
    },
  );

  test('a stop that completes later: the next line is spoken only after it, and true at its end', () async {
    final m = _make();
    final first = _watch(m.clips.play('voz:uno'));
    await m.vt.advance(10);
    final gate = m.voice.stopGate = Completer<void>();
    unawaited(m.clips.stop());
    await m.vt.advance(10);
    expect(first(), isFalse);
    final second = _watch(m.clips.play('voz:dos'));
    await m.vt.advance(100);
    expect(m.voice.said, hasLength(1));
    expect(second(), isNull);
    gate.complete();
    await m.vt.advance(10);
    expect(m.voice.said.map((e) => e.$1), ['uno', 'dos']);
    m.voice.open.last.complete(true);
    await m.vt.settle();
    expect(second(), isTrue);
  });

  test('stopped again while it waits for the stop: the line is never spoken, and false', () async {
    final m = _make();
    unawaited(m.clips.play('voz:uno'));
    await m.vt.advance(10);
    m.voice.stopGate = Completer<void>();
    unawaited(m.clips.stop());
    await m.vt.advance(10);
    final second = _watch(m.clips.play('voz:dos'));
    await m.vt.advance(100);
    unawaited(m.clips.stop());
    await m.vt.advance(10);
    expect(second(), isFalse);
    m.voice.stopGate!.complete();
    await m.vt.advance(10);
    expect(m.voice.said.map((e) => e.$1), ['uno']);
  });

  test(
    'a stop that never completes: the line returns false at the limit',
    () async {
      final m = _make();
      unawaited(m.clips.play('voz:uno'));
      await m.vt.advance(10);
      m.voice.stopGate = Completer<void>();
      unawaited(m.clips.stop());
      await m.vt.advance(10);
      final second = _watch(
        m.clips.play('voz:dos', limit: const Duration(seconds: 1)),
      );
      await m.vt.advance(999);
      expect(second(), isNull);
      await m.vt.advance(1);
      expect(second(), isFalse);
      expect(m.voice.said.map((e) => e.$1), ['uno']);
    },
  );

  test(
    'two stops finishing in reverse order: the third line waits for both',
    () async {
      final m = _make();
      m.voice.gateEach = true;
      unawaited(m.clips.play('voz:uno'));
      await m.vt.advance(10);
      unawaited(m.clips.stop());
      await m.vt.advance(10);
      final second = _watch(m.clips.play('voz:dos'));
      await m.vt.advance(10);
      unawaited(m.clips.stop());
      await m.vt.advance(10);
      expect(second(), isFalse);
      expect(m.voice.gates, hasLength(2));
      final third = _watch(m.clips.play('voz:tres'));
      await m.vt.advance(10);
      // the later stop is over, the earlier one is not
      m.voice.gates[1].complete();
      await m.vt.advance(100);
      expect(m.voice.said.map((e) => e.$1), ['uno']);
      expect(third(), isNull);
      m.voice.gates[0].complete();
      await m.vt.advance(10);
      expect(m.voice.said.map((e) => e.$1), ['uno', 'tres']);
      m.voice.open.last.complete(true);
      await m.vt.settle();
      expect(third(), isTrue);
    },
  );

  test('everything else is the real player', () async {
    final m = _make();
    await m.clips.unlock();
    m.clips.tone(440, wave: 'sine');
    m.clips.noiseBurst(vol: .5);
    m.clips.loop('rain', true);
    expect(m.inner.unlocked, isTrue);
    expect(m.inner.tones.single.hz, 440);
    expect(m.inner.noises, [.5]);
    expect(m.inner.looping, {'rain'});
  });
}
