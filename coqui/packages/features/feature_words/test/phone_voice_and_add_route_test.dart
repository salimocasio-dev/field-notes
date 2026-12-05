// AddWordRoute() and PhoneVoice speaker coverage across the add sheet and
// word sheet.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_words/feature_words.dart';
import 'package:feature_words/src/add_box.dart';
import 'package:feature_words/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

Finder get _wordField => inSheet(find.byKey(const Key('add-word-field')));
Finder get _meaningField => inSheet(find.byKey(const Key('add-meaning-field')));
Finder get _submit => inSheet(find.byKey(const Key('add-submit')));

Finder _phoneSpeaker(String word) =>
    inSheet(find.byKey(ValueKey('phone-voice-speaker:$word')));

Finder _clipSpeaker(String clipId) =>
    inSheet(find.byKey(ValueKey('speaker:$clipId')));

Future<void> _pumpAddRoute(
  WidgetTester tester,
  Rig rig, {
  Size size = const Size(390, 844),
  double ratio = 3,
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final screen = const WordsModule().screenFor(
    const AddWordRoute(),
    rig.services,
  );
  expect(screen, isA<AddWordSheet>());
  await tester.pumpWidget(
    MaterialApp(
      theme: coquiTheme(),
      home: Scaffold(backgroundColor: NocheColors.ground, body: screen!),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openAddFromTab(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('words-add-pill')));
  await tester.pumpAndSettle();
  expect(sheet, findsOneWidget);
}

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

void main() {
  group('AddWordRoute', () {
    testWidgets('opens with AddBoxSheetBody and sheet title already open', (
      tester,
    ) async {
      final rig = addedRig();
      await _pumpAddRoute(tester, rig);
      expect(find.byKey(const Key('add-word-sheet')), findsOneWidget);
      expect(find.byType(AddBoxSheetBody), findsOneWidget);
      expect(inSheet(find.text(WordsWording.addSheetTitle)), findsOneWidget);
    });

    testWidgets('closing via X button calls nav.back() once', (tester) async {
      final rig = addedRig();
      await _pumpAddRoute(tester, rig);
      await closeSheet(tester);
      expect(rig.nav.backs, 1);
    });

    testWidgets('closing via scrim tap calls nav.back() once', (tester) async {
      final rig = addedRig();
      await _pumpAddRoute(tester, rig);
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      expect(rig.nav.backs, 1);
    });

    testWidgets('adding a word stores it and calls nav.back() once', (
      tester,
    ) async {
      final rig = addedRig();
      await _pumpAddRoute(tester, rig);
      await _type(tester, _wordField, 'zapato');
      await _type(tester, _meaningField, 'shoe');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect([for (final a in rig.progress.addedWords) a.word], ['zapato']);
      expect(rig.nav.backs, 1);
    });

    testWidgets(
      'tapping See opens the word sheet inline, and closing calls nav.back() once',
      (tester) async {
        final rig = addedRig();
        await _pumpAddRoute(tester, rig);
        await _type(tester, _wordField, 'casa');
        await tester.tap(inSheet(find.byKey(const Key('add-see'))));
        await tester.pumpAndSettle();

        expect(rig.nav.backs, 0);
        expect(
          find.byKey(const ValueKey('add-word-route-word:casa')),
          findsOneWidget,
        );
        expect(
          inSheet(find.byKey(const Key('word-sheet-heading'))),
          findsOneWidget,
        );
        expect(tester.widget<NocheSheet>(sheet).title, 'casa');

        await closeSheet(tester);
        expect(rig.nav.backs, 1);
      },
    );

    testWidgets('closing AddWordRoute while phone voice is speaking stops it', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final rig = addedRig(phoneVoice: voice);
      await _pumpAddRoute(tester, rig);
      await _type(tester, _wordField, 'zapato');
      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

      final stopsBefore = voice.stops;
      await closeSheet(tester);
      expect(voice.stops, greaterThan(stopsBefore));
      expect(rig.nav.backs, 1);
    });

    testWidgets(
      'external unmount after opening inline WordSheet saves edited meaning and stops PhoneVoice',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final rig = addedRig(phoneVoice: voice);
        rig.progress.addAddedWord(
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: rig.now,
          ),
        );
        await _pumpAddRoute(tester, rig);
        await _type(tester, _wordField, 'zapato');
        await tester.tap(inSheet(find.byKey(const Key('add-see'))));
        await tester.pumpAndSettle();

        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

        await _type(
          tester,
          inSheet(find.byKey(const Key('word-sheet-meaning-field'))),
          'boot',
        );
        expect(rig.progress.addedWord('zapato')?.meaning, 'shoe');

        final stopsBefore = voice.stops;
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpAndSettle();

        expect(rig.progress.addedWord('zapato')?.meaning, 'boot');
        expect(voice.stops, greaterThan(stopsBefore));
      },
    );
  });

  group('Add sheet PhoneVoice speaker', () {
    testWidgets('unknown word speaks on first tap and stops on second tap', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final rig = addedRig(phoneVoice: voice);
      await pumpTab(tester, rig);
      await _openAddFromTab(tester);

      await _type(tester, _wordField, 'zapato');
      expect(_phoneSpeaker('zapato'), findsOneWidget);
      expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);

      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      expect(voice.stops, 1);
    });

    testWidgets(
      'course word without soloClip shows PhoneVoice; course word with soloClip shows SpeakerButton only',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final rig = addedRig(zapatoInCourse: true, phoneVoice: voice);
        await pumpTab(tester, rig);
        await _openAddFromTab(tester);

        await _type(tester, _wordField, 'pájaro');
        expect(_phoneSpeaker('pájaro'), findsOneWidget);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);

        await _type(tester, _wordField, 'zapato');
        expect(_clipSpeaker('solo-zapato'), findsOneWidget);
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
      },
    );

    testWidgets('already-owned word without soloClip shows PhoneVoice', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final rig = addedRig(phoneVoice: voice);
      await pumpTab(tester, rig);
      await _openAddFromTab(tester);

      await _type(tester, _wordField, 'casa');
      expect(_phoneSpeaker('casa'), findsOneWidget);
      expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);
    });

    testWidgets(
      'hides speaker when phoneVoice is null or locale is unsupported',
      (tester) async {
        final rigNoVoice = addedRig();
        await pumpTab(tester, rigNoVoice);
        await _openAddFromTab(tester);
        await _type(tester, _wordField, 'zapato');
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
        await closeSheet(tester);

        final voiceUnsupported = FakePhoneVoice();
        final rigUnsupported = addedRig(phoneVoice: voiceUnsupported);
        await pumpTab(tester, rigUnsupported);
        await _openAddFromTab(tester);
        await _type(tester, _wordField, 'zapato');
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
      },
    );

    testWidgets('muted clips block PhoneVoice speak call in add sheet', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final clips = FakeClipPlayer()..muted = true;
      final rig = addedRig(clips: clips, phoneVoice: voice);
      await pumpTab(tester, rig);
      await _openAddFromTab(tester);
      await _type(tester, _wordField, 'zapato');

      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      expect(voice.spoken, isEmpty);
    });

    testWidgets(
      'editing word, switching to Goal, adding word, and closing sheet stop PhoneVoice',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final rig = addedRig(phoneVoice: voice);
        await pumpTab(tester, rig);
        await _openAddFromTab(tester);

        // Editing the word stops active speech.
        await _type(tester, _wordField, 'zapato');
        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        final stopsBeforeEdit = voice.stops;
        await _type(tester, _wordField, 'zapatos');
        expect(voice.stops, greaterThan(stopsBeforeEdit));

        // Switching to Goal tab stops active speech.
        await tester.tap(_phoneSpeaker('zapatos'));
        await tester.pumpAndSettle();
        final stopsBeforeGoal = voice.stops;
        await tester.tap(inSheet(find.text(WordsWording.kindGoal)));
        await tester.pumpAndSettle();
        expect(voice.stops, greaterThan(stopsBeforeGoal));

        // Closing via X stops active speech.
        await tester.tap(inSheet(find.text(WordsWording.kindWord)));
        await tester.pumpAndSettle();
        await tester.tap(_phoneSpeaker('zapatos'));
        await tester.pumpAndSettle();
        final stopsBeforeClose = voice.stops;
        await closeSheet(tester);
        expect(voice.stops, greaterThan(stopsBeforeClose));

        // Adding a word stops active speech before closing.
        await _openAddFromTab(tester);
        await _type(tester, _wordField, 'zapato');
        await _type(tester, _meaningField, 'shoe');
        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        final stopsBeforeAdd = voice.stops;
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(voice.stops, greaterThan(stopsBeforeAdd));
      },
    );

    testWidgets(
      'canSpeak is not cached: speaker appears when supportedLocales updates and widget rebuilds',
      (tester) async {
        final voice = FakePhoneVoice();
        final rig = addedRig(phoneVoice: voice);
        await _pumpAddRoute(tester, rig);
        await _type(tester, _wordField, 'zapato');
        expect(_phoneSpeaker('zapato'), findsNothing);

        voice.supportedLocales.add('es-US');
        await _type(tester, _meaningField, 'shoe');
        expect(_phoneSpeaker('zapato'), findsOneWidget);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);
      },
    );
  });

  group('Word sheet PhoneVoice speaker', () {
    testWidgets(
      'added word without clip shows PhoneVoice, speaks on tap, stops on second tap',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final rig = addedRig(phoneVoice: voice);
        rig.progress.addAddedWord(
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: rig.now,
          ),
        );
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');

        expect(_phoneSpeaker('zapato'), findsOneWidget);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);

        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

        final stopsBefore = voice.stops;
        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        expect(voice.stops, stopsBefore + 1);
      },
    );

    testWidgets(
      'course word with soloClip shows SpeakerButton and no PhoneVoice',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final rig = addedRig(zapatoInCourse: true, phoneVoice: voice);
        rig.word('zapato', ear: 1, due: -1);
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');

        expect(_clipSpeaker('solo-zapato'), findsOneWidget);
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
      },
    );

    testWidgets(
      'hides speaker on word sheet when phoneVoice is null or unsupported',
      (tester) async {
        final rigNull = addedRig();
        rigNull.progress.addAddedWord(
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: rigNull.now,
          ),
        );
        await pumpTab(tester, rigNull);
        await tapWordRow(tester, 'zapato');
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
        await closeSheet(tester);

        final rigUnsupported = addedRig(phoneVoice: FakePhoneVoice());
        rigUnsupported.progress.addAddedWord(
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: rigUnsupported.now,
          ),
        );
        await pumpTab(tester, rigUnsupported);
        await tapWordRow(tester, 'zapato');
        expect(_phoneSpeaker('zapato'), findsNothing);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsNothing);
      },
    );

    testWidgets('muted clips block PhoneVoice speak call in word sheet', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final clips = FakeClipPlayer()..muted = true;
      final rig = addedRig(clips: clips, phoneVoice: voice);
      rig.progress.addAddedWord(
        AddedWord(
          word: 'zapato',
          meaning: 'shoe',
          source: AddedWordSource.typed,
          addedAt: rig.now,
        ),
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');

      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      expect(voice.spoken, isEmpty);
    });

    testWidgets(
      'tapping Heard in line clip while PhoneVoice is speaking stops PhoneVoice and plays clip',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: {'es-US'});
        final clips = GateClips();
        final course = madeCourse(
          places: [
            place('casa', 1, 'La casa', ['s1']),
          ],
          stories: {
            's1': {
              'title': 'S1',
              'focus_words': <String>[],
              'clips': {
                'line-1': {'who': 'a', 'text': 'Tengo un zapato nuevo.'},
              },
            },
          },
          marks: {
            'line-1': [0, 500, 500],
          },
        );
        final rig = Rig(course: course, clips: clips, phoneVoice: voice);
        rig.played('s1');
        rig.progress.addAddedWord(
          AddedWord(
            word: 'zapato',
            meaning: 'shoe',
            source: AddedWordSource.typed,
            addedAt: rig.now,
          ),
        );
        await pumpTab(tester, rig);
        await tapWordRow(tester, 'zapato');

        await tester.tap(_phoneSpeaker('zapato'));
        await tester.pumpAndSettle();
        expect(voice.spoken, [(text: 'zapato', locale: 'es-US')]);

        final stopsBefore = voice.stops;
        await tester.tap(sheetPlayButtons.first);
        await tester.pump();
        await tester.pump();
        expect(voice.stops, greaterThan(stopsBefore));
        expect(clips.played, ['line-1']);

        clips.finish();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('closing the word sheet calls phoneVoice.stop()', (
      tester,
    ) async {
      final voice = FakePhoneVoice(supportedLocales: {'es-US'});
      final rig = addedRig(phoneVoice: voice);
      rig.progress.addAddedWord(
        AddedWord(
          word: 'zapato',
          meaning: 'shoe',
          source: AddedWordSource.typed,
          addedAt: rig.now,
        ),
      );
      await pumpTab(tester, rig);
      await tapWordRow(tester, 'zapato');

      await tester.tap(_phoneSpeaker('zapato'));
      await tester.pumpAndSettle();
      final stopsBefore = voice.stops;
      await closeSheet(tester);
      expect(voice.stops, greaterThan(stopsBefore));
    });

    testWidgets(
      'RTL course uses Arabic recognitionLocale for canSpeak and speak',
      (tester) async {
        final course = FakeCourseCatalog.arabic();
        final arLocale = course.language.recognitionLocale;
        final voice = FakePhoneVoice(supportedLocales: {arLocale});
        final rig = Rig(course: course, phoneVoice: voice);
        await rig.playSampleStories();
        await pumpTab(tester, rig);

        final firstWord = rowOrder(tester).first;
        await tapWordRow(tester, firstWord);
        expect(_phoneSpeaker(firstWord), findsOneWidget);
        expect(inSheet(find.text(WordsWording.phoneVoice)), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(_phoneSpeaker(firstWord));
        await tester.pumpAndSettle();
        expect(voice.spoken, [(text: firstWord, locale: arLocale)]);
      },
    );
  });
}
