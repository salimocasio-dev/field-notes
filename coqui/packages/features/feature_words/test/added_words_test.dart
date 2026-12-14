// Adding a word and seeing it in Repaso right away: the add sheet, the notice,
// the counts, and the word sheet of an added word.
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/src/add_box.dart';
import 'package:feature_words/src/motion.dart';
import 'package:feature_words/src/word_sheet.dart';
import 'package:feature_words/src/word_parts.dart'
    show GameChip, WordPicture, wordPicturePathOf;
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_tab.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

Finder get _wordField => inSheet(find.byKey(const Key('add-word-field')));
Finder get _meaningField => inSheet(find.byKey(const Key('add-meaning-field')));
Finder get _submit => inSheet(find.byKey(const Key('add-submit')));

Future<void> _openAdd(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('words-add-pill')));
  await tester.pumpAndSettle();
  expect(sheet, findsOneWidget);
}

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _addUnknown(
  WidgetTester tester,
  String word,
  String meaning,
) async {
  await _type(tester, _wordField, word);
  await _type(tester, _meaningField, meaning);
  await tester.tap(_submit);
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<NochePrimaryButton>(button).onPressed != null;

AddedWord _store(
  Rig rig,
  String word, {
  String? meaning,
  String? sentence,
  AddedWordSource source = AddedWordSource.typed,
  String? title,
  int? at,
}) => rig.progress.addAddedWord(
  AddedWord(
    word: word,
    meaning: meaning,
    sentence: sentence,
    source: source,
    sourceTitle: title,
    addedAt: at ?? rig.now,
  ),
);

int _listeningTotal(Rig rig) =>
    buildWordsViewSync(rig.services).listening.totalWords;

Finder _inRow(String word, String text) =>
    find.descendant(of: wordRow(word), matching: find.text(text));

void main() {
  group('adding a word shows it in Repaso at once', () {
    testWidgets(
      'an unknown word with a typed meaning: every count goes up by one, the notice shows, Start review is there',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig, initialSkill: WordsSkill.speaking);
        final before = _listeningTotal(rig);
        expect(buildWordsViewSync(rig.services).listening.dueToday, 14);

        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');
        expect(find.text(WordsWording.tagNotInCourse), findsOneWidget);
        expect(_enabled(tester, _submit), isFalse);
        expect(find.text(WordsWording.needMeaning), findsOneWidget);
        await _type(tester, _meaningField, 'shoe');
        expect(find.text(WordsWording.needMeaning), findsNothing);
        expect(_enabled(tester, _submit), isTrue);
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);

        // The Listening tab, with every count one up.
        expect(
          tester
              .widget<NocheSegmented<WordsSkill>>(
                find.byType(NocheSegmented<WordsSkill>),
              )
              .selected,
          WordsSkill.listening,
        );
        expect(dueCardCount(tester), '15');
        final chart = tester.widget<NocheBarChart>(find.byType(NocheBarChart));
        expect(chart.items.first.label, WordsWording.bucketToday);
        expect(chart.items.first.value, 15);
        expect(
          find.text(WordsWording.chartHeading(before + 1).toUpperCase()),
          findsOneWidget,
        );
        expect(wordRow('zapato'), findsOneWidget);
        expect(
          _inRow('zapato', WordsWording.addedByYouDue(WordsWording.backToday)),
          findsOneWidget,
        );
        expect(
          find.text('zapato${WordsWording.noticeInReviewTail}'),
          findsOneWidget,
        );
        final button = reviewButton(tester);
        expect(
          (button.label, button.enabled),
          (WordsWording.startReview, true),
        );

        // Repaso asks it.
        final due = repasoServing(
          rig.course,
          rig.progress,
        )!.dueToday(atMs: rig.now);
        expect(due, contains('zapato'));
        expect(due, hasLength(15));
        expect(rig.progress.addedWord('zapato')?.meaning, 'shoe');
        expect(rig.progress.added, isEmpty);

        await tester.tap(find.byKey(const Key('words-review-button')));
        await tester.pumpAndSettle();
        expect(rig.nav.routes, [const ReviewRoute()]);

        // The notice goes after its time.
        await tester.pump(WordsMotion.noticeHold);
        await tester.pump();
        expect(find.byKey(const Key('words-notice')), findsNothing);
      },
    );

    testWidgets(
      'a course word brings its meaning, picture and sound before it is added, and is added by its own spelling',
      (tester) async {
        final requested = <String>[];
        final rig = addedRig(zapatoInCourse: true);
        await pumpTab(
          tester,
          rig,
          imageProvider: fakeWordImageProvider(requested),
        );
        final before = _listeningTotal(rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'ZAPATO');

        expect(inSheet(find.text('zapato')), findsOneWidget);
        expect(inSheet(find.text('shoe')), findsOneWidget);
        expect(find.text(WordsWording.tagInCourse), findsOneWidget);
        expect(inSheet(find.byType(WordPicture)), findsOneWidget);
        final image = tester.widget<Image>(inSheet(find.byType(Image)));
        expect(image.filterQuality, FilterQuality.medium);
        expect(image.isAntiAlias, isTrue);
        expect(requested, ['libros/word_assets/zapato.png?v=39']);
        expect(rig.pictures.shown, isEmpty);
        expect(
          find.text(
            WordsWording.courseBrings(
              meaning: true,
              picture: true,
              sound: true,
            )!,
          ),
          findsOneWidget,
        );
        expect(find.textContaining('every game'), findsNothing);
        expect(_enabled(tester, _submit), isTrue);

        await tester.tap(
          inSheet(find.byKey(const ValueKey('speaker:solo-zapato'))),
        );
        await tester.pumpAndSettle();
        expect(rig.clips.played, ['solo-zapato']);

        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        final stored = rig.progress.addedWords.single;
        expect(stored.word, 'zapato');
        expect(stored.meaning, isNull);
        expect(dueCardCount(tester), '15');
        expect(
          find.text(WordsWording.chartHeading(before + 1).toUpperCase()),
          findsOneWidget,
        );
        expect(
          repasoServing(rig.course, rig.progress)!.dueToday(atMs: rig.now),
          hasLength(15),
        );
        expect(
          find.text('zapato${WordsWording.noticeInReviewTail}'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a course word with a ReviewPair or non-dedicated/non-picturable entry omits WordPicture and picture from courseBrings',
      (tester) async {
        final requested = <String>[];
        final rig = addedRig(
          zapatoInCourse: true,
          wordPictures: const [
            WordPictureEntry(
              word: 'zapato',
              place: 'casa',
              picturable: false,
              image: 'word_assets/zapato.png',
            ),
            WordPictureEntry(
              word: 'pájaro',
              place: 'casa',
              picturable: true,
              image: 'img/story.png',
            ),
          ],
        );
        await rig.course.load();
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: NocheSheet(
                title: WordsWording.addSheetTitle,
                onClose: () {},
                closeLabel: NocheA11y.label(NocheA11y.closeSheet),
                child: AddBoxSheetBody(
                  services: rig.services,
                  close: () {},
                  onAdded: (_) {},
                  onSee: (_) {},
                  imageProvider: fakeWordImageProvider(requested),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _type(tester, _wordField, 'zapato');
        expect(inSheet(find.byType(WordPicture)), findsNothing);
        expect(
          inSheet(
            find.text(
              WordsWording.courseBrings(
                meaning: true,
                picture: false,
                sound: true,
              )!,
            ),
          ),
          findsOneWidget,
        );
        expect(requested, isEmpty);
        expect(rig.pictures.shown, isEmpty);

        await _type(tester, _wordField, 'pájaro');
        expect(inSheet(find.byType(WordPicture)), findsNothing);
        expect(
          inSheet(
            find.text(
              WordsWording.courseBrings(
                meaning: true,
                picture: false,
                sound: false,
              )!,
            ),
          ),
          findsOneWidget,
        );
        expect(requested, isEmpty);
        expect(rig.pictures.shown, isEmpty);
      },
    );

    testWidgets(
      'with no word due, adding one replaces the done line with Start review',
      (tester) async {
        final rig = addedRig(due: 0);
        await pumpTab(tester, rig);
        expect(reviewDoneText(tester), isNotNull);
        expect(find.byKey(const Key('words-review-button')), findsNothing);
        await _openAdd(tester);
        await _addUnknown(tester, 'zapato', 'shoe');
        expect(reviewDoneText(tester), isNull);
        final button = reviewButton(tester);
        expect(
          (button.label, button.enabled),
          (WordsWording.startReview, true),
        );
        expect(dueCardCount(tester), '1');
      },
    );

    testWidgets('a word Repaso cannot serve does not say it comes back today', (
      tester,
    ) async {
      final rig = addedRig(solInCourse: true);
      rig.course.repaso = RepasoData(
        sentences: [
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
          ...rig.course.repaso!.words,
          RepasoWord(
            word: 'nube',
            place: 'casa',
            scoring: RepasoScoring.none,
            sentences: const [0],
          ),
        ],
      );
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'sol');
      expect(find.text(WordsWording.tagInCourse), findsOneWidget);
      // The course brings none of the three: no note about it.
      expect(find.textContaining('from the course'), findsNothing);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      // sol has no unfinished story, so it does not claim noticeStoryTail.
      expect(find.text('sol${WordsWording.noticeInWordsTail}'), findsOneWidget);
      expect(find.textContaining('comes back today'), findsNothing);
      expect(dueCardCount(tester), '14');
      expect(_inRow('sol', WordsWording.addedByYou), findsOneWidget);
      expect(
        repasoServing(rig.course, rig.progress)!.dueToday(atMs: rig.now),
        isNot(contains('sol')),
      );

      // nube has an unfinished story sentence (s2), so it claims noticeStoryTail.
      await _openAdd(tester);
      await _type(tester, _wordField, 'nube');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'nube${WordsWording.noticeInWordsTail}${WordsWording.noticeStoryTail}',
        ),
        findsOneWidget,
      );
      expect(
        _inRow('nube', WordsWording.addedByYouDue(WordsWording.backInStory)),
        findsOneWidget,
      );
    });

    testWidgets(
      'an added word the course does not know and Repaso cannot serve is in your words, with no story',
      (tester) async {
        // No games data: nothing but picture pairs is served.
        final rig = Rig();
        rig.word('casa', ear: 2, due: 3);
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _addUnknown(tester, 'zapato', 'shoe');
        expect(
          find.text('zapato${WordsWording.noticeInWordsTail}'),
          findsOneWidget,
        );
        expect(_inRow('zapato', WordsWording.addedByYou), findsOneWidget);
      },
    );
  });

  group('the notice and the fields stay right', () {
    testWidgets(
      'another save as the sheet closes does not change what the notice says',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');
        await _type(tester, _meaningField, 'shoe');
        await tester.tap(_submit);
        // A later save, before anything has been drawn.
        rig.progress.add('a goal');
        await tester.pumpAndSettle();
        expect(
          find.text('zapato${WordsWording.noticeInReviewTail}'),
          findsOneWidget,
        );
      },
    );

    testWidgets('the add sheet names its fields by their labels, once', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      expect(
        find.bySemanticsLabel(WordsWording.wordFieldLabel('Spanish')),
        findsOneWidget,
      );
      await _type(tester, _wordField, 'zapato');
      expect(
        find.bySemanticsLabel(
          RegExp('^${RegExp.escape(WordsWording.meaningLabel)}'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('add-goal-field')), findsNothing);
      handle.dispose();
    });

    testWidgets('the word sheet names its meaning field by its label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = addedRig();
      _store(rig, 'zapato', meaning: 'shoe');
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');
      expect(find.bySemanticsLabel(WordsWording.yourMeaning), findsOneWidget);
      handle.dispose();
    });
  });

  group('the word field', () {
    testWidgets('empty: the note and a disabled button', (tester) async {
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      expect(find.text(WordsWording.addEmptyNote), findsOneWidget);
      final b = inSheet(
        find.widgetWithText(NochePrimaryButton, WordsWording.addToReview),
      );
      expect(_enabled(tester, b), isFalse);
      await _type(tester, _wordField, '  ?! ');
      expect(find.text(WordsWording.addEmptyNote), findsOneWidget);
    });

    testWidgets(
      'an unknown word needs a meaning; a blank meaning cannot be added',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');
        await _type(tester, _meaningField, '    ');
        expect(_enabled(tester, _submit), isFalse);
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(rig.progress.addedWords, isEmpty);
      },
    );

    testWidgets('the typed meaning survives edits to the word', (tester) async {
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'zapato');
      await _type(tester, _meaningField, 'shoe');
      await _type(tester, _wordField, 'zapatos');
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: _meaningField,
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'shoe',
      );
      expect(_enabled(tester, _submit), isTrue);
    });

    testWidgets('a meaning typed for one word does not slip onto another', (
      tester,
    ) async {
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      String meaning() => tester
          .widget<TextField>(
            find.descendant(
              of: _meaningField,
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text;
      await _type(tester, _wordField, 'zapato');
      await _type(tester, _meaningField, 'shoe');
      // A typo fixed: the same first letter keeps it.
      await _type(tester, _wordField, 'zapatos');
      await _type(tester, _wordField, 'Zapato');
      expect(meaning(), 'shoe');
      // Another word, another first letter: it goes.
      await _type(tester, _wordField, 'plato');
      expect(meaning(), '');
      // Emptied: it goes.
      await _type(tester, _meaningField, 'plate');
      await _type(tester, _wordField, '  ');
      await _type(tester, _wordField, 'plato');
      expect(meaning(), '');
    });

    testWidgets('editing the word and closing the sheet stop a playing clip', (
      tester,
    ) async {
      final clips = GateClips();
      final rig = addedRig(zapatoInCourse: true, clips: clips);
      await pumpTab(tester, rig, imageProvider: fakeWordImageProvider());
      await _openAdd(tester);
      await _type(tester, _wordField, 'zapato');
      await tester.tap(
        inSheet(find.byKey(const ValueKey('speaker:solo-zapato'))),
      );
      await tester.pump();
      await tester.pump();
      expect(clips.open, isNotEmpty);
      final stopsBeforeEdit = clips.stops;
      await _type(tester, _wordField, 'zapatos');
      expect(clips.stops, greaterThan(stopsBeforeEdit));

      await _type(tester, _wordField, 'zapato');
      await tester.tap(
        inSheet(find.byKey(const ValueKey('speaker:solo-zapato'))),
      );
      await tester.pump();
      await tester.pump();
      final stopsBeforeClose = clips.stops;
      await closeSheet(tester);
      expect(clips.stops, greaterThan(stopsBeforeClose));
    });

    testWidgets('a double tap adds once', (tester) async {
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'zapato');
      await _type(tester, _meaningField, 'shoe');
      final ticks = rig.haptics.ticks;
      await tester.tap(_submit);
      await tester.tap(_submit, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(rig.haptics.ticks - ticks, 1);
      expect(rig.progress.addedWords, hasLength(1));
      expect(dueCardCount(tester), '15');
    });

    testWidgets(
      'Enter in the word field moves to the meaning of an unknown word, then adds',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await tester.tap(_wordField);
        await _type(tester, _wordField, 'zapato');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        final meaning = tester.widget<TextField>(
          find.descendant(of: _meaningField, matching: find.byType(TextField)),
        );
        expect(meaning.focusNode!.hasFocus, isTrue);
        expect(rig.progress.addedWords, isEmpty);
        await tester.enterText(_meaningField, 'shoe');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(rig.progress.addedWords.single.word, 'zapato');
      },
    );

    testWidgets('Enter in the word field adds a course word', (tester) async {
      final rig = addedRig(zapatoInCourse: true);
      await pumpTab(tester, rig, imageProvider: fakeWordImageProvider());
      await _openAdd(tester);
      await tester.tap(_wordField);
      await tester.enterText(_wordField, 'zapato');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(rig.progress.addedWords.single.word, 'zapato');
      expect(sheet, findsNothing);
    });
  });

  group('a word he already has', () {
    testWidgets(
      'a course word: says so and when it comes back, saves nothing, and "See" opens its sheet',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'CASA');
        expect(find.text(WordsWording.tagAlready), findsOneWidget);
        expect(find.text(WordsWording.comesBackInDays(3)), findsOneWidget);
        expect(find.text(WordsWording.nothingTwice), findsOneWidget);
        expect(_submit, findsNothing);
        expect(rig.progress.addedWords, isEmpty);

        await tester.tap(inSheet(find.text(WordsWording.seeWord('casa'))));
        await tester.pumpAndSettle();
        expect(rig.progress.addedWords, isEmpty);
        expect(sheet, findsOneWidget);
        expect(tester.widget<NocheSheet>(sheet).title, 'casa');
        expect(
          inSheet(find.byKey(const Key('word-sheet-tile'))),
          findsOneWidget,
        );
        expect(
          inSheet(find.byKey(const Key('word-sheet-heading'))),
          findsNothing,
        );
        expect(inSheet(find.text('casa')), findsOneWidget);
      },
    );

    testWidgets('an added word: the same, and nothing is added twice', (
      tester,
    ) async {
      final rig = addedRig();
      _store(rig, 'zapato', meaning: 'shoe');
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'ZAPATO');
      expect(find.text(WordsWording.tagAlready), findsOneWidget);
      expect(find.text('shoe'), findsWidgets);
      expect(find.text(WordsWording.comesBackToday), findsOneWidget);
      expect(_submit, findsNothing);
      await tester.tap(inSheet(find.text(WordsWording.seeWord('zapato'))));
      await tester.pumpAndSettle();
      expect(rig.progress.addedWords, hasLength(1));
      expect(tester.widget<NocheSheet>(sheet).title, 'zapato');
      expect(inSheet(find.text(WordsWording.youAddedThis)), findsOneWidget);
    });
  });

  group('suggestions', () {
    testWidgets(
      'a word without its accent finds the accented one, and "Use papa instead" adds papa beside papá',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'papá', meaning: 'dad');
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'papa');
        expect(find.text(WordsWording.tagAlready), findsOneWidget);
        expect(inSheet(find.text('papá')), findsOneWidget);
        final use = inSheet(find.text(WordsWording.useTyped('papa')));
        expect(use, findsOneWidget);

        await tester.tap(use);
        await tester.pumpAndSettle();
        expect(find.text(WordsWording.tagNotInCourse), findsOneWidget);
        expect(use, findsNothing);
        await _type(tester, _meaningField, 'potato');
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(
          [for (final a in rig.progress.addedWords) a.word],
          ['papá', 'papa'],
        );
      },
    );

    testWidgets('any change to the word clears "Use it as typed"', (
      tester,
    ) async {
      final rig = addedRig();
      _store(rig, 'papá', meaning: 'dad');
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'papa');
      await tester.tap(inSheet(find.text(WordsWording.useTyped('papa'))));
      await tester.pumpAndSettle();
      await _type(tester, _wordField, 'papa ');
      await _type(tester, _wordField, 'papa');
      expect(find.text(WordsWording.tagAlready), findsOneWidget);
    });

    testWidgets('a short word in front: "la casa" finds casa', (tester) async {
      final rig = addedRig();
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _type(tester, _wordField, 'la casa');
      expect(find.text(WordsWording.tagAlready), findsOneWidget);
      expect(inSheet(find.text(WordsWording.seeWord('casa'))), findsOneWidget);
      expect(
        inSheet(find.text(WordsWording.useTyped('la casa'))),
        findsOneWidget,
      );
    });

    testWidgets(
      'a course word typed without its accent is added as the course spells it',
      (tester) async {
        final rig = addedRig();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'pajaro');
        expect(find.text(WordsWording.tagInCourse), findsOneWidget);
        expect(
          inSheet(find.text(WordsWording.useTyped('pajaro'))),
          findsOneWidget,
        );
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(rig.progress.addedWords.single.word, 'pájaro');
      },
    );
  });

  group('add sheet without goals and unsupported store', () {
    testWidgets(
      'shows "+ Add a word", has no goal UI, and leaves pre-saved goals untouched',
      (tester) async {
        final rig = addedRig();
        rig.progress.add('talk to my 1-year-old');
        await pumpTab(tester, rig);
        expect(find.text('+ Add a word'), findsOneWidget);

        await _openAdd(tester);
        expect(tester.widget<NocheSheet>(sheet).title, 'Add a word');
        for (final label in const [
          'A word',
          'A goal',
          'Save goal',
          'Your goals',
          'YOUR GOALS',
          'talk to my 1-year-old',
        ]) {
          expect(inSheet(find.text(label)), findsNothing, reason: label);
        }
        expect(inSheet(find.byKey(const Key('add-goal-field'))), findsNothing);
        expect(inSheet(find.byKey(const Key('add-goal-save'))), findsNothing);

        await _addUnknown(tester, 'zapato', 'shoe');
        expect(rig.progress.added, ['talk to my 1-year-old']);
        expect(rig.progress.addedWords.single.word, 'zapato');
      },
    );

    testWidgets(
      'a store that holds no added words hides the add pill and does not fall back to a goal form',
      (tester) async {
        final rig = Rig();
        final plain = fakeServices(
          course: rig.course,
          progress: _NoAddedWords(),
          clock: rig.clock,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(body: WordsTab(services: plain)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('words-add-pill')), findsNothing);
        expect(find.text('+ Add a word'), findsNothing);

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: AddBoxSheetBody(
                services: plain,
                close: () {},
                onAdded: (_) {},
                onSee: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('add-goal-field')), findsNothing);
        expect(find.byKey(const Key('add-goal-save')), findsNothing);
        expect(find.byKey(const Key('add-word-field')), findsNothing);
        expect(find.text('Save goal'), findsNothing);
        expect(find.text('A goal'), findsNothing);
        expect(find.text('Your goals'), findsNothing);
      },
    );
  });

  group('the word sheet of an added word', () {
    testWidgets(
      'says "You added this" and where from; a word that was not added says neither',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'zapato', meaning: 'shoe');
        _store(rig, 'chiringa', meaning: 'kite', at: rig.now - 864e5.toInt());
        _store(rig, 'nube', meaning: 'cloud', at: rig.now - 3 * 864e5.toInt());
        _store(rig, 'beso', source: AddedWordSource.video, title: 'Dos besos');
        _store(rig, 'taza', source: AddedWordSource.text);
        await pumpTab(tester, rig);
        Future<void> look(String w, String line) async {
          await tapWordRow(tester, w);
          expect(inSheet(find.text(WordsWording.youAddedThis)), findsOneWidget);
          expect(inSheet(find.text(line)), findsOneWidget);
          expect(
            inSheet(find.byKey(const Key('word-sheet-remove'))),
            findsOneWidget,
          );
          await closeSheet(tester);
        }

        await look('zapato', WordsWording.typedToday);
        await look('chiringa', WordsWording.typedYesterday);
        await look('nube', WordsWording.typedDaysAgo(3));
        await look('beso', WordsWording.keptFromVideo('Dos besos'));
        await look('taza', WordsWording.keptFromText(null));

        await tapWordRow(tester, 'w01');
        expect(inSheet(find.text(WordsWording.youAddedThis)), findsNothing);
        expect(
          inSheet(find.byKey(const Key('word-sheet-remove'))),
          findsNothing,
        );
        expect(
          inSheet(find.text(WordsWording.appearsIn.toUpperCase())),
          findsNothing,
        );
      },
    );

    testWidgets(
      'a meaning the course does not have can be changed: saved on close, kept when blank',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'zapato', meaning: 'shoe');
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');
        final field = inSheet(
          find.byKey(const Key('word-sheet-meaning-field')),
        );
        expect(
          tester
              .widget<TextField>(
                find.descendant(of: field, matching: find.byType(TextField)),
              )
              .controller!
              .text,
          'shoe',
        );
        // Unchanged: nothing is saved.
        await closeSheet(tester);
        expect(rig.progress.addedWord('zapato')?.meaning, 'shoe');

        await tapWordRow(tester, 'zapato');
        await tester.enterText(field, '  sandal ');
        await closeSheet(tester);
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');

        await tapWordRow(tester, 'zapato');
        await tester.enterText(field, '   ');
        await closeSheet(tester);
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');
        await tapWordRow(tester, 'zapato');
        expect(
          tester
              .widget<TextField>(
                find.descendant(of: field, matching: find.byType(TextField)),
              )
              .controller!
              .text,
          'sandal',
        );
      },
    );

    testWidgets(
      'the meaning is saved at once when the X closes the sheet, not only when it settles',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'zapato', meaning: 'shoe');
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');
        await tester.enterText(
          inSheet(find.byKey(const Key('word-sheet-meaning-field'))),
          'sandal',
        );
        await tester.tap(sheetCloseButton);
        await tester.pump();
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');
        await tester.pumpAndSettle();
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');
      },
    );

    testWidgets(
      'the meaning is saved at once when the scrim closes the sheet',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'zapato', meaning: 'shoe');
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');
        await tester.enterText(
          inSheet(find.byKey(const Key('word-sheet-meaning-field'))),
          'sandal',
        );
        await tester.tapAt(const Offset(195, 20));
        await tester.pump();
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');
        await tester.pumpAndSettle();
        expect(rig.progress.addedWord('zapato')?.meaning, 'sandal');
      },
    );

    testWidgets('Enter saves the meaning while the sheet stays open', (
      tester,
    ) async {
      final rig = addedRig();
      _store(rig, 'zapato', meaning: 'shoe');
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');
      final field = inSheet(find.byKey(const Key('word-sheet-meaning-field')));
      await tester.tap(field);
      await tester.enterText(field, 'boot');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(rig.progress.addedWord('zapato')?.meaning, 'boot');
    });

    testWidgets(
      'a course word shows what the course says: its meaning, not editable',
      (tester) async {
        final requested = <String>[];
        final rig = addedRig(zapatoInCourse: true);
        _store(rig, 'zapato');
        await pumpTab(
          tester,
          rig,
          imageProvider: fakeWordImageProvider(requested),
        );
        await tapWordRow(tester, 'zapato');
        expect(inSheet(find.text(WordsWording.means)), findsOneWidget);
        expect(inSheet(find.text('shoe')), findsOneWidget);
        expect(inSheet(find.byType(TextField)), findsNothing);
        expect(inSheet(find.text(WordsWording.yourMeaning)), findsNothing);
        expect(inSheet(find.byType(WordPicture)), findsOneWidget);
        final image = tester.widget<Image>(inSheet(find.byType(Image)));
        expect(image.filterQuality, FilterQuality.medium);
        expect(image.isAntiAlias, isTrue);
        expect(requested, ['libros/word_assets/zapato.png?v=39']);
        expect(rig.pictures.shown, isEmpty);
        // One speaker for the word's own sound.
        await tester.tap(
          inSheet(find.byKey(const ValueKey('speaker:solo-zapato'))),
        );
        await tester.pumpAndSettle();
        expect(rig.clips.played, ['solo-zapato']);
        expect(
          inSheet(find.text(WordsWording.gameName(RepasoGame.cual))),
          findsOneWidget,
        );
      },
    );

    testWidgets('the sentence it was kept with and the games it appears in', (
      tester,
    ) async {
      final rig = addedRig();
      _store(
        rig,
        'zapato',
        meaning: 'shoe',
        sentence: 'Mi zapato es azul.',
        source: AddedWordSource.video,
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');
      expect(
        inSheet(find.text(WordsWording.itsSentence.toUpperCase())),
        findsOneWidget,
      );
      expect(
        inSheet(find.text('Mi zapato es azul.', findRichText: true)),
        findsOneWidget,
      );
      for (final g in [
        RepasoGame.meaning,
        RepasoGame.hear,
        RepasoGame.match,
        RepasoGame.say,
        RepasoGame.build,
      ]) {
        await tester.scrollUntilVisible(
          inSheet(find.text(WordsWording.gameName(g))),
          60,
          scrollable: inSheet(find.byType(Scrollable)).first,
        );
        expect(inSheet(find.text(WordsWording.gameName(g))), findsOneWidget);
      }
      expect(inSheet(find.text(WordsWording.gamesNote)), findsOneWidget);
      expect(
        inSheet(find.text(WordsWording.gameName(RepasoGame.cual))),
        findsNothing,
      );
    });

    testWidgets('Ear and Mouth: dots, "Not said yet", and the return line', (
      tester,
    ) async {
      final rig = addedRig();
      _store(rig, 'zapato', meaning: 'shoe');
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');
      expect(sheetStages(tester), [1, 0]);
      expect(
        tester
            .widget<Text>(
              inSheet(find.byKey(const Key('word-sheet-comes-back'))),
            )
            .data,
        WordsWording.comesBackToday,
      );
      expect(inSheet(find.text(WordsWording.notSaidYet)), findsOneWidget);
      expect(
        inSheet(find.bySemanticsLabel(WordsWording.stageSemantic('Ear', 1, 4))),
        findsOneWidget,
      );
    });

    testWidgets(
      'Remove asks first; Keep it keeps it; Remove takes it out and the counts go down',
      (tester) async {
        final rig = addedRig();
        _store(rig, 'zapato', meaning: 'shoe');
        await pumpTab(tester, rig);
        expect(dueCardCount(tester), '15');

        await tapWordRow(tester, 'zapato');
        final remove = inSheet(find.byKey(const Key('word-sheet-remove')));
        await tester.scrollUntilVisible(
          remove,
          60,
          scrollable: inSheet(find.byType(Scrollable)).first,
        );
        await tester.tap(remove);
        await tester.pumpAndSettle();
        expect(
          inSheet(find.text(WordsWording.removeQuestion('zapato'))),
          findsOneWidget,
        );
        expect(inSheet(find.text(WordsWording.removeBodyOwn)), findsOneWidget);

        await tester.ensureVisible(inSheet(find.text(WordsWording.keepIt)));
        await tester.pumpAndSettle();
        await tester.tap(inSheet(find.text(WordsWording.keepIt)));
        await tester.pumpAndSettle();
        expect(
          inSheet(find.byKey(const Key('word-sheet-remove'))),
          findsOneWidget,
        );
        expect(rig.progress.addedWord('zapato'), isNotNull);

        // A meaning typed and then Remove: the edit is not saved afterwards.
        await tester.enterText(
          inSheet(find.byKey(const Key('word-sheet-meaning-field'))),
          'sandal',
        );
        await tester.tap(inSheet(find.byKey(const Key('word-sheet-remove'))));
        await tester.pumpAndSettle();
        final confirm = inSheet(
          find.byKey(const Key('word-sheet-remove-confirm')),
        );
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        final ticks = rig.haptics.ticks;
        await tester.tap(confirm);
        await tester.tap(confirm, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(rig.haptics.ticks - ticks, 1);
        expect(sheet, findsNothing);
        expect(rig.progress.addedWord('zapato'), isNull);
        expect(rig.progress.addedWords, isEmpty);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
        await tester.pumpAndSettle();
        expect(dueCardCount(tester), '14');
        expect(wordRow('zapato'), findsNothing);
      },
    );

    testWidgets('removing a course word says what happens to it', (
      tester,
    ) async {
      final rig = addedRig(zapatoInCourse: true);
      _store(rig, 'zapato');
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');
      final remove = inSheet(find.byKey(const Key('word-sheet-remove')));
      await tester.scrollUntilVisible(
        remove,
        60,
        scrollable: inSheet(find.byType(Scrollable)).first,
      );
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(inSheet(find.text(WordsWording.removeBodyCourse)), findsOneWidget);
    });

    testWidgets(
      'word sheet "Appears in" chips show Repaso game names in Spanish and fit at phone width',
      (tester) async {
        const expectedNames = <RepasoGame, String>{
          RepasoGame.cual: '¿Cuál?',
          RepasoGame.meaning: '¿Qué significa?',
          RepasoGame.hear: '¿Qué oyes?',
          RepasoGame.match: 'Parejas',
          RepasoGame.say: 'Dilo',
          RepasoGame.build: 'Arma la frase',
        };
        for (final g in RepasoGame.values) {
          expect(WordsWording.gameName(g), expectedNames[g]);
        }

        // Course word: only "¿Cuál?" chip.
        final courseRig = addedRig(zapatoInCourse: true);
        _store(courseRig, 'zapato');
        await pumpTab(tester, courseRig);
        await tapWordRow(tester, 'zapato');
        final courseScrollable = inSheet(find.byType(Scrollable)).first;
        final cualChip = inSheet(find.widgetWithText(GameChip, '¿Cuál?'));
        await tester.scrollUntilVisible(
          cualChip,
          60,
          scrollable: courseScrollable,
        );
        await tester.pumpAndSettle();
        expect(cualChip, findsOneWidget);
        expect(inSheet(find.text('Pick the picture')), findsNothing);
        expect(tester.takeException(), isNull);
        final courseSheetRect = tester.getRect(sheet);
        for (final element in inSheet(find.byType(GameChip)).evaluate()) {
          final chipRect = tester.getRect(find.byWidget(element.widget));
          expect(chipRect.left, greaterThanOrEqualTo(courseSheetRect.left));
          expect(chipRect.right, lessThanOrEqualTo(courseSheetRect.right));
        }
        await closeSheet(tester);

        // Non-course word with a sentence: the five non-cual Spanish chips.
        final ownRig = addedRig();
        _store(
          ownRig,
          'zapato',
          meaning: 'shoe',
          sentence: 'Mi zapato es azul.',
          source: AddedWordSource.video,
        );
        await pumpTab(tester, ownRig);
        await tapWordRow(tester, 'zapato');
        final ownScrollable = inSheet(find.byType(Scrollable)).first;
        for (final label in const [
          '¿Qué significa?',
          '¿Qué oyes?',
          'Parejas',
          'Dilo',
          'Arma la frase',
        ]) {
          final chip = inSheet(find.widgetWithText(GameChip, label));
          await tester.scrollUntilVisible(chip, 60, scrollable: ownScrollable);
          await tester.pumpAndSettle();
          expect(chip, findsOneWidget);
        }
        for (final english in const [
          'What it means',
          'What you hear',
          'Match pairs',
          'Say it',
          'Build the sentence',
        ]) {
          expect(inSheet(find.text(english)), findsNothing);
        }
        expect(tester.takeException(), isNull);
        final ownSheetRect = tester.getRect(sheet);
        for (final element in inSheet(find.byType(GameChip)).evaluate()) {
          final chipRect = tester.getRect(find.byWidget(element.widget));
          expect(chipRect.left, greaterThanOrEqualTo(ownSheetRect.left));
          expect(chipRect.right, lessThanOrEqualTo(ownSheetRect.right));
        }
      },
    );
  });

  group('no overflow', () {
    // The sheets on their own, in a small phone at twice the text size (the
    // tab behind them has its own layout).
    Future<void> openSheet(
      WidgetTester tester,
      Widget Function(BuildContext, VoidCallback) builder, {
      String? title,
    }) async {
      tester.view.physicalSize = const Size(320, 640) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showNocheSheet<void>(
                  context,
                  title: title,
                  builder: builder,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
    }

    Future<void> addSheetFits(
      WidgetTester tester,
      Rig rig, {
      required List<String> words,
      required String unknown,
      required String longMeaning,
    }) async {
      await openSheet(
        tester,
        (context, close) => AddBoxSheetBody(
          services: rig.services,
          close: close,
          onAdded: (_) {},
          onSee: (_) {},
          imageProvider: fakeWordImageProvider(),
        ),
        title: WordsWording.addSheetTitle,
      );
      expect(tester.takeException(), isNull);
      for (final t in [...words, unknown, '${unknown}x']) {
        await _type(tester, _wordField, t);
        expect(tester.takeException(), isNull, reason: t);
      }
      await _type(tester, _meaningField, longMeaning);
      expect(tester.takeException(), isNull);
    }

    Future<void> wordSheetFits(WidgetTester tester, Rig rig, String w) async {
      final sheetOf = WordSheet(
        services: rig.services,
        record: rig.progress.word(w)!,
        picturePath: wordPicturePathOf(rig.course, w),
        imageProvider: fakeWordImageProvider(),
        lines: await rig.course.linesWith(w, playedStories(rig.services)),
      );
      await openSheet(tester, sheetOf.build, title: w);
      expect(tester.takeException(), isNull, reason: w);
      final remove = inSheet(find.byKey(const Key('word-sheet-remove')));
      if (remove.evaluate().isNotEmpty) {
        await tester.scrollUntilVisible(
          remove,
          80,
          scrollable: inSheet(find.byType(Scrollable)).first,
        );
        await tester.tap(remove);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$w, asking');
      }
      await closeSheet(tester);
      sheetOf.closed();
    }

    testWidgets('the add sheet, 320 wide at text scale 2', (tester) async {
      final rig = addedRig(zapatoInCourse: true);
      _store(rig, 'chiringa', meaning: 'a kite');
      await rig.course.load();
      await addSheetFits(
        tester,
        rig,
        words: ['', 'zapato', 'casa', 'chiringa', 'la casa', 'pajaro'],
        unknown: 'extraordinariamente',
        longMeaning: 'a very long meaning that goes on and on and on',
      );
    });

    testWidgets(
      'the word sheet, 320 wide at text scale 2: a course word and added words',
      (tester) async {
        final rig = addedRig(zapatoInCourse: true);
        _store(rig, 'zapato');
        _store(
          rig,
          'chiringa',
          meaning: 'a kite that flies a long way over the hills and the sea',
          sentence: 'La chiringa vuela muy alto sobre las montañas verdes.',
          source: AddedWordSource.video,
          title: 'A very long title of a video about kites and the wind',
        );
        await rig.course.load();
        for (final w in ['zapato', 'chiringa', 'casa']) {
          await wordSheetFits(tester, rig, w);
        }
      },
    );

    testWidgets('Arabic: the add sheet', (tester) async {
      final rig = Rig(course: FakeCourseCatalog.arabic());
      await rig.playSampleStories();
      rig.word('بيت', ear: 4, mouth: 2, mouthN: 2, due: 21, mouthDue: 1);
      _store(rig, 'قطة', meaning: 'a cat');
      await addSheetFits(
        tester,
        rig,
        words: ['بيت', 'قطة'],
        unknown: 'شجرة',
        longMeaning: 'a tree',
      );
    });

    testWidgets('Arabic: the word sheet reads right to left', (tester) async {
      final rig = Rig(course: FakeCourseCatalog.arabic());
      await rig.playSampleStories();
      _store(
        rig,
        'قطة',
        meaning: 'a cat',
        sentence: 'هذه قطة صغيرة.',
        source: AddedWordSource.video,
        title: 'عنوان',
      );
      await rig.course.load();
      final sheetOf = WordSheet(
        services: rig.services,
        record: rig.progress.word('قطة')!,
        lines: const [],
      );
      await openSheet(tester, sheetOf.build, title: 'قطة');
      expect(tester.takeException(), isNull);
      expect(inSheet(find.byKey(const Key('word-sheet-tile'))), findsOneWidget);
      expect(
        inSheet(find.byKey(const Key('word-sheet-heading'))),
        findsNothing,
      );
      expect(inSheet(find.text('قطة')), findsOneWidget);
      final bodyDir = tester.widget<Directionality>(
        find
            .ancestor(
              of: inSheet(find.byKey(const Key('word-sheet-tile'))),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(bodyDir.textDirection, TextDirection.rtl);
      final sentenceText = tester.widget<Text>(
        inSheet(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.textSpan != null &&
                w.textSpan!.toPlainText() == 'هذه قطة صغيرة.',
          ),
        ),
      );
      expect(sentenceText.textDirection, TextDirection.rtl);
      expect(sentenceText.locale, const Locale('ar'));
    });

    Future<void> speakerInside(
      WidgetTester tester,
      Rig rig,
      String w,
      String clip,
      Finder box, {
      bool withPicture = true,
    }) async {
      final sheetOf = WordSheet(
        services: rig.services,
        record: rig.progress.word(w)!,
        picturePath: withPicture ? wordPicturePathOf(rig.course, w) : null,
        imageProvider: fakeWordImageProvider(),
        lines: const [],
      );
      await openSheet(tester, sheetOf.build, title: w);
      expect(tester.takeException(), isNull, reason: w);
      final speaker = inSheet(find.byKey(ValueKey('speaker:$clip')));
      await tester.ensureVisible(speaker);
      await tester.pumpAndSettle();
      final s = tester.getRect(speaker);
      final b = tester.getRect(box);
      expect(
        b.contains(s.topLeft) && b.contains(s.bottomRight),
        isTrue,
        reason: '$s inside $b',
      );
      await tester.tap(speaker);
      await tester.pumpAndSettle();
      expect(rig.clips.played, [clip]);
      sheetOf.closed();
    }

    testWidgets(
      'the speaker of a word with no picture is inside its tile and plays, 320 wide at text scale 2',
      (tester) async {
        final rig = addedRig();
        rig.course.repaso = RepasoData(
          sentences: [],
          words: [
            RepasoWord(
              word: '¿cómo estás?',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: 'solo-zapato',
            ),
          ],
        );
        rig.word('¿cómo estás?', ear: 1, due: -1);
        await rig.course.load();
        await speakerInside(
          tester,
          rig,
          '¿cómo estás?',
          'solo-zapato',
          inSheet(find.byKey(const Key('word-sheet-tile'))),
        );
      },
    );

    testWidgets('the speaker of a word with a picture is inside the picture', (
      tester,
    ) async {
      final rig = addedRig(zapatoInCourse: true);
      rig.word('zapato', ear: 1, due: -1);
      await rig.course.load();
      await speakerInside(
        tester,
        rig,
        'zapato',
        'solo-zapato',
        inSheet(find.byType(WordPicture)),
      );
    });

    testWidgets(
      'right to left: the speaker is inside the tile, on its left (end) side',
      (tester) async {
        final rig = Rig(course: FakeCourseCatalog.arabic());
        await rig.playSampleStories();
        await rig.course.load();
        final lines = await rig.course.linesWith('بيت', [
          'la-lluvia',
          'el-bizcocho',
          'donde-esta-el-pajaro',
        ]);
        final clip = lines.first.clipId;
        rig.course.repaso = RepasoData(
          sentences: [],
          words: [
            RepasoWord(
              word: 'بيت',
              place: 'casa',
              scoring: RepasoScoring.none,
              solo: clip,
            ),
          ],
        );
        rig.word('بيت', ear: 1, due: -1);
        final tile = inSheet(find.byKey(const Key('word-sheet-tile')));
        await speakerInside(tester, rig, 'بيت', clip, tile, withPicture: false);
        final s = tester.getRect(
          inSheet(find.byKey(ValueKey('speaker:$clip'))),
        );
        final b = tester.getRect(tile);
        expect(s.left - b.left, lessThan(b.right - s.right));
      },
    );

    testWidgets('Arabic: the notice after adding a word', (tester) async {
      final rig = Rig(course: FakeCourseCatalog.arabic());
      await rig.playSampleStories();
      rig.word('بيت', ear: 4, mouth: 2, mouthN: 2, due: 21, mouthDue: 1);
      await pumpTab(tester, rig);
      await _openAdd(tester);
      await _addUnknown(tester, 'شجرة', 'a tree');
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('words-notice')), findsOneWidget);
    });
  });

  group('offline dictionary in add sheet and word sheet', () {
    String fieldText(WidgetTester tester, Finder field) => tester
        .widget<TextField>(
          find.descendant(of: field, matching: find.byType(TextField)),
        )
        .controller!
        .text;

    Finder wordSheetMeaningField() =>
        inSheet(find.byKey(const Key('word-sheet-meaning-field')));

    testWidgets(
      'found headword fills meaning, shows dictionary note, adds, and shows sheet note',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'zapato': [DictionaryMeaning(headword: 'zapato', meaning: 'shoe')],
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');

        expect(inSheet(find.text(WordsWording.meaningLabel)), findsOneWidget);
        expect(fieldText(tester, _meaningField), 'shoe');
        expect(
          inSheet(find.text(WordsWording.meaningDictionaryNote)),
          findsOneWidget,
        );
        expect(_enabled(tester, _submit), isTrue);

        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(rig.progress.addedWord('zapato')?.meaning, 'shoe');

        await tapWordRow(tester, 'zapato');
        expect(fieldText(tester, wordSheetMeaningField()), 'shoe');
        expect(
          inSheet(find.text(WordsWording.sheetMeaningNote)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'found inflected form and mixed results format headwords properly',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'fue': [
              DictionaryMeaning(headword: 'ir', meaning: 'to go'),
              DictionaryMeaning(headword: 'ser', meaning: 'to be'),
            ],
            'como': [
              DictionaryMeaning(headword: 'como', meaning: 'like; as'),
              DictionaryMeaning(headword: 'comer', meaning: 'to eat'),
            ],
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);

        await _openAdd(tester);
        await _type(tester, _wordField, 'fue');
        expect(fieldText(tester, _meaningField), 'ir: to go / ser: to be');
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(
          rig.progress.addedWord('fue')?.meaning,
          'ir: to go / ser: to be',
        );
        await tapWordRow(tester, 'fue');
        expect(
          fieldText(tester, wordSheetMeaningField()),
          'ir: to go / ser: to be',
        );
        await closeSheet(tester);

        await tester.scrollUntilVisible(
          find.byKey(const Key('words-add-pill')),
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await _openAdd(tester);
        await _type(tester, _wordField, 'como');
        expect(fieldText(tester, _meaningField), 'like; as / comer: to eat');
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(
          rig.progress.addedWord('como')?.meaning,
          'like; as / comer: to eat',
        );
        await tapWordRow(tester, 'como');
        expect(
          fieldText(tester, wordSheetMeaningField()),
          'like; as / comer: to eat',
        );
      },
    );

    testWidgets(
      'not found in dictionary leaves field empty and disabled until typed',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'zapato': [DictionaryMeaning(headword: 'zapato', meaning: 'shoe')],
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'inventada');

        expect(fieldText(tester, _meaningField), isEmpty);
        expect(inSheet(find.text(WordsWording.meaningHint)), findsOneWidget);
        expect(_enabled(tester, _submit), isFalse);
        expect(inSheet(find.text(WordsWording.needMeaning)), findsOneWidget);

        await _type(tester, _meaningField, 'made up');
        expect(inSheet(find.text(WordsWording.needMeaning)), findsNothing);
        expect(_enabled(tester, _submit), isTrue);
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(rig.progress.addedWord('inventada')?.meaning, 'made up');
      },
    );

    testWidgets(
      'learner edits dictionary-filled meaning in add sheet and later in word sheet',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'zapato': [DictionaryMeaning(headword: 'zapato', meaning: 'shoe')],
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');
        expect(fieldText(tester, _meaningField), 'shoe');

        await _type(tester, _meaningField, 'sneaker');
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(rig.progress.addedWord('zapato')?.meaning, 'sneaker');

        await tapWordRow(tester, 'zapato');
        expect(fieldText(tester, wordSheetMeaningField()), 'sneaker');
        expect(
          inSheet(find.text(WordsWording.sheetMeaningNote)),
          findsOneWidget,
        );
        await tester.enterText(wordSheetMeaningField(), 'boot');
        await closeSheet(tester);
        expect(rig.progress.addedWord('zapato')?.meaning, 'boot');
      },
    );

    testWidgets(
      'course word wins over dictionary in both add sheet and word sheet',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'zapato': [
              DictionaryMeaning(headword: 'zapato', meaning: 'dictionary-shoe'),
            ],
          },
        );
        final rig = addedRig(zapatoInCourse: true, dictionary: dict);
        await pumpTab(tester, rig, imageProvider: fakeWordImageProvider());
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');

        expect(inSheet(find.text('shoe')), findsOneWidget);
        expect(inSheet(find.byType(WordPicture)), findsOneWidget);
        expect(
          inSheet(find.byKey(const ValueKey('speaker:solo-zapato'))),
          findsOneWidget,
        );
        expect(_meaningField, findsNothing);
        expect(dict.lookedUp, isEmpty);

        await tester.tap(_submit);
        await tester.pumpAndSettle();
        await tapWordRow(tester, 'zapato');
        expect(inSheet(find.text('shoe')), findsOneWidget);
        expect(inSheet(find.byType(TextField)), findsNothing);
        expect(inSheet(find.text(WordsWording.sheetMeaningNote)), findsNothing);
      },
    );

    testWidgets(
      'mismatched dictionary language (Arabic course with Spanish dictionary) is not called',
      (tester) async {
        final dict = FakeWordDictionary(
          languageCode: 'es',
          entries: const {
            'قطة': [DictionaryMeaning(headword: 'قطة', meaning: 'cat')],
          },
        );
        final rig = Rig(course: FakeCourseCatalog.arabic(), dictionary: dict);
        await rig.playSampleStories();
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'قطة');

        expect(dict.lookedUp, isEmpty);
        expect(fieldText(tester, _meaningField), isEmpty);
      },
    );

    testWidgets(
      'editing word from dictionary-filled entry to unknown word clears meaning',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'zapato': [DictionaryMeaning(headword: 'zapato', meaning: 'shoe')],
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'zapato');
        expect(fieldText(tester, _meaningField), 'shoe');

        await _type(tester, _wordField, 'zapatilla');
        expect(fieldText(tester, _meaningField), isEmpty);
        expect(_enabled(tester, _submit), isFalse);
      },
    );

    testWidgets(
      'slow dictionary lookup does not overwrite learner-typed meaning',
      (tester) async {
        final completer = Completer<List<DictionaryMeaning>>();
        final dict = FakeWordDictionary(onLookup: (_) => completer.future);
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);

        await tester.enterText(_wordField, 'zapato');
        await tester.pump();
        await _type(tester, _meaningField, 'my shoe');

        completer.complete(const [
          DictionaryMeaning(headword: 'zapato', meaning: 'shoe'),
        ]);
        await tester.pumpAndSettle();

        expect(fieldText(tester, _meaningField), 'my shoe');
      },
    );

    testWidgets(
      'out-of-order dictionary responses keep the latest word meaning',
      (tester) async {
        final fuCompleter = Completer<List<DictionaryMeaning>>();
        final fueCompleter = Completer<List<DictionaryMeaning>>();
        final dict = FakeWordDictionary(
          onLookup: (word) {
            if (word == 'fu') return fuCompleter.future;
            if (word == 'fue') return fueCompleter.future;
            return Future.value(const []);
          },
        );
        final rig = addedRig(dictionary: dict);
        await pumpTab(tester, rig);
        await _openAdd(tester);

        await tester.enterText(_wordField, 'fu');
        await tester.pump();
        await tester.enterText(_wordField, 'fue');
        await tester.pump();

        fueCompleter.complete(const [
          DictionaryMeaning(headword: 'ir', meaning: 'to go'),
          DictionaryMeaning(headword: 'ser', meaning: 'to be'),
        ]);
        await tester.pumpAndSettle();
        expect(fieldText(tester, _meaningField), 'ir: to go / ser: to be');

        fuCompleter.complete(const [
          DictionaryMeaning(headword: 'fu', meaning: 'stale'),
        ]);
        await tester.pumpAndSettle();
        expect(fieldText(tester, _meaningField), 'ir: to go / ser: to be');
      },
    );

    testWidgets(
      'tapping Use typed instead of suggestion queries dictionary and fills meaning',
      (tester) async {
        final dict = FakeWordDictionary(
          entries: const {
            'papa': [DictionaryMeaning(headword: 'papa', meaning: 'potato')],
          },
        );
        final rig = addedRig(dictionary: dict);
        _store(rig, 'papá', meaning: 'dad');
        await pumpTab(tester, rig);
        await _openAdd(tester);
        await _type(tester, _wordField, 'papa');

        expect(dict.lookedUp, isEmpty);
        await tester.tap(inSheet(find.byKey(const Key('add-use-typed'))));
        await tester.pumpAndSettle();

        expect(dict.lookedUp, ['papa']);
        expect(fieldText(tester, _meaningField), 'potato');
      },
    );
  });
}

/// A store with no added words: it implements only the plain progress store.
class _NoAddedWords implements ProgressStore {
  @override
  Stream<void> get changes => const Stream.empty();

  @override
  List<WordRecord> get words => const [];

  @override
  Map<String, dynamic>? get levelResult => null;

  @override
  List<String> due(Skill skill, {int? at}) => const [];

  @override
  bool played(String id) => false;

  @override
  bool openForSpeaking(String word) => false;

  @override
  List<String> get added => const [];

  @override
  void add(String wordOrGoal) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
