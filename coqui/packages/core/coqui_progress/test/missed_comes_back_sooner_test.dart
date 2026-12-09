// Coquí, not palabras.js: a word missed while it is not due yet comes back sooner than a word
// answered right. The recordings of palabras.js are replayed in replay_test.dart.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z
const _tenMinutes = 10 * 60000;

PalabrasStore _store({
  MemoryKeyValueStore? kv,
  SettableClock? clock,
  bool palabrasJsIntroMiss = false,
}) => PalabrasStore(
  kv ?? MemoryKeyValueStore(key: PalabrasStore.storageKey),
  clock ?? SettableClock(_t0),
  palabrasJsIntroMiss: palabrasJsIntroMiss,
  utcOffset: Duration.zero,
);

/// The ear record of [w] as the store keeps it.
Map<String, dynamic> _ear(PalabrasStore s, String w) =>
    ((s.raw['palabras'] as Map)[w] as Map)['ear'] as Map<String, dynamic>;

int _due(PalabrasStore s, String w) => (_ear(s, w)['due'] as num).toInt();

/// "Today 4:00 UTC, plus 24 hours" from [t].
int _nextMorning(int t) {
  final d = DateTime.fromMillisecondsSinceEpoch(t, isUtc: true);
  return DateTime.utc(d.year, d.month, d.day, 4).millisecondsSinceEpoch +
      const Duration(days: 1).inMilliseconds;
}

/// At 10 minutes after [t] only 'agua' (missed) is due; when 'casa' (right) comes due too,
/// 'agua' is listed first.
void _expectMissedFirst(PalabrasStore s, SettableClock clock, int t) {
  expect(_due(s, 'agua'), t + _tenMinutes);
  expect(_due(s, 'agua'), lessThan(_due(s, 'casa')));

  clock.now = t + _tenMinutes;
  expect(s.due(Skill.ear), ['agua']);

  clock.now = _due(s, 'casa');
  expect(s.due(Skill.ear), ['agua', 'casa']);
}

void main() {
  test('Repaso practice: of two new words the missed one is due first', () {
    final clock = SettableClock(_t0);
    final s = _store(clock: clock);
    // the right one first, so that the order of the records is not the order asked for
    s.answer('casa', Skill.ear, ok: true, intro: true);
    s.answer('agua', Skill.ear, ok: false, intro: true);

    expect(_due(s, 'casa'), _nextMorning(_t0));
    expect(_ear(s, 'agua')['gap'], 1);
    expect(_ear(s, 'agua')['fallos'], 0);
    expect(_ear(s, 'agua')['etapa'], 1);
    expect(_ear(s, 'casa')['etapa'], 2);
    _expectMissedFirst(s, clock, _t0);
  });

  test('due words: the missed one is due first', () {
    final clock = SettableClock(_t0);
    final s = _store(clock: clock);
    s.heard('casa');
    s.heard('agua');
    final t = _nextMorning(_t0) + 60000;
    clock.now = t;
    expect(s.due(Skill.ear), ['casa', 'agua']);

    s.answer('casa', Skill.ear, ok: true);
    s.answer('agua', Skill.ear, ok: false);

    _expectMissedFirst(s, clock, t);
  });

  test('a story: the missed word is due 10 minutes after it', () {
    final clock = SettableClock(_t0);
    final s = _store(clock: clock);
    s.storyFinished(
      StoryResult(
        id: 'la-lluvia',
        focusWords: ['casa', 'agua'],
        log: [
          Decision(word: 'casa', ok: true, ms: 400),
          Decision(word: 'agua', ok: false, ms: 400),
        ],
      ),
    );

    expect(_due(s, 'casa'), _nextMorning(_t0));
    _expectMissedFirst(s, clock, _t0);
  });

  test('a wrong intro answer keeps a tricky word on the short retry', () {
    final clock = SettableClock(_t0);
    final s = _store(clock: clock);
    s.heard('agua');
    for (var i = 0; i < 3; i++) {
      s.answer('agua', Skill.ear, ok: false);
    }
    expect(_due(s, 'agua'), _t0 + _tenMinutes);
    expect(_ear(s, 'agua')['marca'], 1);

    clock.now = _t0 + 60000;
    s.answer('agua', Skill.ear, ok: false, intro: true);

    expect(_ear(s, 'agua')['aparcada'], 0);
    expect(_ear(s, 'agua')['fallos'], 0);
    expect(_ear(s, 'agua')['marca'], 1);
    expect(_due(s, 'agua'), clock.now + _tenMinutes);
  });

  test('a servable word returns to Repaso after the third miss', () {
    final clock = SettableClock(_t0);
    final s = _store(clock: clock)..heard('casa');
    final repaso = RepasoServing(
      progress: s,
      data: RepasoData(
        sentences: [],
        words: [
          RepasoWord(
            word: 'casa',
            place: 'frente',
            scoring: RepasoScoring.cual,
            pairLines: [RepasoPairLine(clip: 'cual-casa', text: 'la casa')],
          ),
        ],
      ),
      pairs: [
        ReviewPair(
          word: 'casa',
          say: 'cual-casa',
          scene: 'frente',
          yes: PictureSpec(cam: [0, 0, 1]),
          no: PictureSpec(cam: [1, 0, 1]),
        ),
      ],
    );
    for (var i = 0; i < 3; i++) {
      s.answer('casa', Skill.ear, ok: false);
      if (i < 2) clock.now += _tenMinutes;
    }

    expect(repaso.canServe('casa'), isTrue);
    clock.now += _tenMinutes - 1;
    expect(repaso.dueToday(), isEmpty);
    // A session with an explicit clock also includes reviews due later that day.
    expect(repaso.dueToday(atMs: clock.now), ['casa']);
    clock.now++;
    expect(repaso.dueToday(), ['casa']);
  });

  test(
    'palabrasJsIntroMiss: a missed intro word waits for the next morning',
    () {
      final clock = SettableClock(_t0);
      final s = _store(clock: clock, palabrasJsIntroMiss: true);
      s.answer('casa', Skill.ear, ok: true, intro: true);
      s.answer('agua', Skill.ear, ok: false, intro: true);

      expect(_due(s, 'agua'), _nextMorning(_t0));
      expect(_due(s, 'agua'), _due(s, 'casa'));
      clock.now = _t0 + _tenMinutes;
      expect(s.due(Skill.ear), isEmpty);
    },
  );
}
