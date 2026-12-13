// Preserved behaviours of Yo (app.html:465-480) on the Noche Me screen (N4.7):
//
//   Y1  every reference seed renders the right numbers, switches, pills, and notaHabla
//   Y2  edge-case stored values (minutes rounded, unusual min pill, switches, level check help line)
//   Y3  each control writes what the old handler writes, and ticks where the old one ticks
//   Y4  the page draws again whenever the store saves, and place progress follows stories played
//   Y5  notaHabla: once a day, stays while open, never when the recogniser is available
//   Y6  "How Coquí works" opens the welcome sheet, ordinary, scrim covers the tab bar
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_profile/src/js.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/yo_screen.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart';
import 'support/harness.dart';

Map<String, dynamic> m(Object? o) => (o as Map).cast<String, dynamic>();
List<String> strings(Object? o) => (o as List).cast<String>();
List<({String text, bool on})> yoMinutePills(Object? j) => [
  for (final p in oldPills(j)) (text: '${p.text} min', on: p.on),
];
List<bool> hablaOnlySwitch(Object? j) => [(j as List)[1] as bool];

void main() {
  // ---- Y1: every reference seed ----
  group('Y1 reference seeds render accurately with and without recogniser', () {
    final yo = m(oldExpected['yo']);
    for (final seed in yo.keys) {
      for (final mic in [true, false]) {
        testWidgets('${mic ? 'with' : 'without'} the recogniser, "$seed"', (
          tester,
        ) async {
          final f = fixture(seed: seed, mic: mic);
          await pumpYo(tester, f);
          final want = m(m(yo[seed])[mic ? 'mic' : 'nomic']);

          expect(pillsOf(tester), yoMinutePills(want['pills']));
          expect(
            switchesOf(tester),
            mic ? hablaOnlySwitch(want['switches']) : [false],
          );
          final row = tester.widget<NocheSwitchRow>(
            find.byKey(const Key('yo-habla')),
          );
          expect(row.onChanged != null, mic);
          expect(find.byKey(const Key('yo-todo')), findsNothing);
          expect(find.text('Open every place'), findsNothing);
          expect(
            find.text(yoSpeechNote),
            want['note'] as bool ? findsOneWidget : findsNothing,
          );
          expect(
            tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
            '${jsRound(f.progress.minutes)}',
          );
          final streak = f.progress.streak;
          expect(
            find.byKey(const Key('me-streak')),
            streak > 0 ? findsOneWidget : findsNothing,
          );
        });
      }
    }

    testWidgets(
      'everything built so far played: current place stays place 1 of 10 (La casa)',
      (tester) async {
        final f = fixture(seed: 'todo');
        await pumpYo(tester, f);
        expect(find.text('A1 · place 1 of 10'), findsOneWidget);
        expect(find.text('La casa'), findsOneWidget);
      },
    );
  });

  // ---- Y2: other stored values ----
  group(
    'Y2 other stored values (minutes rounding, pills, switches, level check)',
    () {
      for (final v in (oldExpected['yoVariants'] as List).map(m)) {
        final label = v['label'] as String;
        testWidgets(label, (tester) async {
          final f = fixture(json: v['stored'] as String);
          await pumpYo(tester, f);
          final want = m(v['facts']);

          expect(pillsOf(tester), yoMinutePills(want['pills']));
          expect(switchesOf(tester), hablaOnlySwitch(want['switches']));
          expect(find.byKey(const Key('yo-todo')), findsNothing);
          expect(find.text('Open every place'), findsNothing);
          expect(
            tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
            '${jsRound(f.progress.minutes)}',
          );
          if (label.startsWith('nivel historias ')) {
            expect(
              find.text('$yoLevelCheckHelp ${meLevelCheckDoneSuffix('A1')}'),
              findsOneWidget,
            );
          } else {
            expect(
              find.text('$yoLevelCheckHelp $yoLevelCheckNotDone'),
              findsOneWidget,
            );
          }
          expect(find.textContaining('undefined'), findsNothing);
          expect(find.textContaining('3 minutes'), findsNothing);
          expect(find.textContaining('four pictures'), findsNothing);
          expect(find.textContaining('stories skipped'), findsNothing);
        });
      }

      testWidgets(
        'stored CEFR without placement check renders not-done help without Level:, Done:, or undefined',
        (tester) async {
          final f = fixture(
            json: jsonEncode({
              'nivel': {'cefr': 'A1'},
            }),
          );
          await pumpYo(tester, f);

          expect(
            find.text('$yoLevelCheckHelp $yoLevelCheckNotDone'),
            findsOneWidget,
          );
          expect(find.textContaining('Level:'), findsNothing);
          expect(find.textContaining('Done:'), findsNothing);
          expect(find.textContaining('undefined'), findsNothing);
        },
      );

      testWidgets(
        'stage exam passed without placement check renders not-done help and A2 level',
        (tester) async {
          final f = fixture(
            json: jsonEncode({
              'nivel': {'cefr': 'A2', 'a1Done': 1795104000000},
            }),
          );
          await pumpYo(tester, f);

          expect(
            find.text('$yoLevelCheckHelp $yoLevelCheckNotDone'),
            findsOneWidget,
          );
          expect(find.text('A2 · place 1 of 10'), findsOneWidget);
          expect(find.textContaining('Level:'), findsNothing);
          expect(find.textContaining('Done:'), findsNothing);
        },
      );

      testWidgets(
        'legacy placement check with historias renders CEFR level and never stories skipped',
        (tester) async {
          for (final cefr in ['A1', 'A2']) {
            final f = fixture(
              json: jsonEncode({
                'nivel': {
                  't': 1795104000000,
                  'log': <Object?>[],
                  'historias': 3,
                  'cefr': cefr,
                },
              }),
            );
            await pumpYo(tester, f);

            expect(
              find.text('$yoLevelCheckHelp Level: $cefr.'),
              findsOneWidget,
            );
            expect(find.textContaining('stories skipped'), findsNothing);
          }
        },
      );

      testWidgets(
        '4-skill level check in progress with 0 completed skills renders In progress.',
        (tester) async {
          final f = fixture(seed: 'vacio');
          f.progress.saveSkillCheckInProgress(
            SkillCheckInProgress(
              skill: CheckSkill.reading,
              testId: 'siele-reading-1',
              taskIndex: 1,
              startedAtMs: referenceNowMs,
              updatedAtMs: referenceNowMs,
            ),
          );
          await pumpYo(tester, f);

          expect(
            find.text('$yoLevelCheckHelp $yoLevelCheckInProgress'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'partial 4-skill check renders X of 4 skills done. and overrides legacy historias',
        (tester) async {
          final f = fixture(
            json: jsonEncode({
              'nivel': {
                't': 1795104000000,
                'log': <Object?>[],
                'historias': 3,
                'cefr': 'A1',
              },
            }),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.reading,
              points: 120,
              level: CheckLevel.b1,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.listening,
              points: 70,
              level: CheckLevel.a2,
              completedAtMs: referenceNowMs,
            ),
          );
          await pumpYo(tester, f);

          expect(
            find.text('$yoLevelCheckHelp 2 of 4 skills done.'),
            findsOneWidget,
          );
          expect(find.textContaining('Level:'), findsNothing);
        },
      );

      testWidgets(
        'completing all 4 skills live-updates YoScreen to the placed CEFR level and language card level',
        (tester) async {
          final f = fixture(seed: 'vacio');
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.reading,
              points: 120,
              level: CheckLevel.b1,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.listening,
              points: 70,
              level: CheckLevel.a2,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.writing,
              points: 40,
              level: CheckLevel.a1,
              completedAtMs: referenceNowMs,
            ),
          );
          await pumpYo(tester, f);

          expect(
            find.text('$yoLevelCheckHelp 3 of 4 skills done.'),
            findsOneWidget,
          );
          expect(find.text('A1 · place 1 of 10'), findsOneWidget);

          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.speaking,
              points: 45,
              level: CheckLevel.a1,
              completedAtMs: referenceNowMs,
            ),
          );
          await settle(tester);

          expect(find.text('$yoLevelCheckHelp Level: A2.'), findsOneWidget);
          expect(find.text('A2 · place 1 of 10'), findsOneWidget);
        },
      );

      testWidgets('all 4 skills below A1 renders Level: A1.', (tester) async {
        final f = fixture(seed: 'vacio');
        for (final skill in CheckSkill.values) {
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: skill,
              points: 10,
              level: CheckLevel.belowA1,
              completedAtMs: referenceNowMs,
            ),
          );
        }
        await pumpYo(tester, f);

        expect(find.text('$yoLevelCheckHelp Level: A1.'), findsOneWidget);
      });

      testWidgets(
        'higher existing CEFR (B1) never lowers when 4-skill placement is A2',
        (tester) async {
          final f = fixture(
            json: jsonEncode({
              'nivel': {'cefr': 'B1'},
            }),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.reading,
              points: 120,
              level: CheckLevel.b1,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.listening,
              points: 70,
              level: CheckLevel.a2,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.writing,
              points: 40,
              level: CheckLevel.a1,
              completedAtMs: referenceNowMs,
            ),
          );
          f.progress.saveSkillCheckResult(
            SkillCheckResult(
              skill: CheckSkill.speaking,
              points: 45,
              level: CheckLevel.a1,
              completedAtMs: referenceNowMs,
            ),
          );
          await pumpYo(tester, f);

          expect(find.text('$yoLevelCheckHelp Level: B1.'), findsOneWidget);
          expect(find.text('B1 · place 1 of 10'), findsOneWidget);
        },
      );
    },
  );

  // ---- Y3: the controls ----
  group('Y3 the controls write what the old handlers write', () {
    final handlers = (oldExpected['yoHandlers'] as List).map(m).toList();
    for (final h in handlers) {
      final onclick = h['onclick'] as String;
      if (onclick.startsWith('AJ().todo')) continue;
      final label =
          '${h['onclick']}   on ${jsonEncode(h['patch'])} (${h['seed']})';
      testWidgets(label, (tester) async {
        final f = fixture(json: h['stored'] as String);
        await pumpYo(tester, f);
        final Finder control;
        if (onclick.startsWith('AJ().min=')) {
          control = find.descendant(
            of: find.byKey(const Key('yo-minutes-segmented')),
            matching: find.text('${h['button']} min'),
          );
        } else if (onclick.startsWith('AJ().habla')) {
          control = find.byKey(const Key('yo-habla'));
        } else if (onclick.contains('nivel.html')) {
          control = find.byKey(const Key('yo-level-check'));
        } else {
          expect(onclick, 'bienvenida(0)');
          control = find.byKey(const Key('yo-how-it-works'));
        }
        final before = settingsOf(f.progress);
        expect(
          before,
          m(h['before']),
          reason: 'the stored settings are the old page\'s',
        );
        await tester.tap(control);
        await settle(tester);
        final after = m(h['after']);
        expect(settingsOf(f.progress), after);
        expect(
          f.haptics.ticks,
          h['ticks'],
          reason: 'tick() as the old handler',
        );
        expect(
          f.nav.routes,
          h['href'] == 'nivel.html' ? [const LevelCheckRoute()] : isEmpty,
        );
        if (onclick.startsWith('AJ().')) {
          expect(
            pillsOf(tester).indexWhere((p) => p.on),
            _pillOn(after['min']),
          );
          expect(switchesOf(tester), [after['habla'] != 0]);
        }
        if (onclick == 'bienvenida(0)') {
          final w = m(h['welcome']);
          expect(textsOf(tester, find.byType(NocheSheet)), [
            welcomeTitle,
            welcomeP1,
            welcomeP2,
            welcomeP3,
            welcomeP4,
            welcomeLevelCheck,
            levelCheckText,
            welcomeNext,
          ]);
          expect(dotOf(tester), w['dot']);
          expect(sheetOpen(tester), isTrue);
        }
      });
    }

    testWidgets(
      'Open every place is absent and Speak in stories toggles both ways: habla 1, 0, 1',
      (tester) async {
        final f = fixture(seed: 'vacio');
        await pumpYo(tester, f);
        expect(find.byKey(const Key('yo-todo')), findsNothing);
        expect(find.text('Open every place'), findsNothing);
        final habla = <Object?>[];
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byKey(const Key('yo-habla')));
          await settle(tester);
          habla.add(f.progress.setting('habla'));
        }
        expect(habla, [0, 1]);
        expect(f.haptics.ticks, 2);
      },
    );
  });

  // ---- Y4: drawing again, and where he is ----
  group('Y4 redraws on progress.changes; place progress follows stories', () {
    testWidgets('the numbers follow the store', (tester) async {
      final f = fixture(seed: 'curso');
      final good = f.progress.words.where((w) => w.ear.etapa >= 4).length;
      await pumpYo(tester, f);
      expect(
        tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
        '109',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('me-skill-listening')),
          matching: find.text('$good of 78 good'),
        ),
        findsOneWidget,
      );
      f.progress.addMinutes(3);
      f.progress.heard('una palabra nueva');
      await settle(tester);
      expect(
        tester.widget<Text>(find.byKey(const Key('me-total-minutes'))).data,
        '112',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('me-skill-listening')),
          matching: find.text('$good of 79 good'),
        ),
        findsOneWidget,
      );
      expect(find.text('minutes studied'), findsOneWidget);
    });

    testWidgets('place 1 until its eleven stories are played, then place 2', (
      tester,
    ) async {
      final f = fixture(seed: 'vacio');
      await pumpYo(tester, f);
      expect(find.text('A1 · place 1 of 10'), findsOneWidget);
      expect(find.text('La casa'), findsOneWidget);
      final first = f.services.course.places.first.stories;
      for (final id in first.take(first.length - 1)) {
        f.progress.storyFinished(StoryResult(id: id));
      }
      await settle(tester);
      expect(find.text('A1 · place 1 of 10'), findsOneWidget);
      expect(find.text('La casa'), findsOneWidget);
      f.progress.storyFinished(StoryResult(id: first.last));
      await settle(tester);
      expect(find.text('A1 · place 2 of 10'), findsOneWidget);
      expect(find.text('El parque'), findsOneWidget);
    });

    testWidgets('a place with no stories is skipped: place 4 is never "here"', (
      tester,
    ) async {
      final f = fixture(seed: 'todo');
      await pumpYo(tester, f);
      expect(find.textContaining('place 4'), findsNothing);
    });
  });

  // ---- Y5: notaHabla ----
  group('Y5 the note that speaking is not available', () {
    for (final run in (oldExpected['note'] as List).map(m)) {
      testWidgets('${run['name']}', (tester) async {
        final f0 = fixture(seed: 'vacio');
        var f = f0;
        for (final st in (run['steps'] as List).map(m)) {
          f0.clock.now = referenceNowMs + (st['day'] as int) * 86400000;
          if (st['reload'] == true) {
            f = f0.reload(mic: st['mic'] as bool);
            await pumpYo(tester, f);
          } else {
            f.progress.setSetting('min', f.progress.setting('min')!);
            await settle(tester);
          }
          expect(
            find.text(yoSpeechNote),
            st['note'] as bool ? findsOneWidget : findsNothing,
            reason: '${st['day']} ${st['reload']}',
          );
          expect(f.progress.setting('notaHabla'), st['notaHabla']);
          if (!f.speech.isAvailable) {
            final row = tester.widget<NocheSwitchRow>(
              find.byKey(const Key('yo-habla')),
            );
            expect(row.value, isFalse);
            expect(row.onChanged, isNull);
            if (st['note'] == false) expect(row.subtitle, yoSpeechUnavailable);
          }
        }
      });
    }

    testWidgets(
      'unavailable speech leaves the saved preference intact until it returns',
      (tester) async {
        final f = fixture(seed: 'vacio', mic: false);
        final control = find.byKey(const Key('yo-habla'));
        await pumpYo(tester, f);
        expect(f.progress.setting('habla'), 1);
        expect(find.text(yoSpeechNote), findsOneWidget);
        expect(switchesOf(tester), [false]);
        expect(tester.widget<NocheSwitchRow>(control).onChanged, isNull);
        await tester.tap(control);
        await settle(tester);
        expect(f.progress.setting('habla'), 1);
        expect(f.haptics.ticks, 0);

        f.speech.isAvailable = true;
        f.progress.setSetting('min', 60);
        await settle(tester);
        expect(find.text(yoSpeechNote), findsNothing);
        expect(switchesOf(tester), [true]);
        expect(tester.widget<NocheSwitchRow>(control).onChanged, isNotNull);
      },
    );

    testWidgets('the note sits between the Speak switch and the Level check', (
      tester,
    ) async {
      final f = fixture(seed: 'curso', mic: false);
      await pumpYo(tester, f);
      final t = yoTexts(tester);
      final i = t.indexOf(yoSpeechNote);
      expect(i, greaterThan(0));
      expect(t[i - 1], startsWith("Some of the coquí's lines"));
      expect(t[i + 1], 'Level check');
    });
  });

  testWidgets(
    'returning to Yo preserves scroll and refreshes speech availability',
    (tester) async {
      final f = fixture(seed: 'curso');
      Future<void> showTab(String tab) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: NocheFollowDeck<String>(
              current: tab,
              fit: StackFit.expand,
              children: {
                NocheTabs.me: YoScreen(services: f.services),
                NocheTabs.words: const SizedBox.expand(),
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showTab(NocheTabs.me);
      final header = find.byKey(const Key('yo-how-it-works'));
      final top = tester.getTopLeft(header).dy;
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      final scrolled = tester.getTopLeft(header).dy;
      expect(scrolled, lessThan(top));
      expect(switchesOf(tester), [true]);

      await showTab(NocheTabs.words);
      f.speech.isAvailable = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      await showTab(NocheTabs.me);
      expect(tester.getTopLeft(header).dy, scrolled);
      expect(switchesOf(tester), [false]);
      expect(find.text(yoSpeechNote), findsOneWidget);
    },
    variant: TargetPlatformVariant.desktop(),
  );

  // ---- Y6: How Coquí works ----
  group('Y6 "How Coquí works" (opens the Noche welcome sheet)', () {
    testWidgets(
      'opens the welcome at step 1, as an ordinary sheet with its X',
      (tester) async {
        final f = fixture(seed: 'vacio');
        await pumpYo(tester, f);
        expect(sheetOpen(tester), isFalse);
        await tester.tap(find.byKey(const Key('yo-how-it-works')));
        await settle(tester);
        expect(sheetOpen(tester), isTrue);
        expect(
          tester.widget<NocheSheet>(find.byType(NocheSheet)).onClose,
          isNotNull,
        );
        expect(find.text(welcomeTitle), findsOneWidget);
        expect(
          find.bySemanticsLabel(NocheA11y.label(NocheA11y.closeSheet)),
          findsOneWidget,
        );
        expect(dotOf(tester), 0);
      },
    );

    testWidgets('the X closes it, and it opens again at step 1', (
      tester,
    ) async {
      final f = fixture(seed: 'vacio');
      await pumpYo(tester, f);
      await tester.tap(find.byKey(const Key('yo-how-it-works')));
      await settle(tester);
      await tapText(tester, welcomeNext);
      expect(dotOf(tester), 1);
      await tester.tap(
        find.bySemanticsLabel(NocheA11y.label(NocheA11y.closeSheet)),
      );
      await settle(tester);
      expect(sheetOpen(tester), isFalse);
      await tester.tap(find.byKey(const Key('yo-how-it-works')));
      await settle(tester);
      expect(dotOf(tester), 0);
    });

    testWidgets('a tap on the page above it closes it', (tester) async {
      final f = fixture(seed: 'vacio');
      await pumpYo(tester, f, how: 0);
      expect(sheetOpen(tester), isTrue);
      await tester.tapAt(const Offset(200, 20));
      await settle(tester);
      expect(sheetOpen(tester), isFalse);
    });

    testWidgets(
      'its scrim covers the tab bar: a tap on a tab only closes it; About does the same',
      (tester) async {
        for (final about in [false, true]) {
          final f = fixture(seed: 'curso');
          phone(tester);
          final taps = <String>[];
          final lang = f.services.course.language;
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              theme: coquiTheme(),
              home: Scaffold(
                backgroundColor: NocheColors.ground,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    YoScreen(
                      services: f.services,
                      howItWorksStep: about ? null : 0,
                      aboutOpen: about,
                    ),
                    Align(
                      alignment: AlignmentDirectional.bottomCenter,
                      child: NocheTabBar(
                        selectedId: NocheTabs.me,
                        tabNames: lang.tabNames,
                        script: lang.script,
                        languageCode: lang.code,
                        onTap: taps.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await settle(tester);
          expect(sheetOpen(tester), isTrue, reason: 'about: $about');
          final bar = tester.getRect(find.byType(NocheTabBar));
          await tester.tapAt(Offset(bar.center.dx - 120, bar.center.dy));
          await settle(tester);
          expect(taps, isEmpty);
          // NocheSheet extends to the bottom over the tab bar; tapping the scrim above it closes it.
          await tester.tapAt(const Offset(200, 20));
          await settle(tester);
          expect(sheetOpen(tester), isFalse);
          await tester.tapAt(Offset(bar.center.dx - 120, bar.center.dy));
          await tester.pump();
          expect(taps, hasLength(1));
        }
      },
    );

    testWidgets('it does not write anything, and it does not tick', (
      tester,
    ) async {
      final f = fixture(seed: 'curso');
      await pumpYo(tester, f);
      final saves = f.progress.saves;
      await tester.tap(find.byKey(const Key('yo-how-it-works')));
      await settle(tester);
      expect(f.progress.saves, saves);
      expect(f.haptics.ticks, 0);
    });
  });
}

int _pillOn(Object? min) =>
    min is num ? const [15, 30, 60, 120].indexOf(min.toInt()) : -1;
