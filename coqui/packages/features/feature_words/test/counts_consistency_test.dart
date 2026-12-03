// End-to-end consistency between Repaso servability (including meaning-only
// words), chart columns, chart heading total, due card count, word rows,
// word sheets, and the bottom review action / status line.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show SizedBox, Text;

import 'support.dart';

int _local(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime(y, m, d, h, min).millisecondsSinceEpoch;

const _tenMinutes = 10 * 60 * 1000;

/// Realistic course with 9 picture-pair words, 3 meaning-only words (solo +
/// meaning, no pair, no finished-story sentence), 1 exact-spelling cognate
/// (`chocolate`), and 1 unservable word with no pair/sentence/meaning (`ademas`).
({
  Rig rig,
  List<String> pairWords,
  List<String> meaningWords,
  List<String> unservableWords,
})
_levelCheckRig(int nowMs) {
  const pairWords = [
    'la casa',
    'la puerta',
    'la mesa',
    'la silla',
    'el vaso',
    'el plato',
    'el pan',
    'el queso',
    'el huevo',
  ];
  const meaningWords = ['toca', 'tengo hambre', 'ya'];
  const unservableWords = ['chocolate', 'ademas'];
  final allWords = [...pairWords, ...meaningWords, ...unservableWords];

  final course =
      madeCourse(
          places: [
            place('casa', 1, 'La casa', ['s1', 's2']),
          ],
          stories: {
            's1': {'title': 'S1', 'focus_words': pairWords, 'clips': {}},
            's2': {
              'title': 'S2',
              'focus_words': [...meaningWords, ...unservableWords],
              'clips': {},
            },
          },
          pairs: pairWords,
        )
        ..repaso = RepasoData(
          sentences: [
            RepasoSentence(
              clip: 'c-choc',
              story: 's2',
              text: 'El chocolate.',
              tokens: const ['el', 'chocolate'],
              forbidden: const ['chocolate'],
              forHearing: true,
              forBuilding: false,
            ),
          ],
          words: [
            for (final w in pairWords)
              RepasoWord(
                word: w,
                place: 'casa',
                scoring: RepasoScoring.cual,
                pairLines: [RepasoPairLine(clip: 'c-$w', text: 'Mira $w.')],
              ),
            RepasoWord(
              word: 'toca',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
              solo: 'solo-toca',
              meaning: 'knock / touch',
            ),
            RepasoWord(
              word: 'tengo hambre',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
              solo: 'solo-hambre',
              meaning: "I'm hungry",
            ),
            RepasoWord(
              word: 'ya',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
              solo: 'solo-ya',
              meaning: 'already / now',
            ),
            RepasoWord(
              word: 'chocolate',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
              solo: 'solo-choc',
              meaning: 'chocolate',
              sentences: const [0],
            ),
            RepasoWord(
              word: 'ademas',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
            ),
          ],
        );

  final rig = Rig(course: course, clock: FakeClock(nowMs));
  rig.progress.presume(allWords, ['s1', 's2'], const []);
  // Real PalabrasStore.presume sets due to next morning (tomorrow); mirror that
  // on the fake store while keeping etapa: 3 and presumed stories.
  final tomorrowMorning = _local(2026, 12, 1, 8).toDouble();
  for (final w in allWords) {
    rig.word(w, ear: 3, dueMs: tomorrowMorning);
  }
  return (
    rig: rig,
    pairWords: pairWords,
    meaningWords: meaningWords,
    unservableWords: unservableWords,
  );
}

Text _dueText(WidgetTester tester, String word, String line) =>
    tester.widget<Text>(
      find.descendant(of: wordRow(word), matching: find.text(line)),
    );

void main() {
  testWidgets(
    'after level check: meaning-only words count as servable, unservable words are inStory and excluded from every count, and chart heading equals sum of bars and bottom count',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final setup = _levelCheckRig(now);
      final rig = setup.rig;
      await rig.services.course.load();
      final v = buildWordsViewSync(rig.services);

      // Meaning-only words are servable and land in tomorrow.
      for (final w in setup.meaningWords) {
        final row = v.listening.rows.firstWhere((r) => r.record.w == w);
        expect(row.inStory, isFalse, reason: '$w should be servable');
        expect(row.bucket, DueBucket.tomorrow);
        expect(row.dueLine, WordsWording.backTomorrow);
      }

      // Unservable words: exact cognate with unfinished story ('chocolate') is
      // inStory; no-game/no-story word ('ademas') has no bucket and no story
      // claim. Both have bucket == null and sort after all dated servable rows.
      final order = [for (final r in v.listening.rows) r.record.w];
      final lastServableIdx = [
        for (final w in [...setup.pairWords, ...setup.meaningWords])
          order.indexOf(w),
      ].reduce((a, b) => a > b ? a : b);
      final chocRow = v.listening.rows.firstWhere(
        (r) => r.record.w == 'chocolate',
      );
      expect(chocRow.inStory, isTrue);
      expect(chocRow.bucket, isNull);
      expect(chocRow.isDueToday, isFalse);
      expect(chocRow.dueLine, WordsWording.backInStory);
      expect(order.indexOf('chocolate'), greaterThan(lastServableIdx));

      final ademasRow = v.listening.rows.firstWhere(
        (r) => r.record.w == 'ademas',
      );
      expect(ademasRow.inStory, isFalse);
      expect(ademasRow.bucket, isNull);
      expect(ademasRow.isDueToday, isFalse);
      expect(ademasRow.dueLine, '');
      expect(order.indexOf('ademas'), greaterThan(lastServableIdx));

      // Each word is counted at most once, in one bucket.
      int rowsIn(DueBucket b) =>
          v.listening.rows.where((r) => r.bucket == b).length;
      expect(v.listening.buckets.today, rowsIn(DueBucket.today));
      expect(v.listening.buckets.tomorrow, rowsIn(DueBucket.tomorrow));
      expect(v.listening.buckets.threeDays, rowsIn(DueBucket.threeDays));
      expect(v.listening.buckets.thisWeek, rowsIn(DueBucket.thisWeek));
      expect(v.listening.buckets.later, rowsIn(DueBucket.later));

      const expectedServable = 12; // 9 pair + 3 meaning-only.
      expect(v.listening.dueToday, 0);
      expect(v.listening.buckets.today, 0);
      expect(v.listening.buckets.tomorrow, expectedServable);
      expect(v.listening.totalWords, expectedServable);
      expect(v.listening.buckets.total, expectedServable);

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '0');
      expect(
        find.text(WordsWording.chartHeading(expectedServable).toUpperCase()),
        findsOneWidget,
      );
      final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      final barSum = chart.items.fold<num>(0, (sum, i) => sum + i.value);
      expect(barSum, v.listening.totalWords);
      expect(chart.items[1].value, expectedServable);
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(
          expectedServable,
          WordsWording.backTomorrow,
        ),
      );

      // WordSheet for an unservable word scheduled tomorrow says "Comes back in a story".
      await tapWordRow(tester, 'chocolate');
      expect(
        inSheet(find.byKey(const Key('word-sheet-comes-back'))),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              inSheet(find.byKey(const Key('word-sheet-comes-back'))),
            )
            .data,
        WordsWording.comesBackInStory,
      );
      await closeSheet(tester);
    },
  );

  testWidgets(
    'after Repaso misses (including a meaning-only word): counts, chart, Start review, and tappable due card all agree',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final setup = _levelCheckRig(now);
      final rig = setup.rig;

      // Miss 9 words (8 pair words + meaning-only 'toca') -> due in 10 min.
      final missed = [...setup.pairWords.take(8), 'toca'];
      for (final w in missed) {
        rig.word(w, ear: 2, dueMs: (now + _tenMinutes).toDouble());
      }
      // Answer 1 word correctly -> due in 3 days.
      rig.word(setup.pairWords[8], ear: 4, due: 3);
      // Leaving 'tengo hambre' and 'ya' due tomorrow (2), and 2 unservable.

      await rig.services.course.load();
      final v = buildWordsViewSync(rig.services);
      expect(v.listening.dueToday, 9);
      expect(v.listening.buckets.today, 9);
      expect(v.listening.buckets.tomorrow, 2);
      expect(v.listening.buckets.threeDays, 1);
      expect(v.listening.buckets.thisWeek, 0);
      expect(v.listening.buckets.later, 0);
      expect(v.listening.totalWords, 12);
      expect(v.hasReviewDue, isTrue);

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '9');
      expect(
        find.text(WordsWording.chartHeading(12).toUpperCase()),
        findsOneWidget,
      );
      final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
      expect([for (final i in chart.items) i.value], [9, 2, 1, 0, 0]);
      expect(chart.items.fold<num>(0, (s, i) => s + i.value), 12);

      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(find.byKey(const Key('words-review-done')), findsNothing);
      final dueCard = tester.widget<NocheCard>(
        find.byKey(const Key('words-due-card')),
      );
      expect(dueCard.onPressed, isNotNull);
      expect(dueCard.semanticLabel, WordsWording.dueCardSemanticLabel(9));

      for (final w in missed) {
        expect(
          _dueText(tester, w, WordsWording.backToday).style?.color,
          NocheColors.label,
        );
      }

      await tester.tap(find.byKey(const Key('words-due-card')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('words-review-button')));
      await tester.pump();
      expect(rig.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
    },
  );

  testWidgets(
    'singular missed word due later today enables Start review and due card; parked-later-today keeps back-later-today line',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final laterToday = now + _tenMinutes;
      final course = madeCourse(
        places: [
          place('a', 1, 'Place one', ['s1']),
        ],
        stories: {
          's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
        },
        pairs: ['casa'],
      );
      final rig = Rig(course: course, clock: FakeClock(now));
      rig.played('s1');
      rig.word('casa', ear: 2, dueMs: laterToday.toDouble());
      await pumpTab(tester, rig);

      expect(dueCardCount(tester), '1');
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(find.byKey(const Key('words-review-done')), findsNothing);
      final dueCard = tester.widget<NocheCard>(
        find.byKey(const Key('words-due-card')),
      );
      expect(dueCard.onPressed, isNotNull);
      expect(dueCard.semanticLabel, WordsWording.dueCardSemanticLabel(1));

      // Now park the word until later today: due card is 0 (matching RepasoServing.dueTodayCount),
      // button hides, and back-later-today line shows.
      await tester.pumpWidget(const SizedBox.shrink());
      final parkedRig = Rig(course: course, clock: FakeClock(now));
      parkedRig.played('s1');
      parkedRig.word(
        'casa',
        ear: 2,
        dueMs: laterToday.toDouble(),
        earAparc: laterToday,
      );
      await pumpTab(tester, parkedRig);

      expect(dueCardCount(tester), '0');
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(
        tester
            .widget<NocheCard>(find.byKey(const Key('words-due-card')))
            .onPressed,
        isNull,
      );
      expect(reviewDoneText(tester), WordsWording.backLaterToday(1));
      expect(reviewDoneText(tester), isNot(contains(WordsWording.reviewDone)));
    },
  );

  testWidgets(
    'clock advances 10 minutes after misses: 9 words become due now with Start review and orange rows',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final setup = _levelCheckRig(now);
      final rig = setup.rig;
      final missed = [...setup.pairWords.take(8), 'toca'];
      for (final w in missed) {
        rig.word(w, ear: 2, dueMs: (now + _tenMinutes).toDouble());
      }
      rig.word(setup.pairWords[8], ear: 4, due: 3);

      // Advance clock 10 minutes so the 9 missed words are due now.
      rig.clock.advance(const Duration(minutes: 10));
      await rig.services.course.load();
      final v = buildWordsViewSync(rig.services);
      expect(v.listening.dueToday, 9);
      expect(v.listening.buckets.today, 9);
      expect(v.listening.totalWords, 12);
      expect(v.hasReviewDue, isTrue);
      for (final w in missed) {
        final row = v.listening.rows.firstWhere((r) => r.record.w == w);
        expect(row.isDueToday, isTrue, reason: '$w should be due now');
      }

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '9');
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(find.byKey(const Key('words-review-done')), findsNothing);
      final dueCard = tester.widget<NocheCard>(
        find.byKey(const Key('words-due-card')),
      );
      expect(dueCard.onPressed, isNotNull);

      for (final w in missed) {
        expect(
          _dueText(tester, w, WordsWording.backToday).style?.color,
          NocheColors.next,
        );
      }
    },
  );

  testWidgets(
    'mixed due-now (2) and due-later-today (7): due card shows 9, Today bar is 9, Start review shows',
    (tester) async {
      final now = _local(2026, 11, 30, 15);
      final setup = _levelCheckRig(now);
      final rig = setup.rig;
      final dueNow = setup.pairWords.take(2).toList();
      final dueLater = [...setup.pairWords.skip(2).take(6), 'toca'];
      for (final w in dueNow) {
        rig.word(w, ear: 2, dueMs: (now - 1000).toDouble());
      }
      for (final w in dueLater) {
        rig.word(w, ear: 2, dueMs: (now + _tenMinutes).toDouble());
      }
      rig.word(setup.pairWords[8], ear: 4, due: 3);

      await rig.services.course.load();
      final v = buildWordsViewSync(rig.services);
      expect(v.listening.dueToday, 9);
      expect(v.listening.buckets.today, 9);
      expect(v.hasReviewDue, isTrue);

      await pumpTab(tester, rig);
      expect(dueCardCount(tester), '9');
      expect(find.byKey(const Key('words-review-button')), findsOneWidget);
      expect(find.textContaining(WordsWording.reviewDone), findsNothing);
    },
  );

  test('meaning servability edge cases: cognate, apart, meaningApart, fewer than 2 fair distractors', () async {
    final now = _local(2026, 11, 30, 15);
    final course =
        madeCourse(
            places: [
              place('casa', 1, 'La casa', ['s1']),
            ],
            stories: {
              's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
            },
          )
          ..repaso = RepasoData(
            sentences: const [],
            words: [
              RepasoWord(
                word: 'chocolate',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-choc',
                meaning: 'chocolate',
              ),
              RepasoWord(
                word: 'blanco',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-blanco',
                meaning: 'white',
                apart: const ['negro'],
                meaningApart: const ['gris', 'chocolate'],
              ),
              RepasoWord(
                word: 'negro',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-negro',
                meaning: 'black',
              ),
              RepasoWord(
                word: 'gris',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-gris',
                meaning: 'grey',
              ),
              RepasoWord(
                word: 'azul',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-azul',
                meaning: 'blue',
                apart: const ['rojo'],
              ),
              RepasoWord(
                word: 'rojo',
                place: 'casa',
                scoring: RepasoScoring.queOyes,
                solo: 'solo-rojo',
                meaning: 'red',
              ),
            ],
          );

    // chocolate (exact cognate) is unservable as a target; blanco has
    // apart=['negro'] and meaningApart=['gris', 'chocolate'], leaving
    // {azul, rojo} which are apart from each other -> fewer than 2 mutually
    // fair distractors -> blanco is unservable!
    // azul has {negro, gris} (mutually fair) -> azul IS servable!
    final rig = Rig(course: course, clock: FakeClock(now));
    rig.played('s1');
    for (final w in ['chocolate', 'blanco', 'negro', 'gris', 'azul', 'rojo']) {
      rig.word(w, ear: 2, due: 1);
    }

    await rig.services.course.load();
    final v = buildWordsViewSync(rig.services);
    WordRowEntry row(String w) =>
        v.listening.rows.firstWhere((r) => r.record.w == w);

    expect(row('chocolate').bucket, isNull);
    expect(row('blanco').bucket, isNull);
    expect(row('azul').bucket, DueBucket.tomorrow);
    expect(row('negro').bucket, DueBucket.tomorrow);
    expect(row('gris').bucket, DueBucket.tomorrow);
    expect(row('rojo').bucket, DueBucket.tomorrow);
  });
}
