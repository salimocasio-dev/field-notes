// One test per behaviour of app.html's `bienvenida` and `listo` (lines 482 to 493, and the start at 498), with the old
// page's expected values from tool/old_expected.mjs, plus N4.8b Noche look/layout checks.
//
//   W1  each step's text, buttons, minutes pill and lit dot, the first time (modal) and from "How it works" (line 484-492)
//   W2  each control writes what the old one writes, and goes where the old one goes (line 486-490, 493)
//   W3  the first time it is a modal sheet; from Yo an ordinary one (line 491-492)
//   W4  it shows at the start while `bienvenida` is not set (line 498), and it never shows again once it is
//   W5  `WelcomeGate`: the app under it works while it is closed, and does not before
//   W6  N4.8b Noche look, touch targets >= 48x48, zero overflow at 390x844 and 412x915
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/welcome.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart';
import 'support/harness.dart';

Map<String, dynamic> m(Object? o) => (o as Map).cast<String, dynamic>();
List<String> strings(Object? o) => (o as List).cast<String>();

List<String> expectedWelcomeTexts({required int step, required bool seen}) => [
  if (step > 0) welcomeBack,
  ...switch (step) {
    0 => [
      welcomeTitle,
      welcomeP1,
      welcomeP2,
      welcomeP3,
      welcomeP4,
      if (seen) ...[welcomeLevelCheck, levelCheckText],
      welcomeNext,
    ],
    1 => [
      welcomeTimeTitle,
      welcomeTimeHelp,
      for (final m in minutePills) minutePillLabel(m),
      seen ? welcomeDone : welcomeNext,
    ],
    _ => [welcomeStartTitle, welcomeStartHelp, welcomeSome, welcomeNew],
  },
];

Finder _closeButton() =>
    find.bySemanticsLabel(NocheA11y.label(NocheA11y.closeSheet));

/// The welcome, as `bienvenida(k)` opens it: the gate the first time, "How it works" in Yo afterwards.
Future<void> pumpWelcome(
  WidgetTester tester,
  DevFixture f, {
  required bool seen,
  required int step,
}) => seen ? pumpYo(tester, f, how: step) : pumpGate(tester, f, step: step);

void main() {
  // ---- W1 ----
  group('W1 each step, as bienvenida(k) writes it (app.html:484-492)', () {
    for (final w in (oldExpected['welcome'] as List).map(m)) {
      final seen = w['seen'] == 1;
      final k = w['k'] as int;
      if (seen && k == 2) continue;
      testWidgets(
        'step ${k + 1}, ${seen ? 'from How it works' : 'the first time'}, minutes ${w['min']}',
        (tester) async {
          final f = fixture(json: w['stored'] as String);
          await pumpWelcome(tester, f, seen: seen, step: k);
          expect(
            textsOf(tester, find.byType(NocheSheet)),
            expectedWelcomeTexts(step: (w['k'] ?? w['dot']) as int, seen: seen),
          );
          if (k == 1) {
            expect(
              pillsOf(tester, find.byType(NocheSheet)),
              oldPills(w['pills']),
            );
          }
          expect(dotOf(tester), w['dot']);
          expect(
            tester.widget<WelcomePageDots>(find.byType(WelcomePageDots)).count,
            seen ? howItWorksSteps : welcomeSteps,
          );
          expect(
            find.byKey(const Key('welcome-back-button')),
            k > 0 ? findsOneWidget : findsNothing,
          );
          expect(
            tester.widget<NocheSheet>(find.byType(NocheSheet)).onClose == null,
            w['modal'],
          );
          expect(sheetOpen(tester), isTrue);
        },
      );
    }

    testWidgets('the Level check paragraph is only in "How it works"', (
      tester,
    ) async {
      final f = fixture(seed: 'vacio');
      await pumpYo(tester, f, how: 0);
      expect(
        find.text(welcomeLevelCheck),
        findsNWidgets(2),
      ); // the card in Yo, the heading in the sheet
      expect(find.text(levelCheckText), findsOneWidget);
      final g = fixture();
      await pumpGate(tester, g);
      expect(find.text(welcomeLevelCheck), findsNothing);
    });

    test(
      'welcome and daily-goal copy contain no legacy old-course phrases',
      () {
        const removedPhrases = [
          'stories',
          'picture',
          'map of',
          'english is only in the menus',
          "today's plan",
          'in yo',
          '3 minutes',
          'streak freeze',
          'open every place',
          'your plan',
          'course + calls',
          'four pictures',
          'touch only',
          'stories skipped',
          'covers the stories',
          'cold check',
        ];
        final allCopy = [
          welcomeTitle,
          welcomeP1,
          welcomeP2,
          welcomeP3,
          welcomeP4,
          levelCheckText,
          welcomeTimeTitle,
          welcomeTimeHelp,
          welcomeStartTitle,
          welcomeStartHelp,
          yoPlanSized,
          yoLevelCheckHelp,
          yoLevelCheckNotDone,
          yoLevelCheckInProgress,
          meLevelCheckPartialSuffix(2, 4),
          meLevelCheckDoneSuffix('A2'),
        ];
        for (final line in allCopy) {
          final lower = line.toLowerCase();
          for (final phrase in removedPhrases) {
            expect(lower, isNot(contains(phrase)));
          }
        }
      },
    );

    test('welcome and Me level-check copy describe the four-skill CEFR check without legacy phrasing', () {
      for (final line in [welcomeStartHelp, levelCheckText, yoLevelCheckHelp]) {
        final lower = line.toLowerCase();
        expect(lower, contains('four tests'));
        expect(lower, contains('reading'));
        expect(lower, contains('listening'));
        expect(lower, contains('writing'));
        expect(lower, contains('speaking'));
        expect(lower, contains('one at a time'));
        expect(lower, isNot(contains('3 minutes')));
        expect(lower, isNot(contains('four pictures')));
      }
    });

    testWidgets(
      'step 2 minutes choice renders min unit pills and Town daily-goal help',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 1);
        for (final m in minutePills) {
          final label = minutePillLabel(m);
          expect(label, endsWith(' min'));
          expect(find.text(label), findsOneWidget);
        }
        expect(find.text(welcomeTimeHelp), findsOneWidget);
        expect(find.textContaining("Today's plan"), findsNothing);
      },
    );
  });

  // ---- W2 ----
  group('W2 the controls (app.html:486-490, 493)', () {
    for (final h in (oldExpected['welcomeHandlers'] as List).map(m)) {
      final seen = h['seen'] == 1;
      final k = h['k'] as int;
      if (seen && (k >= 2 || (k == 1 && h['button'] == 'Next'))) continue;
      testWidgets(
        '${seen ? 'from How it works' : 'first time'}, step ${k + 1}: ${h['onclick']} (${h['button']})',
        (tester) async {
          final f = fixture(
            json:
                '{"palabras":{},"dias":{},"cuentos":{},"ajustes":{"min":30,"todo":0,"bienvenida":${seen ? 1 : 0},"habla":1},"minutos":0,"v":1}',
          );
          await pumpWelcome(tester, f, seen: seen, step: k);
          expect(settingsOf(f.progress), m(h['before']));
          await tester.tap(
            find.descendant(
              of: find.byType(NocheSheet),
              matching: find.text(h['button'] as String),
            ),
          );
          await settle(tester);
          expect(settingsOf(f.progress), m(h['after']));
          expect(
            f.haptics.ticks,
            h['ticks'],
            reason: 'the welcome never ticks',
          );
          expect(
            f.nav.routes,
            h['href'] == 'nivel.html' ? [const LevelCheckRoute()] : isEmpty,
          );
          final w = h['welcome'];
          if (w != null) {
            // bienvenida(n): the sheet shows the next step, or the same one with the pill changed
            final want = m(w);
            expect(
              textsOf(tester, find.byType(NocheSheet)),
              expectedWelcomeTexts(step: want['dot'] as int, seen: seen),
            );
            expect(dotOf(tester), want['dot']);
            if (want['pills'] != null && (want['pills'] as List).isNotEmpty) {
              expect(
                pillsOf(tester, find.byType(NocheSheet)),
                oldPills(want['pills']),
              );
            }
            expect(sheetOpen(tester), isTrue);
          } else {
            // listo() closes it (cierra); "I understand some Spanish" leaves for the level check
            expect(sheetOpen(tester), isFalse);
          }
        },
      );
    }

    testWidgets(
      'listo() itself: bienvenida is 1, the sheet is closed, nothing else is written',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 2);
        final before = settingsOf(f.progress);
        await tapText(tester, welcomeNew);
        expect(settingsOf(f.progress), {
          ...before,
          ...m(oldExpected['listo'])['after'] as Map<String, dynamic>,
        });
        expect(settingsOf(f.progress)['bienvenida'], 1);
        expect(f.progress.saves, 1);
        expect(sheetOpen(tester), isFalse);
        expect(f.nav.routes, isEmpty);
      },
    );

    testWidgets(
      'the minutes pills of step 2 write `min` at once, and the welcome stays on step 2',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 1);
        for (final mins in [15, 60, 120, 30]) {
          await tapText(tester, minutePillLabel(mins));
          expect(f.progress.setting('min'), mins);
          expect(dotOf(tester), 1);
          expect(
            pillsOf(
              tester,
              find.byType(NocheSheet),
            ).where((p) => p.on).single.text,
            minutePillLabel(mins),
          );
        }
        expect(f.progress.setting('bienvenida'), 0);
      },
    );

    testWidgets(
      'from How it works each step starts at the top, as `bienvenida(k)` writes the sheet anew',
      (tester) async {
        final f = fixture(seed: 'curso');
        await pumpYo(tester, f, how: 0);
        // a short phone, so that the body of the sheet scrolls in every step
        tester.view.physicalSize = const Size(412, 360);
        await tester.pump();
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(NocheSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scroll.position.maxScrollExtent, greaterThan(40));
        scroll.position.jumpTo(40);
        await tester.pump();
        expect(scroll.position.pixels, 40);
        await tester.ensureVisible(find.text(welcomeNext));
        await tester.pump();
        expect(scroll.position.pixels, greaterThan(0));
        await tapText(tester, welcomeNext);
        expect(dotOf(tester), 1);
        expect(scroll.position.pixels, 0);
      },
    );

    testWidgets('Next walks 1, 2, 3 and writes nothing', (tester) async {
      final f = fixture();
      await pumpGate(tester, f);
      final saves = f.progress.saves;
      expect(dotOf(tester), 0);
      await tapText(tester, welcomeNext);
      expect(dotOf(tester), 1);
      await tapText(tester, welcomeNext);
      expect(dotOf(tester), 2);
      expect(find.text(welcomeNext), findsNothing);
      expect(f.progress.saves, saves);
    });

    testWidgets(
      'Back button walks 3 -> 2 -> 1 on first run without saving or ticking',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 2);
        final saves = f.progress.saves;

        expect(dotOf(tester), 2);
        expect(find.byKey(const Key('welcome-back-button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('welcome-back-button')));
        await settle(tester);
        expect(dotOf(tester), 1);
        expect(find.byKey(const Key('welcome-back-button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('welcome-back-button')));
        await settle(tester);
        expect(dotOf(tester), 0);
        expect(find.byKey(const Key('welcome-back-button')), findsNothing);
        expect(f.progress.saves, saves);
        expect(f.haptics.ticks, 0);
      },
    );

    testWidgets(
      'Back button walks 2 -> 1 in "How Coquí works" without saving or ticking, and mirrors in RTL',
      (tester) async {
        final f = fixture(seed: 'curso');
        await pumpYo(tester, f, how: 1);
        final saves = f.progress.saves;

        expect(dotOf(tester), 1);
        expect(find.byKey(const Key('welcome-back-button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('welcome-back-button')));
        await settle(tester);
        expect(dotOf(tester), 0);
        expect(find.byKey(const Key('welcome-back-button')), findsNothing);
        expect(f.progress.saves, saves);
        expect(f.haptics.ticks, 0);

        // RTL mirroring check on welcome Back pill.
        phone(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                backgroundColor: NocheColors.ground,
                body: WelcomeGate(
                  services: fixture().services,
                  initialStep: 1,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await settle(tester);
        final sheetRect = tester.getRect(find.byType(NocheSheet));
        final backRect = tester.getRect(
          find.byKey(const Key('welcome-back-button')),
        );
        expect(backRect.center.dx, greaterThan(sheetRect.center.dx));
      },
    );

    testWidgets(
      'tapping the step 1 Next position three times selects beginner at both phone sizes',
      (tester) async {
        for (final screen in const [
          (size: Size(390, 844), dpr: 3.0),
          (size: Size(412, 915), dpr: 2.625),
        ]) {
          tester.view.physicalSize = screen.size * screen.dpr;
          tester.view.devicePixelRatio = screen.dpr;
          addTearDown(tester.view.reset);

          final f = fixture();
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              theme: coquiTheme(),
              home: Scaffold(
                backgroundColor: NocheColors.ground,
                body: WelcomeGate(
                  services: f.services,
                  child: const ColoredBox(
                    color: NocheColors.ground,
                    child: SizedBox.expand(),
                  ),
                ),
              ),
            ),
          );
          await settle(tester);

          expect(dotOf(tester), 0);
          final step0NextRect = tester.getRect(
            find.byKey(const Key('welcome-next-button')),
          );
          final tapPoint = step0NextRect.center;

          await tester.tapAt(tapPoint);
          await settle(tester);
          expect(dotOf(tester), 1);
          expect(
            tester.getRect(find.byKey(const Key('welcome-next-button'))),
            step0NextRect,
          );

          await tester.tapAt(tapPoint);
          await settle(tester);
          expect(dotOf(tester), 2);
          final newRect = tester.getRect(
            find.byKey(const Key('welcome-new-button')),
          );
          final someRect = tester.getRect(
            find.byKey(const Key('welcome-some-button')),
          );
          expect(newRect, step0NextRect);
          expect(someRect.bottom, lessThan(newRect.top));

          await tester.tapAt(tapPoint);
          await settle(tester);
          expect(sheetOpen(tester), isFalse);
          expect(f.progress.setting('bienvenida'), 1);
          expect(f.nav.routes, isEmpty);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  // ---- W3 ----
  group('W3 modal the first time, ordinary from Yo (app.html:491-492)', () {
    testWidgets('the first time: no X, a tap outside does nothing', (
      tester,
    ) async {
      final f = fixture();
      await pumpGate(tester, f);
      expect(
        tester.widget<NocheSheet>(find.byType(NocheSheet)).onClose,
        isNull,
      );
      expect(_closeButton(), findsNothing);
      await tester.tapAt(const Offset(200, 40)); // the app above the sheet
      await settle(tester);
      expect(sheetOpen(tester), isTrue);
      expect(find.text(welcomeTitle), findsOneWidget);
    });

    testWidgets(
      'from Yo: the X and a tap outside close it, and nothing is written',
      (tester) async {
        final f = fixture(seed: 'curso');
        await pumpYo(tester, f, how: 0);
        final saves = f.progress.saves;
        expect(_closeButton(), findsOneWidget);
        await tester.tap(_closeButton());
        await settle(tester);
        expect(sheetOpen(tester), isFalse);
        expect(f.progress.saves, saves);
      },
    );

    testWidgets(
      'from Yo ("How Coquí works"), step 2 ends with Done, closes with 0 saves, and never shows step 3',
      (tester) async {
        final f = fixture(seed: 'curso');
        await pumpYo(tester, f, how: 2);
        final saves = f.progress.saves;
        expect(dotOf(tester), 1);
        expect(
          tester.widget<WelcomePageDots>(find.byType(WelcomePageDots)).count,
          howItWorksSteps,
        );
        expect(find.text(welcomeStartTitle), findsNothing);
        expect(find.text(welcomeNew), findsNothing);
        expect(find.text(welcomeSome), findsNothing);
        expect(find.byKey(const Key('welcome-done-button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('welcome-done-button')));
        await settle(tester);
        expect(sheetOpen(tester), isFalse);
        expect(f.progress.saves, saves);
        expect(f.haptics.ticks, 0);
        expect(f.nav.routes, isEmpty);
      },
    );
  });

  // ---- W4 ----
  group('W4 when it shows, and never twice (app.html:498)', () {
    for (final v in [
      ('absent', null),
      ('0', '0'),
      ('null', 'null'),
      ('false', 'false'),
    ]) {
      testWidgets('it shows at the start when bienvenida is ${v.$1}', (
        tester,
      ) async {
        final f = fixture(
          json: v.$2 == null
              ? '{"ajustes":{"min":30}}'
              : '{"ajustes":{"min":30,"bienvenida":${v.$2}}}',
        );
        await pumpGate(tester, f);
        expect(sheetOpen(tester), isTrue);
        expect(find.text(welcomeTitle), findsOneWidget);
        expect(dotOf(tester), 0);
      });
    }

    testWidgets('it does not show when bienvenida is 1', (tester) async {
      final f = fixture(seed: 'vacio');
      await pumpGate(tester, f);
      expect(sheetOpen(tester), isFalse);
    });

    testWidgets(
      'it slides in after the first frame, as the old page adds `on`',
      (tester) async {
        final f = fixture();
        phone(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: WelcomeGate(
                services: f.services,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        expect(sheetOpen(tester), isFalse);
        await tester.pump();
        expect(sheetOpen(tester), isTrue);
      },
    );

    testWidgets(
      '"I\'m new to Spanish" finishes it: a new start does not show it again',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 2);
        await tapText(tester, welcomeNew);
        expect(sheetOpen(tester), isFalse);
        final again = f.reload(); // the app starts again on what was stored
        await pumpGate(tester, again);
        expect(sheetOpen(tester), isFalse);
        expect(again.progress.setting('bienvenida'), 1);
      },
    );

    testWidgets(
      '"I understand some Spanish" finishes it too: it goes to the level check and never comes back',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f, step: 2);
        await tapText(tester, welcomeSome);
        expect(f.nav.routes, [const LevelCheckRoute()]);
        expect(sheetOpen(tester), isFalse);
        final again = f.reload();
        await pumpGate(tester, again);
        expect(sheetOpen(tester), isFalse);
      },
    );

    testWidgets(
      'left half way it comes back at step 1 at the next start, with the minutes kept',
      (tester) async {
        final f = fixture();
        await pumpGate(tester, f);
        await tapText(tester, welcomeNext);
        await tapText(tester, minutePillLabel(120));
        expect(dotOf(tester), 1);
        final again = f.reload(); // the page is loaded again
        await pumpGate(tester, again);
        expect(sheetOpen(tester), isTrue);
        expect(dotOf(tester), 0);
        expect(again.progress.setting('min'), 120);
        await tapText(tester, welcomeNext);
        expect(
          pillsOf(tester, find.byType(NocheSheet)).indexWhere((p) => p.on),
          3,
        );
      },
    );

    testWidgets('once finished it stays closed through every later save', (
      tester,
    ) async {
      final f = fixture();
      await pumpGate(tester, f, step: 2);
      await tapText(tester, welcomeNew);
      f.progress.setSetting('min', 15);
      f.progress.addMinutes(2);
      await settle(tester);
      expect(sheetOpen(tester), isFalse);
    });
  });

  // ---- W5 ----
  group('W5 WelcomeGate over the app', () {
    testWidgets(
      'while it is up the app under it gets no touch; once closed it does',
      (tester) async {
        var taps = 0;
        final f = fixture();
        await pumpGate(
          tester,
          f,
          child: GestureDetector(
            key: const Key('app'),
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(),
          ),
          step: 2,
        );
        await tester.tapAt(const Offset(200, 40));
        await settle(tester);
        expect(taps, 0);
        await tapText(tester, welcomeNew);
        await tester.tapAt(const Offset(200, 40));
        await settle(tester);
        expect(taps, 1);
      },
    );

    testWidgets('the shell can wrap the Yo tab in it', (tester) async {
      final f = fixture();
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Scaffold(
            body: WelcomeGate(
              services: f.services,
              child: Builder(
                builder: (context) =>
                    const ProfileModule().tab(f.services)!.builder(context),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      // the gate's sheet is up in NocheSheetOverlay; Me's own sheet is a route, and it is not open
      expect(find.byType(NocheSheetOverlay), findsOneWidget);
      expect(find.byType(NocheSheet), findsOneWidget);
      expect(find.text('Me'), findsOneWidget);
    });
  });

  // ---- W6: N4.8b Noche look, touch targets, phone sizes ----
  group('W6 N4.8b Welcome in Noche colours', () {
    testWidgets(
      'uses Noche pieces, one orange primary button per step, >= 48x48 targets, and zero overflow at both phone sizes',
      (tester) async {
        for (final screen in const [
          (size: Size(390, 844), dpr: 3.0),
          (size: Size(412, 915), dpr: 2.625),
        ]) {
          tester.view.physicalSize = screen.size * screen.dpr;
          tester.view.devicePixelRatio = screen.dpr;
          addTearDown(tester.view.reset);

          for (var step = 0; step < 3; step++) {
            final f = fixture();
            await tester.pumpWidget(const SizedBox());
            await tester.pumpWidget(
              MaterialApp(
                theme: coquiTheme(),
                home: Scaffold(
                  backgroundColor: NocheColors.ground,
                  body: WelcomeGate(
                    services: f.services,
                    initialStep: step,
                    child: const ColoredBox(
                      color: NocheColors.ground,
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            );
            await settle(tester);

            expect(find.byType(NocheSheet), findsOneWidget);
            expect(find.byType(NochePrimaryButton), findsOneWidget);
            expect(tester.takeException(), isNull);

            if (step < 2) {
              final nextSize = tester.getSize(
                find.byKey(const Key('welcome-next-button')),
              );
              expect(nextSize.height, greaterThanOrEqualTo(48));
            } else {
              expect(find.byType(NocheOutlineButton), findsOneWidget);
              final newSize = tester.getSize(
                find.byKey(const Key('welcome-new-button')),
              );
              final someSize = tester.getSize(
                find.byKey(const Key('welcome-some-button')),
              );
              expect(newSize.height, greaterThanOrEqualTo(48));
              expect(someSize.height, greaterThanOrEqualTo(48));
            }
            if (step > 0) {
              final backSize = tester.getSize(
                find.byKey(const Key('welcome-back-button')),
              );
              expect(backSize.width, greaterThanOrEqualTo(48));
              expect(backSize.height, greaterThanOrEqualTo(48));
            }
          }

          // Also verify "How Coquí works" Done button meets 48x48 and does not overflow.
          final returning = fixture(seed: 'curso');
          await pumpYo(tester, returning, how: 1);
          expect(tester.takeException(), isNull);
          final doneSize = tester.getSize(
            find.byKey(const Key('welcome-done-button')),
          );
          expect(doneSize.height, greaterThanOrEqualTo(48));
        }
      },
    );
  });

  if (Platform.environment['COQUI_CAPTURE_SHOTS'] == '1') {
    testWidgets('capture N4.8b Part 1.6 welcome screenshots', (tester) async {
      for (final entry in nocheFontFiles.entries) {
        for (final prefix in ['', 'packages/coqui_ui/']) {
          final loader = FontLoader('$prefix${entry.key}');
          for (final path in entry.value.values) {
            loader.addFont(
              Future.value(
                ByteData.sublistView(
                  File('../../core/coqui_ui/$path').readAsBytesSync(),
                ),
              ),
            );
          }
          await loader.load();
        }
      }

      final dir = Directory('test/screenshots')..createSync(recursive: true);

      for (final screen in [
        (tag: '390x844', size: const Size(390, 844), dpr: 3.0),
        (tag: '412x915', size: const Size(412, 915), dpr: 2.625),
      ]) {
        tester.view.physicalSize = screen.size * screen.dpr;
        tester.view.devicePixelRatio = screen.dpr;
        addTearDown(tester.view.reset);

        for (var step = 0; step < 3; step++) {
          final f = fixture();
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: coquiTheme(),
                home: Scaffold(
                  backgroundColor: NocheColors.ground,
                  body: WelcomeGate(
                    services: f.services,
                    initialStep: step,
                    child: const ColoredBox(
                      color: NocheColors.ground,
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await settle(tester);

          final bytes = await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: screen.dpr);
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            return byteData!.buffer.asUint8List();
          });
          File('${dir.path}/welcome_step${step + 1}_${screen.tag}.png')
              .writeAsBytesSync(bytes!);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    });
  }
}
