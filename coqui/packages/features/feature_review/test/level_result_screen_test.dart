import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/src/logic/lesson_base.dart' hide ReviewStrings;
import 'package:feature_review/src/logic/level_check.dart';
import 'package:feature_review/src/ui/level_check_screen.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/fixture_catalog.dart';
import 'support/lab.dart';
import 'support/recording_store.dart';

void main() {
  group('LevelCheckSession.resolveStartPlace', () {
    test('maps frontier 0, 1, 10 to La casa with allStoriesDone false', () {
      for (final frontier in [0, 1, 10]) {
        final resolved = LevelCheckSession.resolveStartPlace(
          frontier,
          course.places,
        );
        expect(resolved.place?.name, 'La casa', reason: 'frontier=$frontier');
        expect(resolved.allStoriesDone, isFalse, reason: 'frontier=$frontier');
      }
    });

    test('maps frontier 11, 13, 22 to El parque with allStoriesDone false', () {
      for (final frontier in [11, 13, 22]) {
        final resolved = LevelCheckSession.resolveStartPlace(
          frontier,
          course.places,
        );
        expect(resolved.place?.name, 'El parque', reason: 'frontier=$frontier');
        expect(resolved.allStoriesDone, isFalse, reason: 'frontier=$frontier');
      }
    });

    test('maps frontier 23, 30, 34 to La cocina with allStoriesDone false', () {
      for (final frontier in [23, 30, 34]) {
        final resolved = LevelCheckSession.resolveStartPlace(
          frontier,
          course.places,
        );
        expect(resolved.place?.name, 'La cocina', reason: 'frontier=$frontier');
        expect(resolved.allStoriesDone, isFalse, reason: 'frontier=$frontier');
      }
    });

    test('maps frontier 35 (all course.json stories) to La cocina with allStoriesDone true', () {
      final resolved = LevelCheckSession.resolveStartPlace(35, course.places);
      expect(resolved.place?.name, 'La cocina');
      expect(resolved.allStoriesDone, isTrue);
    });

    test('maps frontier 35 to El colmado when a 4th place has stories', () {
      final placesWithColmado = [
        for (final p in course.places)
          p.id == 'colmado'
              ? Place(
                  id: p.id,
                  n: p.n,
                  name: p.name,
                  en: p.en,
                  stories: const ['en-el-colmado'],
                )
              : p,
      ];
      final resolved = LevelCheckSession.resolveStartPlace(
        35,
        placesWithColmado,
      );
      expect(resolved.place?.name, 'El colmado');
      expect(resolved.allStoriesDone, isFalse);
    });

    test('skips leading place with empty stories', () {
      final places = [
        Place(id: 'empty', n: 0, name: 'Empty', en: 'Empty'),
        Place(
          id: 'first',
          n: 1,
          name: 'La casa',
          en: 'House',
          stories: const ['s1', 's2'],
        ),
      ];
      final resolved = LevelCheckSession.resolveStartPlace(0, places);
      expect(resolved.place?.name, 'La casa');
      expect(resolved.allStoriesDone, isFalse);
    });

    test(
      'returns null place and allStoriesDone false for empty places list',
      () {
        final resolved = LevelCheckSession.resolveStartPlace(5, const []);
        expect(resolved.place, isNull);
        expect(resolved.allStoriesDone, isFalse);
      },
    );

    test('falls back to places.first when no place has stories', () {
      final places = [
        Place(id: 'p1', n: 1, name: 'Primero', en: 'First'),
        Place(id: 'p2', n: 2, name: 'Segundo', en: 'Second'),
      ];
      final resolved = LevelCheckSession.resolveStartPlace(5, places);
      expect(resolved.place?.name, 'Primero');
      expect(resolved.allStoriesDone, isFalse);
    });

    test('clamps negative frontier to 0', () {
      final resolved = LevelCheckSession.resolveStartPlace(-4, course.places);
      expect(resolved.place?.name, 'La casa');
      expect(resolved.allStoriesDone, isFalse);
    });
  });

  group('LevelCheckSession.savedProgressFrontier', () {
    test('returns 0 on an empty store', () {
      final store = FakeProgressStore(clock: FakeClock(kNow), json: dbJson([]));
      expect(LevelCheckSession.savedProgressFrontier(store, course.places), 0);
    });

    test('returns stored levelResult historias when no stories are played', () {
      final store = FakeProgressStore(
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': <String, dynamic>{},
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
          'nivel': {'t': kNow, 'log': <Object?>[], 'historias': 11},
        }),
      );
      expect(LevelCheckSession.savedProgressFrontier(store, course.places), 11);
    });

    test('returns leading played story count when nivel is absent', () {
      final allStories = [for (final p in course.places) ...p.stories];
      final store = FakeProgressStore(
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': {
            for (final id in allStories.take(23)) id: {'n': 1, 'primera': kNow},
          },
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
        }),
      );
      expect(LevelCheckSession.savedProgressFrontier(store, course.places), 23);
    });

    test('returns max of historias and leading played story count', () {
      final allStories = [for (final p in course.places) ...p.stories];
      final higherPlayed = FakeProgressStore(
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': {
            for (final id in allStories.take(23)) id: {'n': 1, 'primera': kNow},
          },
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
          'nivel': {'t': kNow, 'log': <Object?>[], 'historias': 11},
        }),
      );
      expect(
        LevelCheckSession.savedProgressFrontier(higherPlayed, course.places),
        23,
      );

      final higherHistorias = FakeProgressStore(
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': {
            for (final id in allStories.take(11)) id: {'n': 1, 'primera': kNow},
          },
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
          'nivel': {'t': kNow, 'log': <Object?>[], 'historias': 25},
        }),
      );
      expect(
        LevelCheckSession.savedProgressFrontier(higherHistorias, course.places),
        25,
      );
    });

    test('stops counting leading played stories at first unplayed story', () {
      final allStories = [for (final p in course.places) ...p.stories];
      final store = FakeProgressStore(
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': {
            allStories[1]: {'n': 1, 'primera': kNow},
          },
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
        }),
      );
      expect(LevelCheckSession.savedProgressFrontier(store, course.places), 0);
    });
  });

  group('LevelCheckScreen result card', () {
    Future<Lab> playScenario(
      WidgetTester t,
      bool Function(int story, int k) right, {
      double width = 412,
      double height = 915,
      double dpr = 2.625,
    }) async {
      setPhone(t, width, height, dpr);
      final lab = Lab(t, db: dbJson([]));
      await lab.openLevel();
      await lab.start();
      await lab.driveLevel(right);
      expect(lab.lv.screen, LessonScreen.end);
      return lab;
    }

    testWidgets('all wrong shows 0 of 3 right, A1, Starting place La casa', (
      t,
    ) async {
      final lab = await playScenario(t, (s, k) => false);
      final res = lab.lv.result!;
      expect(res.frontier, 0);
      expect(res.rightCount, 0);
      expect(res.totalAsked, 3);
      expect(res.cefr, 'A1');
      expect(res.startPlace?.name, 'La casa');
      expect(res.allStoriesDone, isFalse);

      expect(find.text(ReviewStrings.levelDoneTitle), findsOneWidget);
      expect(find.text(ReviewStrings.levelStart), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-card')), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-score')), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-level')), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-place')), findsOneWidget);
      expect(find.text('Score'), findsOneWidget);
      expect(find.text('0 of 3 right'), findsOneWidget);
      expect(find.text('Level'), findsOneWidget);
      expect(find.text('A1'), findsOneWidget);
      expect(find.text('Starting place'), findsOneWidget);
      expect(find.text('La casa'), findsOneWidget);
    });

    testWidgets(
      'frontier 11 (s <= 11) shows score, A1, and Starting place El parque',
      (t) async {
        final lab = await playScenario(t, (s, k) => s <= 11);
        final res = lab.lv.result!;
        expect(res.frontier, 11);
        expect(res.startPlace?.name, 'El parque');
        expect(res.allStoriesDone, isFalse);

        final expectedScore = '${res.rightCount} of ${res.totalAsked} right';
        expect(
          find.text('You already understand the first 11 stories.'),
          findsOneWidget,
        );
        expect(find.text(expectedScore), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('Starting place'), findsOneWidget);
        expect(find.text('El parque'), findsOneWidget);
      },
    );

    testWidgets(
      'frontier 30 (s <= 30) shows score, A1, and Starting place La cocina',
      (t) async {
        final lab = await playScenario(t, (s, k) => s <= 30);
        final res = lab.lv.result!;
        expect(res.frontier, 30);
        expect(res.startPlace?.name, 'La cocina');
        expect(res.allStoriesDone, isFalse);

        final expectedScore = '${res.rightCount} of ${res.totalAsked} right';
        expect(
          find.text('You already understand the first 30 stories.'),
          findsOneWidget,
        );
        expect(find.text(expectedScore), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('Starting place'), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
      },
    );

    testWidgets(
      'all right (frontier 35) shows score, A1, and Completed through La cocina',
      (t) async {
        final lab = await playScenario(t, (s, k) => true);
        final res = lab.lv.result!;
        expect(res.frontier, 35);
        expect(res.rightCount, res.totalAsked);
        expect(res.startPlace?.name, 'La cocina');
        expect(res.allStoriesDone, isTrue);

        final expectedScore = '${res.totalAsked} of ${res.totalAsked} right';
        expect(
          find.text('You already understand the first 35 stories.'),
          findsOneWidget,
        );
        expect(find.text(expectedScore), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('Completed through'), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
      },
    );

    testWidgets('preserves existing levelResult cefr A2 on result card', (
      t,
    ) async {
      setPhone(t, 412, 915, 2.625);
      final vt = VirtualTime(settler: t.idle);
      final store = RecordingStore(
        vt,
        clock: FakeClock(kNow),
        json: jsonEncode({
          'palabras': <String, dynamic>{},
          'dias': <String, dynamic>{},
          'cuentos': <String, dynamic>{},
          'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
          'minutos': 0,
          'v': 1,
          'nivel': {
            't': kNow,
            'log': <Object?>[],
            'historias': 11,
            'cefr': 'A2',
          },
        }),
      );
      final clips = ScriptedClips(vt);
      final services = fakeServices(
        progress: store,
        course: course,
        clips: clips,
        clock: vt,
        rng: FakeRng(1),
        nav: FakeNavigator(),
        pictures: FakePictureSource(),
      );
      final key = GlobalKey<LevelCheckScreenState>();
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LevelCheckScreen(key: key, services: services, wait: vt.wait),
        ),
      );
      await vt.settle();
      await t.pump();
      await t.tap(find.byType(NochePlayDisc));
      await vt.settle();
      await t.pump();

      var acted = -1;
      for (
        var i = 0;
        i < 200000 && key.currentState!.session.screen != LessonScreen.end;
        i++
      ) {
        final lv = key.currentState!.session;
        final ps = lv.panels;
        if (ps != null && lv.ready && acted != lv.index) {
          acted = lv.index;
          final r = ps.indexWhere((p) => p.right);
          lv.touch(r);
        }
        if (!vt.fireNext()) break;
        await vt.settle();
      }
      await t.pump(const Duration(milliseconds: 400));

      final lv = key.currentState!.session;
      expect(lv.screen, LessonScreen.end);
      expect(lv.result!.cefr, 'A2');
      expect(find.text('A2'), findsOneWidget);
      expect(find.text('A1'), findsNothing);
    });

    testWidgets(
      'mid-check feedback stays neutral (ChoiceRing.selected only, no badges or dim) for both right and wrong touches',
      (t) async {
        final lab = Lab(t, db: dbJson([]));
        setPhone(t, 412, 915, 2.625);
        await lab.openLevel();
        await lab.start();

        // First question: touch the RIGHT choice
        await lab.until(() => lab.lv.ready);
        final rightIdx = lab.lv.panels!.indexWhere((p) => p.right);
        await lab.touchPicture(rightIdx);
        await lab.advance(100);
        for (var k = 0; k < lab.choices.length; k++) {
          expect(
            lab.choices[k].ring,
            k == rightIdx ? ChoiceRing.selected : ChoiceRing.none,
          );
          expect(lab.choices[k].check, isFalse);
          expect(lab.choices[k].dim, ChoiceDim.none);
        }
        expect(find.byType(LocalNocheCheckBadge), findsNothing);
        expect(find.byType(LocalNocheWrongBadge), findsNothing);

        // Advance to second question: touch a WRONG choice
        await lab.until(() => lab.lv.ready && lab.lv.index == 1);
        final wrongIdx = (lab.lv.panels!.indexWhere((p) => p.right) + 1) % 4;
        await lab.touchPicture(wrongIdx);
        await lab.advance(100);
        for (var k = 0; k < lab.choices.length; k++) {
          expect(
            lab.choices[k].ring,
            k == wrongIdx ? ChoiceRing.selected : ChoiceRing.none,
          );
          expect(lab.choices[k].check, isFalse);
          expect(lab.choices[k].dim, ChoiceDim.none);
        }
        expect(find.byType(LocalNocheCheckBadge), findsNothing);
        expect(find.byType(LocalNocheWrongBadge), findsNothing);
      },
    );

    final viewports = <({String name, double w, double h, double dpr})>[
      (name: 'portrait 390x844', w: 390, h: 844, dpr: 3),
      (name: 'portrait 412x915', w: 412, h: 915, dpr: 2.625),
      (name: 'landscape 844x390', w: 844, h: 390, dpr: 2),
      (name: 'laptop 1280x800', w: 1280, h: 800, dpr: 1),
    ];

    for (final vp in viewports) {
      testWidgets(
        'responsive layout on ${vp.name} keeps card in bounds without overlapping To the map',
        (t) async {
          await playScenario(
            t,
            (s, k) => s <= 11,
            width: vp.w,
            height: vp.h,
            dpr: vp.dpr,
          );
          expect(t.takeException(), isNull);

          final cardFinder = find.byKey(const Key('level-check-result-card'));
          final buttonFinder = find.byKey(const Key('level-check-end-action'));
          expect(cardFinder, findsOneWidget);
          expect(buttonFinder, findsOneWidget);

          final cardRect = t.getRect(cardFinder);
          final buttonRect = t.getRect(buttonFinder);

          expect(cardRect.left, greaterThanOrEqualTo(0));
          expect(cardRect.top, greaterThanOrEqualTo(0));
          expect(cardRect.right, lessThanOrEqualTo(vp.w));
          expect(cardRect.bottom, lessThanOrEqualTo(vp.h));
          expect(
            cardRect.overlaps(buttonRect),
            isFalse,
            reason:
                '${vp.name}: card $cardRect overlaps To the map $buttonRect',
          );
        },
      );
    }

    testWidgets(
      'Arabic RTL course displays Arabic place name RTL with ar locale, score, and level',
      (t) async {
        setPhone(t, 390, 844, 3);
        final baseCourse = FakeCourseCatalog.arabic();
        await baseCourse.load();
        final arabicCourse = _ArabicLevelCourse(baseCourse);
        final vt = VirtualTime(settler: t.idle);
        final store = RecordingStore(
          vt,
          clock: FakeClock(kNow),
          json: dbJson([]),
        );
        final clips = ScriptedClips(vt);
        final services = fakeServices(
          progress: store,
          course: arabicCourse,
          clips: clips,
          clock: vt,
          rng: FakeRng(1),
          nav: FakeNavigator(),
          reduceMotion: true,
        );
        final key = GlobalKey<LevelCheckScreenState>();
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: LevelCheckScreen(key: key, services: services, wait: vt.wait),
          ),
        );
        await vt.settle();
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.byType(NochePlayDisc));
        await vt.settle();
        await t.pump(const Duration(milliseconds: 50));

        final session = key.currentState!.session;
        var acted = -1;
        for (
          var step = 0;
          step < 4000 && session.screen != LessonScreen.end;
          step++
        ) {
          if (session.panels != null &&
              session.ready &&
              acted != session.index) {
            acted = session.index;
            await t.pump(const Duration(milliseconds: 50));
            final right = session.panels!.indexWhere((p) => p.right);
            session.touch(right);
            await vt.settle();
            await t.pump(const Duration(milliseconds: 50));
          } else {
            if (!vt.fireNext()) break;
            await vt.settle();
          }
        }
        await t.pump(const Duration(milliseconds: 50));
        expect(t.takeException(), isNull);
        expect(session.screen, LessonScreen.end);

        final res = session.result!;
        final expectedPlace = arabicCourse.places.first.name;
        expect(res.startPlace?.name, expectedPlace);
        expect(
          find.byKey(const Key('level-check-result-score')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('level-check-result-level')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('level-check-result-place')),
          findsOneWidget,
        );
        expect(
          find.text('${res.rightCount} of ${res.totalAsked} right'),
          findsOneWidget,
        );
        expect(find.text(res.cefr), findsOneWidget);

        final placeFinder = find.text(expectedPlace);
        expect(placeFinder, findsOneWidget);
        final placeWidget = t.widget<Text>(placeFinder);
        expect(placeWidget.textDirection, TextDirection.rtl);
        expect(placeWidget.locale, const Locale('ar'));
      },
    );

    testWidgets('empty levelItems hides score row and shows A1 and La casa', (
      t,
    ) async {
      setPhone(t, 412, 915, 2.625);
      final emptyCourse = FixtureCatalog({
        ...readFixture('course.json'),
        'levelItems': <Object?>[],
      });
      final vt = VirtualTime(settler: t.idle);
      final store = RecordingStore(
        vt,
        clock: FakeClock(kNow),
        json: dbJson([]),
      );
      final clips = ScriptedClips(vt);
      final services = fakeServices(
        progress: store,
        course: emptyCourse,
        clips: clips,
        clock: vt,
        rng: FakeRng(1),
        nav: FakeNavigator(),
        pictures: FakePictureSource(),
      );
      final key = GlobalKey<LevelCheckScreenState>();
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LevelCheckScreen(key: key, services: services, wait: vt.wait),
        ),
      );
      await vt.settle();
      await t.pump();
      await t.tap(find.byType(NochePlayDisc));
      await vt.settle();
      await t.pump();

      for (
        var i = 0;
        i < 200 && key.currentState!.session.screen != LessonScreen.end;
        i++
      ) {
        if (!vt.fireNext()) break;
        await vt.settle();
      }
      await t.pump();
      expect(t.takeException(), isNull);

      final lv = key.currentState!.session;
      expect(lv.screen, LessonScreen.end);
      expect(lv.result!.totalAsked, 0);
      expect(lv.result!.rightCount, 0);
      expect(lv.result!.cefr, 'A1');
      expect(lv.result!.startPlace?.name, 'La casa');

      expect(find.text('Level check done'), findsOneWidget);
      expect(find.text('You start at the beginning.'), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-card')), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-score')), findsNothing);
      expect(find.text('0 of 0 right'), findsNothing);
      expect(find.byKey(const Key('level-check-result-level')), findsOneWidget);
      expect(find.text('A1'), findsOneWidget);
      expect(find.byKey(const Key('level-check-result-place')), findsOneWidget);
      expect(find.text('Starting place'), findsOneWidget);
      expect(find.text('La casa'), findsOneWidget);
    });

    Future<void> retakeOnLab(
      Lab lab,
      WidgetTester t,
      bool Function(int story, int k) right,
    ) async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      await lab.openLevel();
      await lab.start();
      await lab.driveLevel(right);
      expect(lab.lv.screen, LessonScreen.end);
    }

    int presumeCalls(RecordingStore store) =>
        store.calls.where((c) => c['op'] == 'presume').length;

    testWidgets(
      '#601 retake: failing after placing at La cocina keeps progress and shows Current place La cocina',
      (t) async {
        final allStories = [for (final p in course.places) ...p.stories];
        final lab = await playScenario(t, (s, k) => s <= 23);
        final firstRes = lab.lv.result!;
        expect(firstRes.frontier, 23);
        expect(firstRes.savedFrontier, 23);
        expect(firstRes.keptPrevious, isFalse);
        expect(firstRes.startPlace?.name, 'La cocina');
        expect(lab.store.levelResult?['historias'], 23);
        expect(presumeCalls(lab.store), 1);
        for (final id in allStories.take(23)) {
          expect(lab.store.played(id), isTrue);
        }
        final firstWords = List<String>.from(firstRes.words);
        expect(firstWords, isNotEmpty);
        for (final w in firstWords) {
          expect(lab.store.word(w)!.ear.etapa, greaterThanOrEqualTo(3));
        }

        await retakeOnLab(lab, t, (s, k) => false);
        final res = lab.lv.result!;
        expect(res.frontier, 0);
        expect(res.savedFrontier, 23);
        expect(res.keptPrevious, isTrue);
        expect(res.rightCount, 0);
        expect(res.totalAsked, 3);
        expect(res.startPlace?.name, 'La cocina');
        expect(res.allStoriesDone, isFalse);

        expect(find.text(ReviewStrings.levelDoneTitle), findsOneWidget);
        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(find.text(ReviewStrings.levelScore(0, 3)), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text(ReviewStrings.levelCurrentPlaceLabel), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);

        expect(find.text(ReviewStrings.levelStart), findsNothing);
        expect(find.text(ReviewStrings.levelStartPlaceLabel), findsNothing);
        expect(find.text('La casa'), findsNothing);

        expect(lab.store.levelResult?['historias'], 23);
        for (final id in allStories.take(23)) {
          expect(lab.store.played(id), isTrue);
        }
        for (final w in firstWords) {
          expect(lab.store.word(w)!.ear.etapa, greaterThanOrEqualTo(3));
        }
        expect(presumeCalls(lab.store), 1);
      },
    );

    testWidgets(
      'partial worse retake (11 after 23) keeps La cocina and does not overwrite historias',
      (t) async {
        final lab = await playScenario(t, (s, k) => s <= 23);
        expect(lab.lv.result!.frontier, 23);
        expect(presumeCalls(lab.store), 1);

        await retakeOnLab(lab, t, (s, k) => s <= 11);
        final res = lab.lv.result!;
        expect(res.keptPrevious, isTrue);
        expect(res.frontier, 11);
        expect(res.savedFrontier, 23);
        expect(res.startPlace?.name, 'La cocina');
        expect(res.allStoriesDone, isFalse);

        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(find.text(ReviewStrings.levelCurrentPlaceLabel), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
        expect(find.text('El parque'), findsNothing);
        expect(
          find.text(ReviewStrings.levelStoriesUnderstood(11)),
          findsNothing,
        );

        expect(lab.store.levelResult?['historias'], 23);
        expect(presumeCalls(lab.store), 1);
      },
    );

    testWidgets(
      'retake with stored A2 and all wrong preserves A2, a1Done, historias 23, and Current place La cocina',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final lab = Lab(
          t,
          db: jsonEncode({
            'palabras': <String, dynamic>{},
            'dias': <String, dynamic>{},
            'cuentos': <String, dynamic>{},
            'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
            'minutos': 0,
            'v': 1,
            'nivel': {
              't': kNow,
              'log': <Object?>[],
              'historias': 23,
              'cefr': 'A2',
              'a1Done': kNow,
            },
          }),
        );
        await lab.openLevel();
        await lab.start();
        await lab.driveLevel((s, k) => false);

        final res = lab.lv.result!;
        expect(res.cefr, 'A2');
        expect(res.keptPrevious, isTrue);
        expect(res.savedFrontier, 23);
        expect(res.startPlace?.name, 'La cocina');

        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(find.text('A2'), findsOneWidget);
        expect(find.text('A1'), findsNothing);
        expect(find.text(ReviewStrings.levelCurrentPlaceLabel), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);

        expect(lab.store.levelResult?['cefr'], 'A2');
        expect(lab.store.levelResult?['a1Done'], kNow);
        expect(lab.store.levelResult?['historias'], 23);
        expect(presumeCalls(lab.store), 0);
      },
    );

    testWidgets(
      'retake with better result (23 after 11) advances placement and calls presume again',
      (t) async {
        final lab = await playScenario(t, (s, k) => s <= 11);
        expect(lab.lv.result!.frontier, 11);
        expect(lab.lv.result!.startPlace?.name, 'El parque');
        expect(presumeCalls(lab.store), 1);

        await retakeOnLab(lab, t, (s, k) => s <= 23);
        final res = lab.lv.result!;
        expect(res.keptPrevious, isFalse);
        expect(res.frontier, 23);
        expect(res.savedFrontier, 23);
        expect(res.startPlace?.name, 'La cocina');

        expect(
          find.text(ReviewStrings.levelStoriesUnderstood(23)),
          findsOneWidget,
        );
        expect(find.text(ReviewStrings.levelStartPlaceLabel), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
        expect(lab.store.levelResult?['historias'], 23);
        expect(presumeCalls(lab.store), 2);
      },
    );

    testWidgets(
      'manual story progress (1..23 played, no nivel) keeps Current place La cocina on all-wrong check',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final allStories = [for (final p in course.places) ...p.stories];
        final lab = Lab(
          t,
          db: jsonEncode({
            'palabras': <String, dynamic>{},
            'dias': <String, dynamic>{},
            'cuentos': {
              for (final id in allStories.take(23))
                id: {'n': 1, 'primera': kNow},
            },
            'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
            'minutos': 0,
            'v': 1,
          }),
        );
        await lab.openLevel();
        await lab.start();
        await lab.driveLevel((s, k) => false);

        final res = lab.lv.result!;
        expect(res.keptPrevious, isTrue);
        expect(res.frontier, 0);
        expect(res.savedFrontier, 23);
        expect(res.startPlace?.name, 'La cocina');

        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(find.text(ReviewStrings.levelCurrentPlaceLabel), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
        expect(find.text(ReviewStrings.levelStart), findsNothing);
        expect(find.text('La casa'), findsNothing);
        for (final id in allStories.take(23)) {
          expect(lab.store.played(id), isTrue);
        }
        expect(presumeCalls(lab.store), 0);
      },
    );

    testWidgets(
      'retake after all 35 stories done keeps Completed through La cocina and historias 35',
      (t) async {
        final lab = await playScenario(t, (s, k) => true);
        expect(lab.lv.result!.frontier, 35);
        expect(lab.lv.result!.allStoriesDone, isTrue);
        expect(lab.store.levelResult?['historias'], 35);

        await retakeOnLab(lab, t, (s, k) => false);
        final res = lab.lv.result!;
        expect(res.keptPrevious, isTrue);
        expect(res.frontier, 0);
        expect(res.savedFrontier, 35);
        expect(res.allStoriesDone, isTrue);
        expect(res.startPlace?.name, 'La cocina');

        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(
          find.text(ReviewStrings.levelCompletedThroughLabel),
          findsOneWidget,
        );
        expect(find.text('La cocina'), findsOneWidget);
        expect(lab.store.levelResult?['historias'], 35);
        expect(presumeCalls(lab.store), 1);
      },
    );

    testWidgets(
      'equal retake (11 after 11) updates placement and calls presume again',
      (t) async {
        final lab = await playScenario(t, (s, k) => s <= 11);
        expect(lab.lv.result!.frontier, 11);
        expect(lab.lv.result!.startPlace?.name, 'El parque');
        expect(lab.store.levelResult?['historias'], 11);
        expect(presumeCalls(lab.store), 1);

        await retakeOnLab(lab, t, (s, k) => s <= 11);
        final res = lab.lv.result!;
        expect(res.keptPrevious, isFalse);
        expect(res.frontier, 11);
        expect(res.savedFrontier, 11);
        expect(res.startPlace?.name, 'El parque');

        expect(find.text(ReviewStrings.levelDoneTitle), findsOneWidget);
        expect(
          find.text(ReviewStrings.levelStoriesUnderstood(11)),
          findsOneWidget,
        );
        expect(find.text(ReviewStrings.levelRetakeKept), findsNothing);
        expect(find.text(ReviewStrings.levelStartPlaceLabel), findsOneWidget);
        expect(find.text('El parque'), findsOneWidget);
        expect(lab.store.levelResult?['historias'], 11);
        expect(presumeCalls(lab.store), 2);
      },
    );

    testWidgets(
      'stored historias larger than course story count (50 > 35) keeps Completed through La cocina and historias 50',
      (t) async {
        setPhone(t, 412, 915, 2.625);
        final lab = Lab(
          t,
          db: jsonEncode({
            'palabras': <String, dynamic>{},
            'dias': <String, dynamic>{},
            'cuentos': <String, dynamic>{},
            'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
            'minutos': 0,
            'v': 1,
            'nivel': {
              't': kNow,
              'log': <Object?>[],
              'historias': 50,
              'cefr': 'A1',
            },
          }),
        );
        await lab.openLevel();
        await lab.start();
        await lab.driveLevel((s, k) => false);

        final res = lab.lv.result!;
        expect(res.keptPrevious, isTrue);
        expect(res.frontier, 0);
        expect(res.savedFrontier, 50);
        expect(res.allStoriesDone, isTrue);
        expect(res.startPlace?.name, 'La cocina');

        expect(find.text(ReviewStrings.levelDoneTitle), findsOneWidget);
        expect(find.text(ReviewStrings.levelRetakeKept), findsOneWidget);
        expect(find.text(ReviewStrings.levelScore(0, 3)), findsOneWidget);
        expect(
          find.text(ReviewStrings.levelCompletedThroughLabel),
          findsOneWidget,
        );
        expect(find.text('La cocina'), findsOneWidget);
        expect(lab.store.levelResult?['historias'], 50);
        expect(presumeCalls(lab.store), 0);
      },
    );

    final retakeViewports = <({String name, double w, double h, double dpr})>[
      (name: 'portrait 390x844', w: 390, h: 844, dpr: 3),
      (name: 'landscape 844x390', w: 844, h: 390, dpr: 2),
    ];

    for (final vp in retakeViewports) {
      testWidgets(
        'retake-kept end screen responsive layout on ${vp.name} keeps card in bounds without overlapping To the map',
        (t) async {
          setPhone(t, vp.w, vp.h, vp.dpr);
          final lab = Lab(
            t,
            db: jsonEncode({
              'palabras': <String, dynamic>{},
              'dias': <String, dynamic>{},
              'cuentos': <String, dynamic>{},
              'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 0, 'habla': 1},
              'minutos': 0,
              'v': 1,
              'nivel': {'t': kNow, 'log': <Object?>[], 'historias': 23},
            }),
          );
          await lab.openLevel();
          await lab.start();
          await lab.driveLevel((s, k) => false);
          expect(t.takeException(), isNull);
          expect(lab.lv.result!.keptPrevious, isTrue);

          final cardFinder = find.byKey(const Key('level-check-result-card'));
          final buttonFinder = find.byKey(const Key('level-check-end-action'));
          expect(cardFinder, findsOneWidget);
          expect(buttonFinder, findsOneWidget);

          final cardRect = t.getRect(cardFinder);
          final buttonRect = t.getRect(buttonFinder);

          expect(cardRect.left, greaterThanOrEqualTo(0));
          expect(cardRect.top, greaterThanOrEqualTo(0));
          expect(cardRect.right, lessThanOrEqualTo(vp.w));
          expect(cardRect.bottom, lessThanOrEqualTo(vp.h));
          expect(
            cardRect.overlaps(buttonRect),
            isFalse,
            reason:
                '${vp.name}: card $cardRect overlaps To the map $buttonRect',
          );
        },
      );
    }
  });
}

class _ArabicLevelCourse implements CourseCatalog, LanguageCatalog {
  _ArabicLevelCourse(this._base) : _levelItems = _validItems(_base);

  static List<LevelItem> _validItems(FakeCourseCatalog base) {
    final valid = [
      for (final q in base.levelItems)
        if (q.pictures.every((p) => base.pairs.any((x) => x.word == p[0]))) q,
    ];
    if (valid.isNotEmpty) return valid;
    final ps = base.pairs;
    return [
      for (var i = 0; i < 2; i++)
        LevelItem(
          word: ps[i].word,
          step: i + 1,
          pictures: [
            for (var k = 0; k < 4; k++)
              [ps[(i + k) % ps.length].word, ps[(i + k) % ps.length].yes],
          ],
        ),
    ];
  }

  final FakeCourseCatalog _base;
  final List<LevelItem> _levelItems;

  @override
  Language get language => _base.language;
  @override
  Future<void> load() => _base.load();
  @override
  List<Place> get places => _base.places;
  @override
  StoryMeta? meta(String id) => _base.meta(id);
  @override
  Future<Map<String, dynamic>> story(String id) => _base.story(id);
  @override
  Future<Book?> book(String id) => _base.book(id);
  @override
  List<ReviewPair> get pairs => _base.pairs;
  @override
  ReviewPair? pairFor(String word) => _base.pairFor(word);
  @override
  List<LevelItem> get levelItems => _levelItems;
  @override
  CallBrief? callFor(String placeId) => _base.callFor(placeId);
  @override
  ClipInfo? clip(String id) => _base.clip(id);
  @override
  String fixedClip(String role) => _base.fixedClip(role);
  @override
  List<String> get goodbyeWords => _base.goodbyeWords;
  @override
  Future<List<HeardLine>> linesWith(
    String word,
    Iterable<String> storyIds, {
    int max = 5,
  }) => _base.linesWith(word, storyIds, max: max);
}
