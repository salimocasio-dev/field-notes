// A word due later on today's local date reads "back today"; a word due on a
// later date reads as before. The clock is built from local time, so the tests
// pass in any time zone.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/text_rules.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Text;

import 'support.dart';

int _local(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime(y, m, d, h, min).millisecondsSinceEpoch;

const _tenMinutes = 10 * 60 * 1000;

FakeCourseCatalog _course(List<String> pairs) => madeCourse(
  places: [
    place('a', 1, 'Place one', ['s1']),
  ],
  stories: {
    's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
  },
  pairs: pairs,
);

Text _dueText(WidgetTester tester, String word, String line) =>
    tester.widget<Text>(
      find.descendant(of: wordRow(word), matching: find.text(line)),
    );

void main() {
  testWidgets(
    'a word due in 10 minutes reads back today; one due next morning reads back tomorrow',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final rig = Rig(
        course: _course(['casa', 'puerta']),
        clock: FakeClock(now),
      );
      rig.played('s1');
      rig.word('casa', ear: 2, dueMs: (now + _tenMinutes).toDouble());
      rig.word('puerta', ear: 2, dueMs: _local(2026, 12, 1, 8).toDouble());
      await pumpTab(tester, rig);

      final casa = _dueText(tester, 'casa', WordsWording.backToday);
      expect(casa.style?.color, NocheColors.label);
      expect(casa.style?.color, isNot(NocheColors.next));
      expect(
        _dueText(tester, 'puerta', WordsWording.backTomorrow).data,
        WordsWording.backTomorrow,
      );

      final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect(chart.items[0].label, WordsWording.bucketToday);
      expect(chart.items[0].value, 1);
      expect(chart.items[1].value, 1);

      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(reviewButton(tester), (
        label: WordsWording.startReview,
        enabled: true,
      ));
      expect(reviewDoneText(tester), isNull);
      expect(dueCardCount(tester), '1');

      final dueCard = tester.widget<NocheCard>(
        find.byKey(const Key('words-due-card')),
      );
      expect(dueCard.onPressed, isNotNull);
      expect(dueCard.semanticLabel, WordsWording.dueCardSemanticLabel(1));
      await tester.tap(find.byKey(const Key('words-review-button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('words-due-card')));
      await tester.pump();
      expect(rig.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
      expect(rig.haptics.ticks, 2);
    },
  );

  testWidgets(
    'later today but more than 12 hours away still reads back today',
    (tester) async {
      final now = _local(2026, 11, 30, 1);
      final rig = Rig(course: _course(['casa']), clock: FakeClock(now));
      rig.played('s1');
      rig.word('casa', ear: 2, dueMs: _local(2026, 11, 30, 23).toDouble());
      expect(daysUntilDue(_local(2026, 11, 30, 23), now), 0);
      await pumpTab(tester, rig);
      final v = buildWordsViewSync(rig.services);
      final row = v.listening.rows.single;
      expect(row.daysUntilDue, 0);
      expect(row.isDueToday, isFalse);
      expect(v.listening.buckets.today, 1);
      expect(v.hasReviewDue, isTrue);
      expect(
        _dueText(tester, 'casa', WordsWording.backToday).style?.color,
        NocheColors.label,
      );
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(
        tester
            .widget<NocheCard>(find.byKey(const Key('words-due-card')))
            .onPressed,
        isNotNull,
      );
    },
  );

  test('comesBack and daysUntilDue: today, tomorrow and across midnight', () {
    final now = _local(2026, 11, 30, 15);
    expect(comesBack(now + _tenMinutes, now), WordsWording.comesBackToday);
    expect(
      comesBack(_local(2026, 12, 1, 8), now),
      WordsWording.comesBackTomorrow,
    );
    final late = _local(2026, 11, 30, 23, 55);
    expect(daysUntilDue(_local(2026, 12, 1, 0, 5), late), 1);
    expect(sameLocalDate(_local(2026, 11, 30, 0, 1), late), isTrue);
    expect(sameLocalDate(_local(2026, 12, 1, 0, 1), late), isFalse);
  });

  testWidgets(
    'a listening word due later today that Repaso cannot serve is in no count and only reads back in a story when an unfinished story brings it',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final course =
          madeCourse(
              places: [
                place('casa', 1, 'Casa', ['s1', 's2']),
              ],
              stories: {
                's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
                's2': {'title': 'S2', 'focus_words': <String>[], 'clips': {}},
              },
              pairs: ['puerta'],
            )
            ..repaso = RepasoData(
              sentences: [
                RepasoSentence(
                  clip: 'c-luna',
                  story: 's2',
                  text: 'La luna.',
                  tokens: const ['la', 'luna'],
                  forbidden: const ['luna'],
                  forHearing: true,
                  forBuilding: false,
                ),
              ],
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
                  word: 'sol',
                  place: 'casa',
                  scoring: RepasoScoring.queOyes,
                ),
                RepasoWord(
                  word: 'luna',
                  place: 'casa',
                  scoring: RepasoScoring.queOyes,
                  sentences: const [0],
                ),
              ],
            );
      final rig = Rig(course: course, clock: FakeClock(now));
      rig.played('s1');
      rig.word('puerta', ear: 1, due: 30);
      rig.word('sol', ear: 1, dueMs: (now + _tenMinutes).toDouble());
      rig.word('luna', ear: 1, dueMs: (now + _tenMinutes).toDouble());

      final v = buildWordsViewSync(rig.services);
      final sol = v.listening.rows.firstWhere((r) => r.record.w == 'sol');
      expect(sol.inStory, isFalse);
      expect(sol.bucket, isNull);
      expect(sol.isDueToday, isFalse);
      expect(sol.dueLine, '');
      final luna = v.listening.rows.firstWhere((r) => r.record.w == 'luna');
      expect(luna.inStory, isTrue);
      expect(luna.bucket, isNull);
      expect(luna.isDueToday, isFalse);
      expect(luna.dueLine, WordsWording.backInStory);
      expect(v.listening.dueToday, 0);
      expect(v.listening.buckets.today, 0);
      expect(v.hasReviewDue, isFalse);

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '0');
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(
        tester
            .widget<NocheCard>(find.byKey(const Key('words-due-card')))
            .onPressed,
        isNull,
      );
      expect(
        _dueText(tester, 'luna', WordsWording.backInStory).style?.color,
        NocheColors.label,
      );
    },
  );
}
