import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/level_check.dart';
import 'package:feature_review/src/ui/block_layout.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/fixture_catalog.dart';
import 'support/lab.dart';
import 'support/recording_store.dart';

void main() {
  Future<Lab> openAt(
    WidgetTester t, {
    required double width,
    required double height,
    required double dpr,
  }) async {
    setPhone(t, width, height, dpr);
    final lab = Lab(t, db: dbJson([]));
    await lab.openLevel();
    await lab.start();
    await lab.until(() => lab.lv.ready);
    return lab;
  }

  List<Rect> choiceRects(WidgetTester t) {
    final finder = find.byType(LocalNochePictureChoice);
    expect(finder, findsNWidgets(4));
    return [for (var i = 0; i < 4; i++) t.getRect(finder.at(i))];
  }

  void expectNonOverlappingInside(
    List<Rect> rects, {
    required double minTop,
    required double maxBottom,
    required double minLeft,
    required double maxRight,
  }) {
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      expect(r.top, greaterThanOrEqualTo(minTop - 0.5));
      expect(r.bottom, lessThanOrEqualTo(maxBottom + 0.5));
      expect(r.left, greaterThanOrEqualTo(minLeft - 0.5));
      expect(r.right, lessThanOrEqualTo(maxRight + 0.5));
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse);
      }
    }
  }

  void expectIntegerScaledInnerBoxes(WidgetTester t, double dpr) {
    final choices = find.byType(LocalNochePictureChoice);
    expect(choices, findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      final fitted = find.descendant(
        of: choices.at(i),
        matching: find.byType(FittedBox),
      );
      expect(fitted, findsAtLeastNWidgets(1));
      final outerFitted = fitted.first;
      expect(t.widget<FittedBox>(outerFitted).fit, BoxFit.contain);
      final innerBox = find.descendant(
        of: outerFitted,
        matching: find.byType(SizedBox),
      );
      expect(innerBox, findsAtLeastNWidgets(1));
      final box = t.widget<SizedBox>(innerBox.first);
      final innerW = box.width!;
      final innerH = box.height!;
      final multW = innerW * dpr / levelCellWidth;
      final multH = innerH * dpr / levelCellHeight;
      expect(multW, greaterThanOrEqualTo(1.0));
      expect((multW - multW.round()).abs(), lessThan(1e-6));
      expect(multH, greaterThanOrEqualTo(1.0));
      expect((multH - multH.round()).abs(), lessThan(1e-6));
      expect(multW.round(), multH.round());
    }
  }

  group('level check picture layout', () {
    for (final dpr in [1.0, 2.625]) {
      testWidgets(
        'phone 412x915 @${dpr}x fills 380px width with crisp 2x2 cells and zero errors',
        (t) async {
          final lab = await openAt(t, width: 412, height: 915, dpr: dpr);
          final rects = choiceRects(t);
          expectNonOverlappingInside(
            rects,
            minTop: 56,
            maxBottom: 915,
            minLeft: 0,
            maxRight: 412,
          );

          final expectedW = (380.0 - levelGridGap) / 2;
          final expectedH = expectedW * BlockSpec.level.ph / BlockSpec.level.pw;
          for (final r in rects) {
            expect(r.width, closeTo(expectedW, 0.5));
            expect(r.height, closeTo(expectedH, 0.5));
          }
          // 2x2 grid total width equals 380.0 px.
          final gridLeft = rects
              .map((r) => r.left)
              .reduce((a, b) => a < b ? a : b);
          final gridRight = rects
              .map((r) => r.right)
              .reduce((a, b) => a > b ? a : b);
          expect(gridRight - gridLeft, closeTo(380.0, 0.5));

          for (final c in lab.choices) {
            expect(c.inside, isTrue);
          }
          expectIntegerScaledInnerBoxes(t, dpr);

          await lab.touchPicture(1);
          await lab.advance(100);
          expect(lab.choices[1].ring, ChoiceRing.selected);
          expect(t.takeException(), isNull);
        },
      );
    }

    for (final dpr in [1.0, 2.0]) {
      testWidgets(
        'laptop 1280x800 @${dpr}x fills 608px height with crisp 2x2 cells and zero errors',
        (t) async {
          await openAt(t, width: 1280, height: 800, dpr: dpr);
          final rects = choiceRects(t);
          expectNonOverlappingInside(
            rects,
            minTop: 56,
            maxBottom: 800 - 112 + 12,
            minLeft: 0,
            maxRight: 1280,
          );

          final expectedH = (608.0 - levelGridGap) / 2;
          final expectedW = expectedH * BlockSpec.level.pw / BlockSpec.level.ph;
          for (final r in rects) {
            expect(r.height, closeTo(expectedH, 0.5));
            expect(r.width, closeTo(expectedW, 0.5));
          }
          final gridTop = rects
              .map((r) => r.top)
              .reduce((a, b) => a < b ? a : b);
          final gridBottom = rects
              .map((r) => r.bottom)
              .reduce((a, b) => a > b ? a : b);
          expect(gridBottom - gridTop, closeTo(608.0, 0.5));

          expectIntegerScaledInnerBoxes(t, dpr);
          expect(t.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'landscape phone 844x390 @2.0x lays out 4 non-overlapping cells inside bounds with zero errors',
      (t) async {
        await openAt(t, width: 844, height: 390, dpr: 2.0);
        final rects = choiceRects(t);
        expectNonOverlappingInside(
          rects,
          minTop: 0,
          maxBottom: 390,
          minLeft: 0,
          maxRight: 844,
        );
        expectIntegerScaledInnerBoxes(t, 2.0);
        expect(t.takeException(), isNull);
      },
    );
  });

  group('level check distinct pictures', () {
    LevelCheckSession newSession(CourseCatalog catalog) {
      final vt = VirtualTime();
      return LevelCheckSession(
        rng: FakeRng(1),
        clock: vt,
        course: catalog,
        progress: RecordingStore(vt, clock: FakeClock(kNow)),
        clips: ScriptedClips(vt),
        wait: vt.wait,
      );
    }

    test('all 52 items in FixtureCatalog have 4 distinct pictures', () {
      final session = newSession(course);
      final byWord = {for (final p in course.pairs) p.word: p};
      expect(course.levelItems.length, 52);

      for (var place = 0; place < course.levelItems.length; place++) {
        final panels = session.panelsForItem(place);
        expect(panels.length, 4, reason: 'place $place');
        expect(panels[0].right, isTrue, reason: 'place $place');
        expect(panels.where((p) => p.right).length, 1, reason: 'place $place');

        final words = <String>[];
        for (final p in panels) {
          final name = p.ref.name!;
          expect(name, startsWith('nivel.'));
          final parts = name.split('.');
          final itemWord = parts[1];
          final picIndex = int.parse(parts[2]);
          final srcItem = course.levelItems.firstWhere(
            (q) => q.word == itemWord,
          );
          expect(p.ref, PictureRef.ofLevel(srcItem, picIndex, pairs: byWord));
          words.add(srcItem.pictures[picIndex][0] as String);
        }

        for (var i = 0; i < panels.length; i++) {
          for (var j = i + 1; j < panels.length; j++) {
            expect(
              levelPicturesTooClose(
                wordA: words[i],
                refA: panels[i].ref,
                wordB: words[j],
                refB: panels[j].ref,
              ),
              isFalse,
              reason:
                  'place $place (${course.levelItems[place].word}) had too-close pair ${words[i]} and ${words[j]}',
            );
          }
        }
      }
    });

    test(
      'tester-reported questions exclude their same-word .no distractors',
      () {
        final session = newSession(course);
        for (final target in const [
          'leche',
          'come',
          'un poco',
          'mucho',
          'rojo',
          'silla',
        ]) {
          final place = course.levelItems.indexWhere((q) => q.word == target);
          expect(place, isNonNegative, reason: target);
          final panels = session.panelsForItem(place);
          final distractorWords = <String>[];
          for (var i = 1; i < panels.length; i++) {
            final parts = panels[i].ref.name!.split('.');
            final srcItem = course.levelItems.firstWhere(
              (q) => q.word == parts[1],
            );
            distractorWords.add(
              srcItem.pictures[int.parse(parts[2])][0] as String,
            );
          }
          expect(distractorWords, isNot(contains(target)), reason: target);
        }
      },
    );

    test('small synthetic catalog fallback still produces 4 panels without throwing', () {
      final tinyCourse = FixtureCatalog({
        'pairs': [
          {
            'scene': 'frente',
            'item': {
              'w': 'abuela',
              'say': 'clip_abuela',
              'si': {
                'set': {'pose': 'si'},
                'cam': [10, 10, 96, 106],
              },
              'no': {
                'set': {'pose': 'no'},
                'cam': [10, 10, 96, 106],
              },
            },
          },
        ],
        'places': const [],
        'levelItems': [
          {
            'w': 'abuela',
            's': 1,
            'p': [
              ['abuela', 'si'],
              ['abuela', 'no'],
              ['abuela', 'si'],
              ['abuela', 'no'],
            ],
          },
        ],
        'clips': {
          'clip_abuela': {'who': 'narrator', 'text': 'La abuela.'},
        },
        'fixed': const <String, Object?>{},
        'stories': const <String, Object?>{},
      });

      final session = newSession(tinyCourse);
      final panels = session.panelsForItem(0);
      expect(panels.length, 4);
      expect(panels[0].right, isTrue);
      expect(jsonEncode([for (final p in panels) p.ref.name]), isNotEmpty);
    });

    testWidgets(
      'end-to-end LevelCheckScreen with default distinctPictures shows 4 distinct panels, highlights touched choice, and records frontier',
      (t) async {
        final lab = await openAt(t, width: 412, height: 915, dpr: 2.625);
        expect(lab.lv.distinctPictures, isTrue);
        expect(lab.lv.options.all, isFalse);

        final askedIndices = <int>[];
        final askedWords = <String>[];

        while (lab.lv.screen != LessonScreen.end) {
          final currentIndex = lab.lv.index;
          final panels = lab.lv.panels!;
          expect(panels.length, 4);
          expect(panels.where((p) => p.right).length, 1);

          final panelWords = <String>[];
          for (final p in panels) {
            final parts = p.ref.name!.split('.');
            final srcItem = course.levelItems.firstWhere(
              (q) => q.word == parts[1],
            );
            panelWords.add(srcItem.pictures[int.parse(parts[2])][0] as String);
          }

          for (var i = 0; i < panels.length; i++) {
            for (var j = i + 1; j < panels.length; j++) {
              expect(
                levelPicturesTooClose(
                  wordA: panelWords[i],
                  refA: panels[i].ref,
                  wordB: panelWords[j],
                  refB: panels[j].ref,
                ),
                isFalse,
                reason:
                    'question $currentIndex (${panelWords[panels.indexWhere((p) => p.right)]}) had too-close pair ${panelWords[i]} and ${panelWords[j]}',
              );
            }
          }

          final rightIndex = panels.indexWhere((p) => p.right);
          final rightWord = panelWords[rightIndex];
          final itemIndex = course.levelItems.indexWhere(
            (q) => q.word == rightWord,
          );
          expect(itemIndex, isNonNegative);
          askedIndices.add(itemIndex);
          askedWords.add(rightWord);

          await lab.touchPicture(rightIndex);
          final choices = lab.choices;
          expect(choices.length, 4);
          for (var i = 0; i < choices.length; i++) {
            expect(
              choices[i].ring,
              i == rightIndex ? ChoiceRing.selected : ChoiceRing.none,
            );
          }

          await lab.until(
            () =>
                lab.lv.screen == LessonScreen.end ||
                (lab.lv.ready && lab.lv.index > currentIndex),
          );
        }

        expect(askedIndices, [
          0,
          4,
          8,
          12,
          16,
          20,
          24,
          28,
          32,
          36,
          40,
          44,
          48,
          51,
          50,
        ]);
        expect(askedWords, containsAll(const ['silla', 'tú']));
        expect(lab.lv.screen, LessonScreen.end);
        expect(lab.lv.answers.length, 15);
        for (var i = 0; i < askedIndices.length; i++) {
          final a = lab.lv.answers[i];
          final item = course.levelItems[askedIndices[i]];
          expect(a.i, askedIndices[i]);
          expect(a.word, item.word);
          expect(a.story, item.step);
          expect(a.ok, isTrue);
        }
        expect(lab.lv.result?.frontier, 35);
        expect(t.takeException(), isNull);
      },
    );
  });
}
