// The "Start review" button or the done line uses the one serving rule in
// coqui_contracts (page 15: picture pair OR a heard sentence that scores it).
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Text;
import 'package:flutter/foundation.dart' show Key;

import 'support.dart';

RepasoSentence _sentence([
  String story = 's1',
  String text = 'Abuela pone la mesa.',
]) => RepasoSentence(
  clip: 'a-$story',
  story: story,
  text: text,
  tokens: const ['abuela', 'pone', 'la', 'mesa'],
  forbidden: const ['mesa'],
  forHearing: true,
  forBuilding: false,
);

RepasoData _games() => RepasoData(
  sentences: [_sentence('s1'), _sentence('s2', 'El sol brilla.')],
  words: [
    RepasoWord(
      word: 'puerta',
      place: 'casa',
      scoring: RepasoScoring.cual,
      pairLines: [RepasoPairLine(clip: 'p', text: 'Esta es la puerta.')],
    ),
    RepasoWord(
      word: 'mesa',
      place: 'casa',
      scoring: RepasoScoring.queOyes,
      sentences: const [0],
    ),
    RepasoWord(
      word: 'sol',
      place: 'casa',
      scoring: RepasoScoring.queOyes,
      sentences: const [1],
    ),
    RepasoWord(word: 'luna', place: 'casa', scoring: RepasoScoring.queOyes),
  ],
);

Rig _rig({
  RepasoData? games,
  bool played = true,
  bool puertaDue = true,
  bool mesaDue = true,
}) {
  final course = madeCourse(
    places: [
      place('casa', 1, 'La casa', ['s1', 's2']),
    ],
    stories: {
      's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
      's2': {'title': 'S2', 'focus_words': <String>[], 'clips': {}},
    },
    pairs: ['puerta'],
  )..repaso = games;
  final rig = Rig(course: course);
  if (played) rig.played('s1');
  rig.word('puerta', ear: 1, due: puertaDue ? -1 : 30);
  rig.word('mesa', ear: 1, due: mesaDue ? -1 : 30);
  rig.word('sol', ear: 1, due: 30);
  rig.word('luna', ear: 1, due: 30);
  return rig;
}

Text _dueText(WidgetTester tester, String word, String line) =>
    tester.widget<Text>(
      find.descendant(of: wordRow(word), matching: find.text(line)),
    );

void main() {
  testWidgets(
    'a due word Repaso cannot serve is in no count and reads back in a story; answering the served word clears the card',
    (tester) async {
      final rig = _rig(games: _games(), puertaDue: false, mesaDue: true);
      // sol: due, no pair, no sentence.
      rig.word('sol', ear: 1, due: -1);
      await pumpTab(tester, rig);

      expect(dueCardCount(tester), '1');
      final btn = reviewButton(tester);
      expect((btn.label, btn.enabled), (WordsWording.startReview, true));
      final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect(chart.items.first.label, WordsWording.bucketToday);
      expect(chart.items.first.value, 1);

      final sol = _dueText(tester, 'sol', WordsWording.backInStory);
      expect(sol.style?.color, NocheColors.label);
      expect(sol.style?.color, isNot(NocheColors.next));
      final mesa = _dueText(tester, 'mesa', WordsWording.backToday);
      expect(mesa.style?.color, NocheColors.next);

      // mesa is answered. The fake store keeps no schedule, so the test sets
      // the return date the real store would have set.
      rig.progress.answer('mesa', Skill.ear, ok: true);
      rig.word('mesa', ear: 2, due: 3);
      await tester.pumpAndSettle();

      expect(dueCardCount(tester), '0');
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(find.byKey(const Key('words-review-done')), findsOneWidget);
      expect(find.text(WordsWording.practiceNow), findsOneWidget);
      expect(
        _dueText(tester, 'sol', WordsWording.backInStory).style?.color,
        NocheColors.label,
      );
    },
  );

  testWidgets(
    'buildWordsViewSync: an unservable scheduled listening row is in a story, in no column, after dated rows; the counts agree with hasReviewDue',
    (tester) async {
      final rig = _rig(games: _games(), puertaDue: false, mesaDue: true);
      rig.word('sol', ear: 1, due: -1);
      rig.word('luna', ear: 1, due: 30);
      await rig.services.course.load();
      final v = buildWordsViewSync(rig.services);
      final sol = v.listening.rows.firstWhere((r) => r.record.w == 'sol');
      expect(sol.inStory, isTrue);
      expect(sol.bucket, isNull);
      expect(sol.isDueToday, isFalse);
      expect(sol.daysUntilDue, 0);
      expect(sol.dueLine, WordsWording.backInStory);
      final luna = v.listening.rows.firstWhere((r) => r.record.w == 'luna');
      expect(luna.inStory, isFalse);
      expect(luna.bucket, isNull);
      expect(luna.isDueToday, isFalse);
      expect(luna.daysUntilDue, 30);
      expect(luna.dueLine, '');
      final order = [for (final r in v.listening.rows) r.record.w];
      expect(order.indexOf('sol'), greaterThan(order.indexOf('puerta')));
      expect(order.indexOf('luna'), greaterThan(order.indexOf('puerta')));
      expect(v.listening.totalWords, 2);
      expect(v.listening.buckets.total, 2);
      expect(v.listening.dueToday, 1);
      expect(v.listening.buckets.today, 1);
      expect(v.hasReviewDue, isTrue);
      // Speaking is unchanged.
      expect(v.speaking.rows.any((r) => r.inStory), isFalse);
    },
  );

  testWidgets(
    'with games data: a due word with no picture pair that a heard sentence can score shows Start review',
    (tester) async {
      await pumpTab(tester, _rig(games: _games(), puertaDue: false));
      final btn = reviewButton(tester);
      expect((btn.label, btn.enabled), (WordsWording.startReview, true));
      expect(reviewDoneText(tester), isNull);
      expect(dueCardCount(tester), '1');
    },
  );

  testWidgets(
    'with no games data: only picture-pair due words show Start review; otherwise the done line',
    (tester) async {
      await pumpTab(tester, _rig(puertaDue: false, mesaDue: true));
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      // puerta (a pair word) returns in 30 days; mesa has no pair.
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(1, WordsWording.backInWeeks(4)),
      );
      // mesa is due but has no pair and there is no games data: Repaso can't
      // serve it, so the due card does not count it.
      expect(dueCardCount(tester), '0');
    },
  );

  testWidgets(
    'a word Repaso cannot serve (its sentence is of an unplayed story) does not show Start review',
    (tester) async {
      await pumpTab(
        tester,
        _rig(games: _games(), played: false, puertaDue: false, mesaDue: true),
      );
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(reviewDoneText(tester), isNotNull);
      // The picture pair for puerta is still available for practice.
      expect(find.text(WordsWording.practiceNow), findsOneWidget);
    },
  );

  testWidgets(
    'only a word with no pair that games data can ask counts for the done line; without it Repaso has nothing yet',
    (tester) async {
      final withData = _rig(games: _games(), puertaDue: false, mesaDue: false);
      withData.word('puerta', ear: 0);
      await pumpTab(tester, withData);
      // mesa (served by a sentence) returns in 30 days; sol, luna are not served.
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(1, WordsWording.backInWeeks(4)),
      );

      final without = _rig(puertaDue: false, mesaDue: false);
      without.word('puerta', ear: 0);
      await pumpTab(tester, without);
      expect(reviewDoneText(tester), WordsWording.nothingToReview);
    },
  );

  testWidgets(
    'listening.dueToday, buckets.today, and dueCardCount match RepasoServing.dueTodayCount across normal, later-today, parked, unservable, added, and duplicate-case keys',
    (tester) async {
      final now = DateTime(2026, 11, 30, 15).millisecondsSinceEpoch;
      final laterToday = (now + 10 * 60 * 1000).toDouble();
      final course =
          madeCourse(
              places: [
                place('casa', 1, 'La casa', ['s1', 's2']),
              ],
              stories: {
                's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
                's2': {'title': 'S2', 'focus_words': <String>[], 'clips': {}},
              },
              pairs: ['puerta', 'casa', 'ventana'],
            )
            ..repaso = RepasoData(
              sentences: [_sentence('s1'), _sentence('s2', 'El sol brilla.')],
              words: [
                RepasoWord(
                  word: 'puerta',
                  place: 'casa',
                  scoring: RepasoScoring.cual,
                  pairLines: [
                    RepasoPairLine(clip: 'p', text: 'Esta es la puerta.'),
                  ],
                ),
                RepasoWord(
                  word: 'casa',
                  place: 'casa',
                  scoring: RepasoScoring.cual,
                  pairLines: [
                    RepasoPairLine(clip: 'c', text: 'Esta es la casa.'),
                  ],
                ),
                RepasoWord(
                  word: 'ventana',
                  place: 'casa',
                  scoring: RepasoScoring.cual,
                  pairLines: [
                    RepasoPairLine(clip: 'v', text: 'Esta es la ventana.'),
                  ],
                ),
                RepasoWord(
                  word: 'sol',
                  place: 'casa',
                  scoring: RepasoScoring.queOyes,
                  sentences: const [1],
                ),
              ],
            );

      final rig = Rig(course: course, clock: FakeClock(now));
      rig.played('s1');
      // 1. Due now (servable).
      rig.word('puerta', ear: 1, due: -1);
      // 2. Due later today, unparked (servable).
      rig.word('casa', ear: 2, dueMs: laterToday);
      // 3. Parked until later today (excluded from dueTodayCount!).
      rig.word(
        'ventana',
        ear: 2,
        dueMs: laterToday,
        earAparc: laterToday.toInt(),
      );
      // 4. Unservable word due now (excluded).
      rig.word('sol', ear: 1, due: -1);
      // 5. Duplicate-case key of 'puerta' (must not double-count!).
      rig.word('Puerta', ear: 1, due: -1);
      // 6. Added word with meaning (servable, due today).
      rig.progress.addAddedWord(
        AddedWord(word: 'zapato', meaning: 'shoe', addedAt: now),
      );

      await rig.services.course.load();
      final servingCount = repasoServing(
        rig.course,
        rig.progress,
      )!.dueTodayCount(atMs: rig.now);
      expect(servingCount, 3); // puerta, casa, zapato.

      final v = buildWordsViewSync(rig.services);
      expect(v.listening.dueToday, servingCount);
      expect(v.listening.buckets.today, servingCount);
      expect(v.hasReviewDue, isTrue);
      expect(v.parkedTodayCount, 1);

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '$servingCount');
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
    },
  );
}
