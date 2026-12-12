@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/hablar_tab.dart';
import 'package:feature_speaking/src/hablar_widgets.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/world.dart';

bool _nocheFontsLoaded = false;

Future<void> _loadNocheFonts() async {
  if (_nocheFontsLoaded) return;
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
  _nocheFontsLoaded = true;
}

Widget _shell(World w) => w.app(
  Stack(
    fit: StackFit.expand,
    children: [
      HablarTab(services: w.services),
      PositionedDirectional(
        start: 0,
        end: 0,
        bottom: 0,
        child: NocheTabBar(
          selectedId: NocheTabs.speak,
          tabNames: Language.spanish.tabNames,
          onTap: (_) {},
        ),
      ),
    ],
  ),
);

void _seed(World w, int count) {
  const words = [
    'agua',
    'quiero',
    'por favor',
    'jugo',
    'la casa',
    'gracias',
    'la mesa',
    'rojo',
    'hoy',
    'sol',
    'leche',
    'café',
  ];
  for (var i = 0; i < count; i++) {
    w.progress.put(
      WordRecord(
        w: i < words.length ? words[i] : 'w$i',
        primera: 1,
        ear: SkillRecord(etapa: 3, due: i < words.length ? 1 : 0),
      ),
    );
  }
  w.progress.put(WordRecord(w: 'hola', primera: 1, ear: SkillRecord(etapa: 1)));
}

void main() {
  setUpAll(_loadNocheFonts);
  for (final phone in [Phone.iphone, const Phone('375x667', 375, 667, 3)]) {
    testWidgets('${phone.name} locked progress bar and Town action', (
      tester,
    ) async {
      phone.use(tester);
      final w = await World.create(seed: null);
      _seed(w, 12);
      await tester.pumpWidget(_shell(w));
      await tester.pumpAndSettle();
      expect(find.text('12 of 20'), findsOneWidget);
      expect(find.text('words you can say'), findsOneWidget);
      expect(
        find.text('Then you can talk with Danny, any time.'),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(const Key('speaking-progress'))).width,
        closeTo(168, .01),
      );
      expect(find.byType(MinutesPill), findsNothing);
      expect(find.byType(HablarAction), findsOneWidget);
      final action = find.text('Play in the Town').hitTestable();
      expect(action, findsOneWidget);
      await tester.tap(action);
      expect(w.nav.last, const TabRoute(NocheTabs.map));
      expect(w.call.starts, 0);
      expect(tester.takeException(), isNull);
      await w.close(tester);
    });

    testWidgets(
      '${phone.name} four numbers, one scrollable row and one call action',
      (tester) async {
        phone.use(tester);
        final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 6});
        final w = await World.create(seed: null, entitlements: plan);
        _seed(w, 20);
        await tester.pumpWidget(_shell(w));
        await tester.pumpAndSettle();
        for (final text in ['6 min left', '20', '21', '12']) {
          expect(find.text(text), findsOneWidget);
        }
        expect(
          tester.widget<Text>(find.text('6 min left')).style!.color,
          NocheColors.text,
        );
        expect(find.byType(HablarAction), findsOneWidget);
        expect(find.byType(CallWord), findsNWidgets(12));
        expect(
          tester.getCenter(find.text('agua')).dy,
          tester.getCenter(find.text('café')).dy,
        );
        expect(find.text('café').hitTestable(), findsNothing);
        await tester.drag(find.text('agua'), const Offset(-900, 0));
        await tester.pumpAndSettle();
        expect(find.text('café').hitTestable(), findsOneWidget);
        await tester.tap(find.text('6 min left'));
        expect(w.nav.last, const PlansRoute());
        for (final label in [
          'SPEAKING WORDS',
          'LISTENING WORDS',
          'UP FOR REVIEW IN YOUR NEXT CALL',
        ]) {
          await tester.tap(find.text(label));
          expect(w.nav.last, const TabRoute(NocheTabs.words));
        }
        final meter = CallMinutes.of(w.services);
        meter.spend(w.clock.now - 60000, w.clock.now);
        await tester.pump();
        expect(
          tester.widget<Text>(find.text('5 min left')).style!.color,
          NocheColors.next,
        );
        final call = find.text('Call Danny').hitTestable();
        expect(call, findsOneWidget);
        expect(
          tester.getBottomLeft(find.byType(HablarAction)).dy,
          lessThanOrEqualTo(phone.height - NocheSize.aboveTabBar),
        );
        await tester.tap(call);
        expect(w.nav.last, const CallRoute('casa'));
        expect(tester.takeException(), isNull);
        await w.close(tester);
        plan.dispose();
      },
    );

    testWidgets(
      '${phone.name} exhausted balance, Repaso and automatic January refill',
      (tester) async {
        phone.use(tester);
        final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 5});
        final w = await World.create(seed: null, entitlements: plan);
        w.clock.now = DateTime(2026, 12, 31, 23, 59, 58).millisecondsSinceEpoch;
        _seed(w, 20);
        final meter = CallMinutes.of(w.services);
        meter.spend(w.clock.now - 290000, w.clock.now);
        await tester.pumpWidget(_shell(w));
        await tester.pumpAndSettle();
        expect(find.text('Call Danny'), findsNothing);
        meter.spend(w.clock.now - 10000, w.clock.now);
        await tester.pump();
        expect(find.text('No minutes left. More on Jan 1.'), findsOneWidget);
        expect(find.byType(MinutesPill), findsNothing);
        expect(find.text(SpeakWording.seePlans), findsNothing);
        await tester.tap(find.text('Go to Repaso').hitTestable());
        expect(w.nav.last, const ReviewRoute());
        expect(plan.bought, isEmpty);
        await w.elapse(tester, 2100);
        expect(find.text('5 min left'), findsOneWidget);
        expect(find.text('Call Danny').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await w.close(tester);
        plan.dispose();
      },
    );
  }

  for (final phone in [Phone.side, const Phone('desktop', 1200, 900, 1)]) {
    testWidgets(
      '${phone.name} centered column and accessible CTA with large text',
      (tester) async {
        phone.use(tester);
        tester.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final w = await World.create(seed: null);
        _seed(w, 20);
        await tester.pumpWidget(_shell(w));
        await tester.pumpAndSettle();
        final call = find.text('Call Danny');
        await tester.scrollUntilVisible(
          call,
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(call.hitTestable(), findsOneWidget);
        expect(
          tester.getSize(find.byType(HablarAction)).width,
          lessThanOrEqualTo(NocheLessonFrame.columnMax),
        );
        expect(
          tester.getCenter(find.byType(HablarAction)).dx,
          closeTo(phone.width / 2, 1),
        );
        expect(tester.takeException(), isNull);
        await w.close(tester);
      },
    );
  }
}
