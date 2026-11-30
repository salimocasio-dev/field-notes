// The old review screen's session (lib/src/logic/review_session.dart) plays no praise line, by Salim's word: cual.js
// praised every answer (`bien`), the app does not, and puts no wait in its place. review_differential_test.dart turns
// the praise on to compare the rest of the port with the recorded runs; this checks the app's side, with the default
// session. The learner here is driven by the state of the session (the pictures are ready to be touched), not by the
// fixture's times.
import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_review/src/logic/review_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_catalog.dart';
import 'support/recording_store.dart';
import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';

class _Run {
  _Run(this.session, this.clips, this.rights);
  final ReviewSession session;
  final ScriptedClips clips;

  /// How many right touches the learner made (a right answer, or the shown right one after a miss).
  final int rights;
}

final _course = FixtureCatalog();
final _praiseIds = {
  _course.fixedClip('review_praise_right'),
  _course.fixedClip('review_praise_after_miss'),
};

/// Plays the scenario [sc] to its end. The learner touches the right picture when the sentence has ended, except on
/// the asks (by their order) in [miss], where it touches the other one; after a miss it touches the shown right one.
Future<_Run> _play(
  Map<String, dynamic> sc, {
  bool praise = false,
  Set<int> miss = const {},
}) async {
  final vt = VirtualTime();
  final clips = ScriptedClips(vt, ready: sc['clips'] != 'silent');
  final store = RecordingStore(
    vt,
    clock: FakeClock(sc['now'] as int),
    json: jsonEncode(sc['store']),
  );
  final session = ReviewSession(
    rng: CountingRng(Mulberry32(sc['seed'] as int)),
    clock: vt,
    course: _course,
    progress: store,
    clips: clips,
    wait: vt.wait,
    praise: praise,
  );
  session.prepare();
  await vt.settle();
  unawaited(session.run());
  await vt.settle();
  final touched = <int>{};
  final signTouched = <int>{};
  var rights = 0;
  void learner() {
    final ps = session.panels;
    if (ps == null || session.asks.isEmpty) return;
    final ask = session.asks.length - 1;
    final k = ps.indexWhere((x) => x.sign);
    if (k >= 0) {
      if (signTouched.add(ask)) {
        session.touch(k);
        rights++;
      }
    } else if (ps.every((x) => !x.pre) && touched.add(ask)) {
      final right = ps.indexWhere((x) => x.right);
      if (miss.contains(ask)) {
        session.touch(1 - right);
      } else {
        session.touch(right);
        rights++;
      }
    }
  }

  learner();
  for (var g = 0; g < 200000 && vt.fireNext(); g++) {
    await vt.settle();
    learner();
  }
  return _Run(session, clips, rights);
}

List<Map<String, dynamic>> _scenarios() {
  final fixture = readFixture('review_sessions.json');
  return [
    for (final s in fixture['sessions'] as List)
      (s as Map<String, dynamic>)['scenario'] as Map<String, dynamic>,
  ];
}

void main() {
  final scenarios = _scenarios();
  Map<String, dynamic> named(String start) =>
      scenarios.firstWhere((s) => (s['name'] as String).startsWith(start));

  test('a session with right answers and misses plays no praise line, and the right-answer sound stays', () async {
    final sc = named('7 due: a miss first');
    final r = await _play(sc, miss: {0, 3});
    expect(r.session.end, isNotNull);
    expect(
      r.session.secondAnswers,
      isNotEmpty,
      reason: 'a missed word was asked again',
    );
    expect(r.session.answers.any((a) => a.ok), isTrue);
    expect(r.session.answers.any((a) => !a.ok), isTrue);
    final ids = [for (final p in r.clips.plays) p['id']];
    for (final id in _praiseIds) {
      expect(ids, isNot(contains(id)));
    }
    // the tones of sfxRight, once for each right touch (the one after a miss included)
    for (final hz in [784, 1047, 1319]) {
      expect(
        r.clips.tones.where((t) => t['hz'] == hz).length,
        r.rights,
        reason: '$hz Hz once for each right touch',
      );
    }
    expect(r.rights, greaterThan(r.session.answers.where((a) => a.ok).length));
  });

  test('no wait in the praise\'s place: the next sentence follows the right tone by the ask\'s own gap only', () async {
    final sc = named('3 due, all right');
    final off = await _play(sc);
    final on = await _play(sc, praise: true);

    int firstAfterRight(_Run r) {
      final tone = r.clips.tones.firstWhere((t) => t['hz'] == 784)['t'] as int;
      final next = r.clips.plays.firstWhere(
        (p) => (p['t'] as int) >= tone && !_praiseIds.contains(p['id']),
      );
      return (next['t'] as int) - tone;
    }

    // with the praise off, the first clip to play after the right tone is the next ask's sentence
    final tone = off.clips.tones.firstWhere((t) => t['hz'] == 784)['t'] as int;
    final nextPlay = off.clips.plays.firstWhere((p) => (p['t'] as int) >= tone);
    expect(_praiseIds, isNot(contains(nextPlay['id'])));
    final praiseLen = clipLength(_course.fixedClip('review_praise_right'));
    expect(
      firstAfterRight(on) - firstAfterRight(off),
      greaterThanOrEqualTo(300 + praiseLen + 350),
    );
  });

  test('the session preloads no praise clip', () async {
    final sc = named('7 due: a miss first');
    final vt = VirtualTime();
    final clips = ScriptedClips(vt);
    final session = ReviewSession(
      rng: CountingRng(Mulberry32(sc['seed'] as int)),
      clock: vt,
      course: _course,
      progress: RecordingStore(
        vt,
        clock: FakeClock(sc['now'] as int),
        json: jsonEncode(sc['store']),
      ),
      clips: clips,
      wait: vt.wait,
    );
    session.prepare();
    await vt.settle();
    expect(clips.preloaded, isNotEmpty);
    for (final id in _praiseIds) {
      expect(clips.preloaded, isNot(contains(id)));
    }
  });

  test('every fixture scenario ends with no praise line played', () async {
    for (final sc in scenarios) {
      final r = await _play(sc);
      expect(r.session.end, isNotNull, reason: '${sc['name']} ends');
      final ids = {for (final p in r.clips.plays) p['id']};
      expect(
        ids.intersection(_praiseIds),
        isEmpty,
        reason: '${sc['name']} plays no praise',
      );
    }
  });
}
