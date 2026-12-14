// Behavioural tests for feature_words: WordsTab reactivity & race guards,
// AddBox sheet ("+ Add a word"), WordSheet ("Heard in", comesBack,
// clip playback and closing).
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/feature_words.dart';
import 'package:feature_words/src/word_parts.dart';
import 'package:feature_words/src/word_sheet.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// A story file with the given lines (`id: text`).
Map<String, Object?> story(
  String title, {
  List<String> focus = const [],
  List<String> back = const [],
  Map<String, String> lines = const {},
  List<String>? leer,
}) => {
  'title': title,
  'focus_words': focus,
  'back_again': back,
  'clips': {
    for (final e in lines.entries) e.key: {'who': 'abuela', 'text': e.value},
  },
  'leer': ?leer,
};

/// A one-place course whose story `s1` brings [focus]; [pairs] default to it.
FakeCourseCatalog _caseCourse(List<String> focus, {List<String>? pairs}) =>
    madeCourse(
      places: [
        place('a', 1, 'Place one', ['s1']),
      ],
      stories: {'s1': story('S1', focus: focus)},
      pairs: pairs ?? focus,
    );

void main() {
  group('WordsTab reactivity and review actions', () {
    testWidgets(
      'only tracked words appear in their skill tab (ear > 0 for Listening; openForSpeaking for Speaking)',
      (tester) async {
        final rig = Rig();
        rig.word('oida', ear: 1, due: 1);
        rig.word('media', ear: 2, due: 2);
        rig.word('sabida', ear: 3, due: 3);
        rig.word('dicha', ear: 0, mouth: 0, mouthN: 2, mouthDue: 1);
        rig.word('nada', ear: 0, mouth: 0, mouthN: 0);
        await pumpTab(tester, rig);
        expect(rowOrder(tester), ['oida', 'media', 'sabida']);

        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(rowOrder(tester), ['dicha', 'sabida']);
        expect(
          find.descendant(
            of: wordRow('sabida'),
            matching: find.text(WordsWording.notSaidYetRow),
          ),
          findsOneWidget,
        );
        expect(wordRow('media'), findsNothing);
      },
    );

    testWidgets(
      'nothing met: empty message, due card 0, no button, "Nothing to review yet"',
      (tester) async {
        final rig = Rig();
        await pumpTab(tester, rig);
        expect(dueCardCount(tester), '0');
        expect(find.text(WordsWording.dueTodayLabel(0)), findsOneWidget);
        expect(
          find.text(WordsWording.chartHeading(0).toUpperCase()),
          findsOneWidget,
        );
        expect(find.text(WordsWording.emptyListening), findsOneWidget);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(reviewDoneText(tester), WordsWording.nothingToReview);
        expect(find.text(WordsWording.practiceNow), findsNothing);
        expect(find.text(WordsWording.addPillLabel), findsOneWidget);
      },
    );

    testWidgets(
      'words due now (1 and 8): Start review and due card ask for ReviewRoute() and tick',
      (tester) async {
        final due = Rig(course: _caseCourse(['casa']));
        due.played('s1');
        due.word('casa', ear: 3, due: -1);
        await pumpTab(tester, due);
        expect(reviewDoneText(tester), isNull);
        expect(find.text(WordsWording.startReview), findsOneWidget);
        expect(find.text(WordsWording.practiceNow), findsNothing);
        final dueCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(dueCard.onPressed, isNotNull);
        expect(dueCard.semanticLabel, WordsWording.dueCardSemanticLabel(1));

        await tester.tap(find.byKey(const Key('words-review-button')));
        await tester.pump();
        expect(due.nav.routes, [const ReviewRoute()]);
        expect(due.haptics.ticks, 1);

        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(due.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
        expect(due.haptics.ticks, 2);

        // 8 words due now.
        await tester.pumpWidget(const SizedBox.shrink());
        final words = [for (var i = 1; i <= 8; i++) 'palabra$i'];
        final eightDue = Rig(course: _caseCourse(words));
        eightDue.played('s1');
        for (final w in words) {
          eightDue.word(w, ear: 2, due: -1);
        }
        await pumpTab(tester, eightDue);
        expect(dueCardCount(tester), '8');
        expect(reviewButton(tester), (
          label: WordsWording.startReview,
          enabled: true,
        ));
        expect(find.byKey(const Key('words-review-done')), findsNothing);
        final eightCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(eightCard.onPressed, isNotNull);
        expect(eightCard.semanticLabel, WordsWording.dueCardSemanticLabel(8));

        await tester.tap(find.byKey(const Key('words-review-button')));
        await tester.pump();
        expect(eightDue.nav.routes, [const ReviewRoute()]);
        expect(eightDue.haptics.ticks, 1);

        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(eightDue.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
        expect(eightDue.haptics.ticks, 2);
      },
    );

    testWidgets(
      'words due now: due card and Start review button have distinct semantics nodes',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final rig = Rig(course: _caseCourse(['casa']));
          rig.played('s1');
          rig.word('casa', ear: 3, due: -1);
          await pumpTab(tester, rig);

          expect(
            find.bySemanticsLabel(WordsWording.dueCardSemanticLabel(1)),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(WordsWording.startReview),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'words due later today (1 and 8): Start review and Listening due card ask for ReviewRoute() and tick',
      (tester) async {
        final now = DateTime(2026, 11, 30, 15).millisecondsSinceEpoch;
        final dueMs = (now + 10 * 60 * 1000).toDouble();

        // 1 word due in 10 minutes.
        final oneRig = Rig(
          course: _caseCourse(['casa']),
          clock: FakeClock(now),
        );
        oneRig.played('s1');
        oneRig.word('casa', ear: 2, dueMs: dueMs);
        await pumpTab(tester, oneRig);
        expect(dueCardCount(tester), '1');
        expect(reviewButton(tester), (
          label: WordsWording.startReview,
          enabled: true,
        ));
        expect(find.byKey(const Key('words-review-done')), findsNothing);
        final oneCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(oneCard.onPressed, isNotNull);
        expect(oneCard.semanticLabel, WordsWording.dueCardSemanticLabel(1));

        await tester.tap(find.byKey(const Key('words-review-button')));
        await tester.pump();
        expect(oneRig.nav.routes, [const ReviewRoute()]);
        expect(oneRig.haptics.ticks, 1);

        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(oneRig.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
        expect(oneRig.haptics.ticks, 2);

        // 8 words due in 10 minutes, plus distinct semantics and tab switching.
        await tester.pumpWidget(const SizedBox.shrink());
        final words = [for (var i = 1; i <= 8; i++) 'palabra$i'];
        final rig = Rig(course: _caseCourse(words), clock: FakeClock(now))
          ..setCefr('A2');
        rig.played('s1');
        for (final w in words) {
          rig.word(w, ear: 2, dueMs: dueMs);
        }
        final semantics = tester.ensureSemantics();
        try {
          await pumpTab(tester, rig);
          expect(dueCardCount(tester), '8');
          expect(reviewButton(tester), (
            label: WordsWording.startReview,
            enabled: true,
          ));
          expect(find.byKey(const Key('words-review-done')), findsNothing);
          final dueCard = tester.widget<NocheCard>(
            find.byKey(const Key('words-due-card')),
          );
          expect(dueCard.onPressed, isNotNull);
          expect(dueCard.semanticLabel, WordsWording.dueCardSemanticLabel(8));
          expect(
            find.bySemanticsLabel(WordsWording.dueCardSemanticLabel(8)),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(WordsWording.startReview),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('words-review-button')));
          await tester.pump();
          expect(rig.nav.routes, [const ReviewRoute()]);
          expect(rig.haptics.ticks, 1);

          await tester.tap(find.byKey(const Key('words-due-card')));
          await tester.pump();
          expect(rig.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
          expect(rig.haptics.ticks, 2);

          // Speaking & Reading tabs keep due card non-tappable, Start review shown.
          await tester.tap(find.text(WordsWording.speaking));
          await tester.pumpAndSettle();
          final speakingCard = tester.widget<NocheCard>(
            find.byKey(const Key('words-due-card')),
          );
          expect(speakingCard.onPressed, isNull);
          expect(speakingCard.semanticLabel, isNull);
          expect(find.byKey(const Key('words-review-button')), findsOneWidget);

          await tester.tap(find.text(WordsWording.reading));
          await tester.pumpAndSettle();
          final readingCard = tester.widget<NocheCard>(
            find.byKey(const Key('words-due-card')),
          );
          expect(readingCard.onPressed, isNull);
          expect(readingCard.semanticLabel, isNull);
          expect(find.byKey(const Key('words-review-button')), findsOneWidget);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'word parked until later today keeps due card 0, Start review hidden, and due card disabled',
      (tester) async {
        final now = DateTime(2026, 11, 30, 15).millisecondsSinceEpoch;
        final laterToday = now + 10 * 60 * 1000;
        final rig = Rig(course: _caseCourse(['casa']), clock: FakeClock(now));
        rig.played('s1');
        rig.word(
          'casa',
          ear: 2,
          dueMs: laterToday.toDouble(),
          earAparc: laterToday,
        );
        await pumpTab(tester, rig);
        expect(dueCardCount(tester), '0');
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.byKey(const Key('words-review-done')), findsOneWidget);
        expect(reviewDoneText(tester), WordsWording.backLaterToday(1));
        final dueCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(dueCard.onPressed, isNull);
        expect(dueCard.semanticLabel, isNull);

        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(rig.nav.routes, isEmpty);
        expect(rig.haptics.ticks, 0);
      },
    );

    testWidgets(
      'nothing due (empty, future only, or unservable only): due card is non-tappable and opens nothing',
      (tester) async {
        // 1. Empty store (0 words met).
        final emptyRig = Rig();
        await pumpTab(tester, emptyRig);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.byKey(const Key('words-review-done')), findsOneWidget);
        expect(
          tester
              .widget<NocheCard>(find.byKey(const Key('words-due-card')))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(emptyRig.nav.routes, isEmpty);
        expect(emptyRig.haptics.ticks, 0);

        // 2. Met words all due tomorrow or later.
        await tester.pumpWidget(const SizedBox.shrink());
        final futureRig = Rig(course: _caseCourse(['casa', 'puerta']));
        futureRig.played('s1');
        futureRig.word('casa', ear: 2, due: 1);
        futureRig.word('puerta', ear: 2, due: 4);
        await pumpTab(tester, futureRig);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.byKey(const Key('words-review-done')), findsOneWidget);
        expect(
          tester
              .widget<NocheCard>(find.byKey(const Key('words-due-card')))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(futureRig.nav.routes, isEmpty);
        expect(futureRig.haptics.ticks, 0);

        // 3. Only unservable words due today.
        await tester.pumpWidget(const SizedBox.shrink());
        final unservableRig = Rig(
          course: _caseCourse(['con'], pairs: ['casa']),
        );
        unservableRig.played('s1');
        unservableRig.word('con', ear: 1, due: -1);
        await pumpTab(tester, unservableRig);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.text(WordsWording.practiceNow), findsNothing);
        expect(find.byKey(const Key('words-review-done')), findsOneWidget);
        expect(
          tester
              .widget<NocheCard>(find.byKey(const Key('words-due-card')))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(unservableRig.nav.routes, isEmpty);
        expect(unservableRig.haptics.ticks, 0);
      },
    );

    testWidgets(
      'skill switch keeps due card tappable only on Listening when Repaso has due words',
      (tester) async {
        // Both Listening (2 due) and Speaking (1 due) have due words, plus Reading tab.
        final bothDue = Rig(course: _caseCourse(['casa', 'puerta']))
          ..setCefr('A2');
        bothDue.played('s1');
        bothDue.word(
          'casa',
          ear: 2,
          due: -1,
          mouth: 1,
          mouthN: 1,
          mouthDue: -1,
        );
        bothDue.word(
          'puerta',
          ear: 2,
          due: -1,
          mouth: 1,
          mouthN: 1,
          mouthDue: 2,
        );
        await pumpTab(tester, bothDue);
        expect(dueCardCount(tester), '2');
        final listeningCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(listeningCard.onPressed, isNotNull);
        expect(
          listeningCard.semanticLabel,
          WordsWording.dueCardSemanticLabel(2),
        );
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(bothDue.nav.routes, [const ReviewRoute()]);
        expect(bothDue.haptics.ticks, 1);

        // Switch to Speaking: Speaking has 1 due word, but due card must not
        // open Listening Repaso; Start review stays visible and works.
        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(dueCardCount(tester), '1');
        final speakingCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(speakingCard.onPressed, isNull);
        expect(speakingCard.semanticLabel, isNull);
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(bothDue.nav.routes, [const ReviewRoute()]);
        expect(bothDue.haptics.ticks, 2); // +1 tick from switching to Speaking

        expect(find.byKey(const Key('words-review-button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('words-review-button')));
        await tester.pump();
        expect(bothDue.nav.routes, [const ReviewRoute(), const ReviewRoute()]);
        expect(bothDue.haptics.ticks, 3);

        // Switch to Reading: due card must be non-tappable with no semanticLabel.
        await tester.tap(find.text(WordsWording.reading));
        await tester.pumpAndSettle();
        final readingCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(readingCard.onPressed, isNull);
        expect(readingCard.semanticLabel, isNull);

        // Listening has 0 due words, Speaking has 2 due words: due card shows 2
        // and bottom status shows speakingPracticePrompt (never "Done for today").
        await tester.pumpWidget(const SizedBox.shrink());
        final speakingDue = Rig(course: _caseCourse(['casa', 'puerta']));
        speakingDue.played('s1');
        speakingDue.word(
          'casa',
          ear: 2,
          due: 2,
          mouth: 1,
          mouthN: 1,
          mouthDue: -1,
        );
        speakingDue.word(
          'puerta',
          ear: 2,
          due: 4,
          mouth: 2,
          mouthN: 1,
          mouthDue: -1,
        );
        await pumpTab(tester, speakingDue);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(
          tester
              .widget<NocheCard>(find.byKey(const Key('words-due-card')))
              .onPressed,
          isNull,
        );

        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(dueCardCount(tester), '2');
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.byKey(const Key('words-practice-button')), findsNothing);
        expect(reviewDoneText(tester), WordsWording.speakingPracticePrompt);
        expect(find.textContaining(WordsWording.reviewDone), findsNothing);
        final speakingOnlyCard = tester.widget<NocheCard>(
          find.byKey(const Key('words-due-card')),
        );
        expect(speakingOnlyCard.onPressed, isNull);
        expect(speakingOnlyCard.semanticLabel, isNull);
        await tester.tap(find.byKey(const Key('words-due-card')));
        await tester.pump();
        expect(speakingDue.nav.routes, isEmpty);
        expect(
          speakingDue.haptics.ticks,
          1,
        ); // 1 tick from switching to Speaking
      },
    );

    testWidgets(
      'Speaking sub-tab with 0 speaking words omits Practice now below Nothing to review yet at 390x844',
      (tester) async {
        final rig = Rig(course: _caseCourse(['casa', 'puerta']));
        rig.played('s1');
        rig.word('casa', ear: 2, due: 1);
        rig.word('puerta', ear: 2, due: 3);
        await pumpTab(tester, rig, size: const Size(390, 844));
        expect(find.byKey(const Key('words-practice-button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('words-practice-button')));
        await tester.pump();
        expect(rig.nav.routes, [const ReviewRoute(practice: true)]);

        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(find.text(WordsWording.emptySpeaking), findsOneWidget);
        expect(reviewDoneText(tester), WordsWording.nothingToReview);
        expect(find.byKey(const Key('words-practice-button')), findsNothing);
        expect(find.text(WordsWording.practiceNow), findsNothing);
        expect(find.byKey(const Key('words-review-button')), findsNothing);

        await tester.tap(find.text(WordsWording.listening));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('words-practice-button')), findsOneWidget);
      },
    );

    testWidgets(
      'nothing due: Practice now opens extra practice and the return line stays informational',
      (tester) async {
        final rig = Rig(course: _caseCourse(['casa', 'puerta', 'mesa']));
        rig.played('s1');
        rig.word('casa', ear: 3, due: 1);
        rig.word('puerta', ear: 2, due: 1);
        rig.word('mesa', ear: 2, due: 5);
        await pumpTab(tester, rig, size: const Size(320, 568));
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(find.text(WordsWording.practiceNow), findsOneWidget);
        expect(
          reviewDoneText(tester),
          WordsWording.reviewDoneNext(2, WordsWording.backTomorrow),
        );
        await tester.tap(find.byKey(const Key('words-review-done')));
        await tester.pump();
        expect(rig.nav.routes, isEmpty);
        expect(rig.haptics.ticks, 0);

        await tester.tap(find.byKey(const Key('words-practice-button')));
        await tester.pump();
        expect(rig.nav.routes, [const ReviewRoute(practice: true)]);
        expect(rig.haptics.ticks, 1);
      },
    );

    testWidgets('nothing due: the nearest return in days, then in weeks', (
      tester,
    ) async {
      final days = Rig(course: _caseCourse(['casa', 'puerta']));
      days.played('s1');
      days.word('casa', ear: 3, due: 5);
      days.word('puerta', ear: 2, due: 9);
      await pumpTab(tester, days);
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(1, WordsWording.backInDays(5)),
      );

      final weeks = Rig(course: _caseCourse(['casa', 'puerta']));
      weeks.played('s1');
      weeks.word('casa', ear: 3, due: 21);
      weeks.word('puerta', ear: 2, due: 21);
      await pumpTab(tester, weeks);
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(2, WordsWording.backInWeeks(3)),
      );
    });

    testWidgets('nothing due: words whose wording reads the same are counted', (
      tester,
    ) async {
      final rig = Rig(course: _caseCourse(['casa', 'puerta', 'mesa']));
      rig.played('s1');
      rig.word('casa', ear: 3, due: 20);
      rig.word('puerta', ear: 2, due: 22);
      rig.word('mesa', ear: 2, due: 40);
      await pumpTab(tester, rig);
      expect(
        reviewDoneText(tester),
        WordsWording.reviewDoneNext(2, WordsWording.backInWeeks(3)),
      );
    });

    testWidgets('nothing due and no return scheduled: plain "Done for today"', (
      tester,
    ) async {
      final rig = Rig(course: _caseCourse(['casa']));
      rig.played('s1');
      rig.word('casa', ear: 2);
      await pumpTab(tester, rig);
      expect(find.byKey(const Key('words-review-button')), findsNothing);
      expect(reviewDoneText(tester), WordsWording.reviewDone);
    });

    testWidgets(
      'Speaking bottom status reflects Speaking schedule instead of Listening',
      (tester) async {
        final rig = Rig(course: _caseCourse(['casa']));
        rig.played('s1');
        rig.word('casa', ear: 3, due: 1, mouth: 1, mouthN: 1, mouthDue: 6);
        await pumpTab(tester, rig);
        expect(
          reviewDoneText(tester),
          WordsWording.reviewDoneNext(1, WordsWording.backTomorrow),
        );
        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(
          reviewDoneText(tester),
          WordsWording.reviewDoneNext(1, WordsWording.backInDays(6)),
        );
      },
    );

    testWidgets(
      'a tracked word Repaso cannot serve: "Nothing to review yet", and only shows back in a story when an unfinished story brings it',
      (tester) async {
        final course =
            madeCourse(
                places: [
                  place('a', 1, 'Place one', ['s1', 's2']),
                ],
                stories: {
                  's1': story('S1', focus: ['con', 'sol']),
                  's2': story('S2', focus: ['sol']),
                },
                pairs: ['casa'],
              )
              ..repaso = RepasoData(
                sentences: [
                  RepasoSentence(
                    clip: 'c-sol',
                    story: 's2',
                    text: 'El sol.',
                    tokens: const ['el', 'sol'],
                    forbidden: const ['sol'],
                    forHearing: true,
                    forBuilding: false,
                  ),
                ],
                words: [
                  RepasoWord(
                    word: 'con',
                    place: 'a',
                    scoring: RepasoScoring.none,
                  ),
                  RepasoWord(
                    word: 'sol',
                    place: 'a',
                    scoring: RepasoScoring.none,
                    sentences: const [0],
                  ),
                ],
              );
        final rig = Rig(course: course);
        rig.played('s1');
        rig.word('con', ear: 1, due: 2);
        rig.word('sol', ear: 1, due: 2);
        await pumpTab(tester, rig);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        expect(reviewDoneText(tester), WordsWording.nothingToReview);
        expect(
          find.text(WordsWording.chartHeading(0).toUpperCase()),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: wordRow('con'),
            matching: find.text(WordsWording.backInStory),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: wordRow('sol'),
            matching: find.text(WordsWording.backInStory),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('words-review-done')));
        await tester.pump();
        expect(rig.nav.routes, isEmpty);
      },
    );

    testWidgets(
      'an answer saved elsewhere refreshes due count, stage bars, and word list',
      (tester) async {
        final rig = Rig(
          course: madeCourse(
            places: [
              place('a', 1, 'Place one', ['s1']),
            ],
            stories: {
              's1': story('S1', focus: ['casa', 'puerta']),
            },
            pairs: ['casa', 'puerta'],
          ),
        );
        rig.played('s1');
        rig.word('casa', ear: 2, due: -1);
        await pumpTab(tester, rig);
        expect(dueCardCount(tester), '1');
        expect(stageBarValues(tester, wordRow('casa')), [2]);
        expect(wordRow('puerta'), findsNothing);

        rig.word('casa', ear: 4, mouth: 1, mouthN: 1, due: 21, mouthDue: 2);
        rig.word('puerta', ear: 1, due: -1);
        await tester.pumpAndSettle();
        expect(dueCardCount(tester), '1');
        expect(rowOrder(tester), ['puerta', 'casa']);
        expect(stageBarValues(tester, wordRow('puerta')), [1]);
        expect(stageBarValues(tester, wordRow('casa')), [4]);
        expect(find.text(WordsWording.listening), findsOneWidget);
      },
    );

    testWidgets('a slower load overtaken by a newer save is dropped', (
      tester,
    ) async {
      final slow = _SlowCatalog(
        places: [
          place('a', 1, 'Place one', ['s1']),
        ],
        stories: {
          's1': story('S1', focus: ['uno', 'dos']),
        },
      );
      final rig = Rig(course: slow);
      rig.played('s1');
      rig.word('uno', ear: 1, due: 1);
      slow.hold = true;
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        FeatureDevApp(module: const WordsModule(), services: rig.services),
      );
      await tester.pump();
      expect(wordRow('uno'), findsNothing, reason: 'first load is waiting');
      slow.hold = false;
      rig.word('dos', ear: 2, due: 2);
      await tester.pumpAndSettle();
      expect(rowOrder(tester), ['uno', 'dos']);
      slow.release();
      await tester.pumpAndSettle();
      expect(rowOrder(tester), ['uno', 'dos']);
    });

    testWidgets(
      'disposing the tab while an async load is in flight throws nothing',
      (tester) async {
        final slow = _SlowCatalog(
          places: [
            place('a', 1, 'Place one', ['s1']),
          ],
          stories: {
            's1': story('S1', focus: ['uno', 'dos']),
          },
        );
        final rig = Rig(course: slow);
        rig.played('s1');
        rig.word('uno', ear: 1, due: 1);
        await pumpTab(tester, rig);
        expect(rowOrder(tester), ['uno']);
        slow.hold = true;
        rig.word('dos', ear: 2, due: 2);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        slow.release();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a tap on a word row ticks and opens its NocheSheet', (
      tester,
    ) async {
      final rig = Rig();
      await rig.playSampleStories();
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'casa');
      expect(rig.haptics.ticks, 1);
      expect(sheet, findsOneWidget);
    });
  });

  group('Add a word (header pill -> add sheet)', () {
    test('wording constants match "Add a word" and Town copy (no goal or map copy)', () {
      expect(WordsWording.addPillLabel, '+ Add a word');
      expect(WordsWording.addSheetTitle, 'Add a word');
      expect(
        WordsWording.emptyListening,
        'Play in the Town. Your words show up here.',
      );
      expect(
        WordsWording.emptySpeaking,
        'Words you say in the Town and in calls show up here.',
      );
      expect(WordsWording.backInStory, 'back in the Town');
      expect(WordsWording.comesBackInStory, 'Comes back in the Town');
      expect(WordsWording.noticeStoryTail, ' It comes back in the Town.');
    });

    testWidgets(
      'empty Listening and Speaking render Town copy, and unservable word renders Town copy in row, WordSheet, and notice',
      (tester) async {
        final course =
            madeCourse(
                places: [
                  place('a', 1, 'Place one', ['s1', 's2']),
                ],
                stories: {
                  's1': story('S1', focus: ['sol']),
                  's2': story('S2', focus: ['sol', 'nube']),
                },
              )
              ..repaso = RepasoData(
                sentences: [
                  RepasoSentence(
                    clip: 'c-sol',
                    story: 's2',
                    text: 'El sol.',
                    tokens: const ['el', 'sol'],
                    forbidden: const ['sol'],
                    forHearing: true,
                    forBuilding: false,
                  ),
                  RepasoSentence(
                    clip: 'c-nube',
                    story: 's2',
                    text: 'La nube.',
                    tokens: const ['la', 'nube'],
                    forbidden: const ['nube'],
                    forHearing: true,
                    forBuilding: false,
                  ),
                ],
                words: [
                  RepasoWord(
                    word: 'sol',
                    place: 'a',
                    scoring: RepasoScoring.none,
                    sentences: const [0],
                  ),
                  RepasoWord(
                    word: 'nube',
                    place: 'a',
                    scoring: RepasoScoring.none,
                    sentences: const [1],
                  ),
                ],
              );

        final emptyRig = Rig(course: course);
        await pumpTab(tester, emptyRig);
        expect(
          find.text('Play in the Town. Your words show up here.'),
          findsOneWidget,
        );
        await tester.tap(find.text(WordsWording.speaking));
        await tester.pumpAndSettle();
        expect(
          find.text('Words you say in the Town and in calls show up here.'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        final rig = Rig(course: course);
        rig.played('s1');
        rig.word('sol', ear: 2, due: -1);
        await pumpTab(tester, rig);

        expect(
          find.descendant(
            of: wordRow('sol'),
            matching: find.text('back in the Town'),
          ),
          findsOneWidget,
        );

        await tapWordRow(tester, 'sol');
        expect(
          inSheet(find.byKey(const Key('word-sheet-comes-back'))),
          findsOneWidget,
        );
        expect(inSheet(find.text('Comes back in the Town')), findsOneWidget);
        await closeSheet(tester);

        await tester.tap(find.byKey(const Key('words-add-pill')));
        await tester.pumpAndSettle();
        await tester.enterText(
          inSheet(find.byKey(const Key('add-word-field'))),
          'nube',
        );
        await tester.pumpAndSettle();
        await tester.tap(inSheet(find.byKey(const Key('add-submit'))));
        await tester.pumpAndSettle();
        expect(
          find.text('nube is in your words. It comes back in the Town.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'add sheet lifts the field and the button above the software keyboard viewInsets',
      (tester) async {
        final rig = Rig();
        await pumpTab(tester, rig);
        await tester.tap(find.text(WordsWording.addPillLabel));
        await tester.pumpAndSettle();
        final addBefore = tester
            .getBottomLeft(inSheet(find.text(WordsWording.addToReview)))
            .dy;
        tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
        await tester.pumpAndSettle();
        final addAfter = tester
            .getBottomLeft(inSheet(find.text(WordsWording.addToReview)))
            .dy;
        expect(addAfter, lessThan(addBefore));
        expect(addAfter, lessThanOrEqualTo(844 - 300));
      },
    );
  });

  group('WordSheet: Heard in (oidoEn)', () {
    Rig made(
      Map<String, Map<String, Object?>> stories, {
      List<String> played = const [],
    }) {
      final rig = Rig(
        course: madeCourse(
          places: [
            place('a', 1, 'Place one', ['s1', 's2']),
            place('b', 2, 'Place two', ['s3']),
          ],
          stories: stories,
        ),
        clips: GateClips(),
      );
      for (final id in played) {
        rig.played(id);
      }
      rig.word('casa', ear: 2, due: 1);
      return rig;
    }

    List<String> heardLines(WidgetTester tester) =>
        [
              for (final r in tester.widgetList<RichText>(
                inSheet(find.byType(RichText)),
              ))
                r.text.toPlainText(),
            ]
            .where(
              (t) =>
                  t != 'casa' &&
                  Language.spanish.normalize(t).contains(' casa '),
            )
            .toList();

    testWidgets(
      'only played stories; round-robin across stories; at most five lines',
      (tester) async {
        final rig = made(
          {
            's1': story(
              'S1',
              lines: {
                'a1': 'Una casa.',
                'a2': 'Otra casa.',
                'a3': 'Tercera casa.',
              },
            ),
            's2': story(
              'S2',
              lines: {
                'b1': 'La casa de b.',
                'b2': 'Casa dos.',
                'b3': 'Casa tres.',
              },
            ),
            's3': story('S3', lines: {'c1': 'No jugada: casa.'}),
          },
          played: ['s1', 's2'],
        );
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'casa');
        expect(heardLines(tester), [
          'Una casa.',
          'La casa de b.',
          'Otra casa.',
          'Casa dos.',
          'Tercera casa.',
        ]);
        expect(sheetPlayButtons, findsNWidgets(5));
      },
    );

    testWidgets('stories appear in course order, not play order', (
      tester,
    ) async {
      final rig = made({
        's1': story('S1', lines: {'a1': 'Casa de s1.'}),
        's2': story('S2', lines: {'b1': 'Casa de s2.'}),
        's3': story('S3', lines: {'c1': 'Casa de s3.'}),
      });
      for (final id in ['s3', 's2', 's1']) {
        rig.played(id);
      }
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'casa');
      expect(heardLines(tester), ['Casa de s1.', 'Casa de s2.', 'Casa de s3.']);
    });

    testWidgets('deduplicates lines and ignores accents/case', (tester) async {
      final rig = made(
        {
          's1': story('S1', lines: {'a1': '¡CASA!', 'a2': 'Mi casa.'}),
          's2': story('S2', lines: {'b1': '¡Casa!', 'b2': 'Tu Casa.'}),
        },
        played: ['s1', 's2'],
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'casa');
      expect(heardLines(tester), ['¡CASA!', 'Mi casa.', 'Tu Casa.']);
    });

    testWidgets('a story\'s leer list comes first, then its other lines', (
      tester,
    ) async {
      final rig = made(
        {
          's1': story(
            'S1',
            lines: {'a1': 'Casa uno.', 'a2': 'Casa dos.'},
            leer: ['a2'],
          ),
        },
        played: ['s1'],
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'casa');
      expect(heardLines(tester), ['Casa dos.', 'Casa uno.']);
    });

    testWidgets('word heard in no line omits Heard in section', (tester) async {
      final rig = made(
        {
          's1': story('S1', lines: {'a1': 'Una puerta.'}),
        },
        played: ['s1'],
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'casa');
      expect(
        inSheet(find.text(WordsWording.heardIn.toUpperCase())),
        findsNothing,
      );
      expect(sheetPlayButtons, findsNothing);
      expect(inSheet(find.byType(StageDots)), findsNWidgets(2));
    });
  });

  group('WordSheet: picture, meters, closing, comesBack, and audio', () {
    Future<Rig> rigged(
      WidgetTester tester, {
      FakeClipPlayer? clips,
      List<WordPictureEntry> wordPictures = const [
        WordPictureEntry(
          word: 'casa',
          place: 'a',
          picturable: true,
          image: 'word_assets/casa.png',
        ),
      ],
      List<String> focus = const ['casa', 'con'],
      List<String> pairs = const ['casa'],
      List<String>? requestedUrls,
    }) async {
      final rig = Rig(
        clips: clips,
        course: madeCourse(
          places: [
            place('a', 1, 'Place one', ['s1']),
          ],
          stories: {
            's1': story(
              'S1',
              focus: focus,
              lines: {'a1': 'Una casa.', 'a2': 'Con la casa.'},
            ),
          },
          pairs: pairs,
          wordPictures: wordPictures,
        ),
      );
      rig.played('s1');
      for (final w in focus) {
        if (w == 'casa') {
          rig.word('casa', ear: 3, mouth: 1, mouthN: 1, due: 2);
        } else {
          rig.word(w, ear: 1, due: 1);
        }
      }
      await pumpTab(
        tester,
        rig,
        imageProvider: fakeWordImageProvider(requestedUrls),
      );
      return rig;
    }

    testWidgets(
      'opening sheet stops current clip playback and pins word in fixed header',
      (tester) async {
        final rig = await rigged(tester);
        final before = rig.clips.stops;
        await tapWordRow(tester, 'casa');
        expect(rig.clips.stops, greaterThan(before));
        expect(tester.widget<NocheSheet>(sheet).title, 'casa');
      },
    );

    testWidgets(
      'dedicated word_assets picture renders smoothly; missing, non-picturable, or invalid paths fall back to tile without ScenePictures',
      (tester) async {
        final requested = <String>[];
        final rig = await rigged(
          tester,
          focus: const ['casa', 'con', 'puerta', 'mesa', 'silla'],
          pairs: const ['casa', 'con', 'puerta', 'mesa'],
          wordPictures: const [
            WordPictureEntry(
              word: 'casa',
              place: 'a',
              picturable: true,
              image: 'word_assets/casa.png',
            ),
            WordPictureEntry(
              word: 'puerta',
              place: 'a',
              picturable: false,
              image: 'word_assets/puerta.png',
            ),
            WordPictureEntry(
              word: 'mesa',
              place: 'a',
              picturable: true,
              image: 'img/story.png',
            ),
          ],
          requestedUrls: requested,
        );
        rig.pictures.shown.clear();

        await tapWordRow(tester, 'casa');
        expect(inSheet(find.byType(WordPicture)), findsOneWidget);
        expect(inSheet(find.byKey(const Key('word-sheet-tile'))), findsNothing);
        final image = tester.widget<Image>(inSheet(find.byType(Image)));
        expect(image.filterQuality, FilterQuality.medium);
        expect(image.isAntiAlias, isTrue);
        expect(requested, ['libros/word_assets/casa.png?v=39']);
        expect(rig.pictures.shown, isEmpty);
        await closeSheet(tester);

        for (final word in const ['con', 'puerta', 'mesa', 'silla']) {
          requested.clear();
          rig.pictures.shown.clear();
          await tapWordRow(tester, word);
          expect(inSheet(find.byType(WordPicture)), findsNothing, reason: word);
          expect(
            inSheet(find.byKey(const Key('word-sheet-tile'))),
            findsOneWidget,
            reason: word,
          );
          expect(requested, isEmpty, reason: word);
          expect(rig.pictures.shown, isEmpty, reason: word);
          await closeSheet(tester);
        }
      },
    );

    testWidgets('close button, scrim tap, and downward drag close the sheet', (
      tester,
    ) async {
      final rig = await rigged(tester);
      await tapWordRow(tester, 'casa');
      expect(sheet, findsOneWidget);
      await closeSheet(tester);
      expect(sheet, findsNothing);

      await tapWordRow(tester, 'casa');
      await tester.tapAt(const Offset(195, 60));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      await tapWordRow(tester, 'casa');
      await tester.drag(sheetCloseButton, const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(rig.nav.routes, isEmpty);
    });

    testWidgets('sheet shows snapshot of Ear and Mouth stages on open', (
      tester,
    ) async {
      final rig = await rigged(tester);
      await tapWordRow(tester, 'casa');
      expect(sheetStages(tester), [3, 1]);
      rig.word('casa', ear: 4, mouth: 4, mouthN: 4, due: 9);
      await tester.pumpAndSettle();
      expect(sheetStages(tester), [3, 1]);
      await closeSheet(tester);
      expect(stageBarValues(tester, wordRow('casa')), [4]);
    });

    testWidgets('comesBack formats return line inside WordSheet', (
      tester,
    ) async {
      Future<String?> back({double? due, String word = 'casa'}) async {
        final rig = Rig();
        rig.word(word, ear: 3, due: due);
        await pumpTab(tester, rig);
        await tapWordRow(tester, word);
        final finder = inSheet(find.byKey(const Key('word-sheet-comes-back')));
        final res = finder.evaluate().isEmpty
            ? null
            : tester.widget<Text>(finder).data;
        await closeSheet(tester);
        return res;
      }

      expect(await back(word: 'zzz'), isNull);
      expect(await back(), isNull);
      expect(await back(due: -3), WordsWording.comesBackToday);
      expect(await back(due: 1), WordsWording.comesBackTomorrow);
      expect(await back(due: 4.4), WordsWording.comesBackInDays(4));
      expect(await back(due: 21), WordsWording.comesBackInWeeks(3));
    });

    testWidgets(
      'a due word Repaso cannot serve says it comes back in a story only when an unfinished story brings it',
      (tester) async {
        final course =
            madeCourse(
                places: [
                  place('a', 1, 'Place one', ['s1', 's2']),
                ],
                stories: {
                  's1': {'title': 'S1', 'focus_words': <String>[], 'clips': {}},
                  's2': {'title': 'S2', 'focus_words': <String>[], 'clips': {}},
                },
              )
              ..repaso = RepasoData(
                sentences: [
                  RepasoSentence(
                    clip: 'c-sol',
                    story: 's2',
                    text: 'El sol.',
                    tokens: const ['el', 'sol'],
                    forbidden: const ['sol'],
                    forHearing: true,
                    forBuilding: false,
                  ),
                ],
                words: [
                  RepasoWord(
                    word: 'sol',
                    place: 'a',
                    scoring: RepasoScoring.none,
                    sentences: const [0],
                  ),
                  RepasoWord(
                    word: 'luna',
                    place: 'a',
                    scoring: RepasoScoring.none,
                  ),
                ],
              );
        final rig = Rig(course: course);
        rig.played('s1');
        rig.word('sol', ear: 2, due: -1);
        rig.word('luna', ear: 2, due: -1);
        await pumpTab(tester, rig);

        await tapWordRow(tester, 'sol');
        final solFinder = inSheet(
          find.byKey(const Key('word-sheet-comes-back')),
        );
        expect(
          tester.widget<Text>(solFinder).data,
          WordsWording.comesBackInStory,
        );
        expect(find.text(WordsWording.comesBackToday), findsNothing);
        await closeSheet(tester);

        await tapWordRow(tester, 'luna');
        expect(
          inSheet(find.byKey(const Key('word-sheet-comes-back'))),
          findsNothing,
        );
      },
    );

    testWidgets(
      'WordSheet shows stageDotsLegend for default and custom stageMax with zero overflow on 390x844 and 412x915',
      (tester) async {
        for (final screen in const [Size(390, 844), Size(412, 915)]) {
          for (final stageMax in const [4, 5]) {
            final rig = await rigged(tester);
            await pumpTab(tester, rig, size: screen, stageMax: stageMax);
            await tapWordRow(tester, 'casa');
            final legend = inSheet(
              find.byKey(const Key('word-sheet-dots-legend')),
            );
            expect(legend, findsOneWidget);
            expect(
              tester.widget<Text>(legend).data,
              WordsWording.stageDotsLegend(stageMax),
            );
            expect(tester.takeException(), isNull);
            await closeSheet(tester);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        }
      },
    );

    testWidgets(
      'Heard in play button preloads, plays, toggles pause, switches lines, and stops on close',
      (tester) async {
        final clips = GateClips();
        final rig = Rig(
          clips: clips,
          course: madeCourse(
            places: [
              place('a', 1, 'Place one', ['s1']),
            ],
            stories: {
              's1': story(
                'S1',
                focus: ['casa'],
                lines: {'a1': 'Una casa.', 'a2': 'Otra casa.'},
              ),
            },
          ),
        );
        rig.played('s1');
        rig.word('casa', ear: 3, due: 1);
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'casa');

        NocheIconData iconOf(int index) => tester
            .widget<NocheIcon>(
              find.descendant(
                of: sheetPlayButtons.at(index),
                matching: find.byType(NocheIcon),
              ),
            )
            .data;

        expect(
          tester.widget<Pressable>(sheetPlayButtons.at(0)).semanticLabel,
          WordsWording.playLineSemantic('Una casa.'),
        );
        expect(iconOf(0), NocheIcons.play);
        await tester.tap(sheetPlayButtons.at(0));
        await tester.pump();
        expect(clips.preloaded, ['a1']);
        expect(clips.played, ['a1']);
        expect(iconOf(0), NocheIcons.pause);
        expect(iconOf(1), NocheIcons.play);

        // Tap second line switches playback.
        await tester.tap(sheetPlayButtons.at(1));
        await tester.pump();
        await tester.pump();
        expect(clips.played, ['a1', 'a2']);
        expect(iconOf(0), NocheIcons.play);
        expect(iconOf(1), NocheIcons.pause);

        // Second tap on active line stops playback.
        await tester.tap(sheetPlayButtons.at(1));
        await tester.pump();
        expect(iconOf(1), NocheIcons.play);

        // Tap again, then close sheet -> stops clip immediately.
        await tester.tap(sheetPlayButtons.at(0));
        await tester.pump();
        expect(iconOf(0), NocheIcons.pause);
        final stopsBeforeClose = clips.stops;
        await closeSheet(tester);
        expect(clips.stops, greaterThan(stopsBeforeClose));
        expect(clips.open.where((c) => !c.isCompleted), isEmpty);
      },
    );

    testWidgets(
      'no-picture word sheet (toca) avoids duplicate heading and keeps 4-dots legend unclipped at 390x844',
      (tester) async {
        final course = madeCourse(
          places: [
            place('a', 1, 'Place one', ['s1']),
          ],
          stories: {
            's1': story(
              'S1',
              focus: ['toca'],
              lines: {'w_toca': 'Toca la mesa.'},
            ),
          },
          marks: {
            'w_toca': [0, 500, 500],
          },
        );
        course.repaso = RepasoData(
          sentences: const [],
          words: [
            RepasoWord(
              word: 'toca',
              place: 'a',
              scoring: RepasoScoring.none,
              meaning: 'touches',
              solo: 'w_toca',
            ),
          ],
        );
        final rig = Rig(course: course);
        rig.played('s1');
        rig.word('toca', ear: 2, due: 1);
        await pumpTab(tester, rig, size: const Size(390, 844));
        await tapWordRow(tester, 'toca');

        expect(tester.widget<NocheSheet>(sheet).title, 'toca');
        expect(
          inSheet(find.byKey(const Key('word-sheet-tile'))),
          findsOneWidget,
        );
        expect(
          inSheet(find.byKey(const Key('word-sheet-heading'))),
          findsNothing,
        );
        expect(inSheet(find.text('toca')), findsOneWidget);
        final legend = inSheet(find.byKey(const Key('word-sheet-dots-legend')));
        expect(legend, findsOneWidget);
        expect(tester.takeException(), isNull);
        final legendRect = tester.getRect(legend);
        final sheetRect = tester.getRect(sheet);
        expect(legendRect.top, greaterThanOrEqualTo(0));
        expect(legendRect.bottom, lessThanOrEqualTo(844));
        expect(legendRect.bottom, lessThanOrEqualTo(sheetRect.bottom));
      },
    );

    testWidgets(
      'tall word sheet scrolls cleanly on 390x844 (both in showNocheSheet and bounded non-scrolling container)',
      (tester) async {
        final course = madeCourse(
          places: [
            place('a', 1, 'Place one', ['s1']),
          ],
          stories: {
            's1': story(
              'S1',
              focus: ['toca'],
              lines: {
                'w_toca': 'toca',
                'l1': 'Toca la puerta.',
                'l2': 'Toca la mesa.',
                'l3': 'Toca el vaso.',
                'l4': 'Toca la silla.',
                'l5': 'Toca el libro.',
              },
            ),
          },
          pairs: ['toca'],
          marks: {
            'w_toca': [0, 500, 500],
            'l1': [0, 500, 500],
            'l2': [0, 500, 500],
            'l3': [0, 500, 500],
            'l4': [0, 500, 500],
            'l5': [0, 500, 500],
          },
        );
        course.repaso = RepasoData(
          sentences: const [],
          words: [
            RepasoWord(
              word: 'toca',
              place: 'a',
              scoring: RepasoScoring.cual,
              meaning: 'touches',
              solo: 'w_toca',
              pairLines: [RepasoPairLine(clip: 'l1', text: 'Toca la puerta.')],
            ),
          ],
        );
        final rig = Rig(course: course);
        rig.played('s1');
        rig.progress.addAddedWord(
          AddedWord(
            word: 'toca',
            meaning: 'touches',
            sentence: 'Toca la puerta ahora.',
            source: AddedWordSource.video,
            sourceTitle: 'Video one',
            addedAt: rig.now,
          ),
        );
        await pumpTab(tester, rig, size: const Size(390, 844));
        await tapWordRow(tester, 'toca');
        expect(tester.takeException(), isNull);

        final legend = inSheet(find.byKey(const Key('word-sheet-dots-legend')));
        expect(legend, findsOneWidget);
        final legendRect = tester.getRect(legend);
        expect(legendRect.top, greaterThanOrEqualTo(0));
        expect(legendRect.bottom, lessThanOrEqualTo(844));

        final remove = inSheet(find.byKey(const Key('word-sheet-remove')));
        await tester.scrollUntilVisible(
          remove,
          120,
          scrollable: inSheet(find.byType(Scrollable)).first,
        );
        await tester.pumpAndSettle();
        final removeRect = tester.getRect(remove);
        expect(removeRect.top, greaterThanOrEqualTo(0));
        expect(removeRect.bottom, lessThanOrEqualTo(844));

        await closeSheet(tester);
        await tester.pumpWidget(const SizedBox.shrink());

        // Part B: Mount WordSheet directly inside a bounded non-scrolling host.
        tester.view.physicalSize = const Size(390, 844) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await rig.course.load();
        final lines = await rig.course.linesWith('toca', const ['s1']);
        final wordSheet = WordSheet(
          services: rig.services,
          record: rig.progress.word('toca')!,
          lines: lines,
        );
        const hostKey = Key('bounded-word-sheet-host');
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Center(
              child: SizedBox(
                key: hostKey,
                width: 390,
                height: 320,
                child: Material(
                  color: NocheColors.panel,
                  child: Builder(
                    builder: (context) => wordSheet.build(context, () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final host = find.byKey(hostKey);
        final hostScrollable = find.descendant(
          of: host,
          matching: find.byType(Scrollable),
        );
        expect(hostScrollable, findsOneWidget);

        final partBLegendFinder = find.descendant(
          of: host,
          matching: find.byKey(const Key('word-sheet-dots-legend')),
        );
        await tester.scrollUntilVisible(
          partBLegendFinder,
          80,
          scrollable: hostScrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final partBLegend = tester.getRect(partBLegendFinder);
        final partBHost = tester.getRect(host);
        expect(partBLegend.top, greaterThanOrEqualTo(partBHost.top));
        expect(partBLegend.bottom, lessThanOrEqualTo(partBHost.bottom));
        wordSheet.closed();
      },
    );
  });
}

/// A catalog whose `load()` waits while [hold] is true, until [release].
class _SlowCatalog extends FakeCourseCatalog {
  _SlowCatalog({
    required List<Map<String, Object?>> places,
    required Map<String, Map<String, Object?>> stories,
  }) : super(
         fetch: madeCourse(places: places, stories: stories).fetch,
       );

  bool hold = false;
  final List<Completer<void>> _waiting = [];

  void release() {
    for (final c in _waiting) {
      c.complete();
    }
    _waiting.clear();
  }

  @override
  Future<void> load() async {
    if (hold) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    return super.load();
  }
}
