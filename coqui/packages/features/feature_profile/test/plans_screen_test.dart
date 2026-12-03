@TestOn('vm')
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_profile/src/plans_screen.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/yo_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpPlans(
  WidgetTester tester, {
  required Services services,
  Size size = const Size(390, 844),
  double dpr = 1,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  addTearDown(tester.view.reset);

  final screen = const ProfileModule().screenFor(const PlansRoute(), services)!;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: coquiTheme(),
      home: Directionality(
        textDirection: textDirection,
        child: Scaffold(backgroundColor: NocheColors.ground, body: screen),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  group('Pre-billing Plans hiding & placeholder', () {
    testWidgets('YoScreen hides Plans row and shows no plan tier labels', (
      tester,
    ) async {
      final entitlements = FakeEntitlements(plan: Plan.free);
      addTearDown(entitlements.dispose);
      final services = fakeServices(entitlements: entitlements);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 1600);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Scaffold(
            backgroundColor: NocheColors.ground,
            body: YoScreen(services: services),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('me-plan-row')), findsNothing);
      expect(find.text('Your plan'), findsNothing);
      expect(find.text('Course + Calls'), findsNothing);
      expect(find.text('Manage ›'), findsNothing);
    });

    testWidgets(
      'ProfileModule.screenFor(PlansRoute) returns calm placeholder with zero billing actions',
      (tester) async {
        final nav = FakeNavigator();
        final haptics = FakeHaptics();
        final entitlements = FakeEntitlements(
          plan: Plan.free,
          prices: {Plan.course: r'$9.99', Plan.courseAndCalls: r'$19.99'},
          minutes: {Plan.courseAndCalls: 120},
        );
        addTearDown(entitlements.dispose);
        final services = fakeServices(
          nav: nav,
          haptics: haptics,
          entitlements: entitlements,
        );

        await _pumpPlans(tester, services: services);

        expect(find.byType(PlansScreen), findsOneWidget);
        expect(find.byKey(const Key('plans-screen')), findsOneWidget);
        expect(find.byKey(const Key('plans-scroll')), findsOneWidget);
        expect(find.byKey(const Key('plans-back')), findsOneWidget);
        expect(find.byKey(const Key('plans-unavailable-card')), findsOneWidget);

        expect(find.text(plansTitle), findsOneWidget);
        expect(find.text(plansUnavailableTitle), findsOneWidget);
        expect(find.text(plansUnavailableBody), findsOneWidget);

        expect(find.text('Free'), findsNothing);
        expect(find.text('Course'), findsNothing);
        expect(find.text('Course + Calls'), findsNothing);
        expect(find.text('Your plan'), findsNothing);
        expect(find.text('Get Course'), findsNothing);
        expect(find.text('Get Course + Calls'), findsNothing);
        expect(find.text('Restore purchases'), findsNothing);
        expect(find.byType(NochePrimaryButton), findsNothing);
        expect(entitlements.bought, isEmpty);
        expect(entitlements.restores, 0);

        await tester.tap(find.byKey(const Key('plans-back')));
        await tester.pump();
        expect(haptics.ticks, 1);
        expect(nav.backs, 1);
      },
    );

    testWidgets(
      'meets 48x48 back touch target, renders cleanly at both phone sizes, and mirrors in RTL',
      (tester) async {
        final services = fakeServices();

        for (final size in const [Size(390, 844), Size(412, 915)]) {
          await _pumpPlans(tester, services: services, size: size);
          expect(tester.takeException(), isNull);
          final rect = tester.getRect(find.byKey(const Key('plans-back')));
          expect(rect.width, greaterThanOrEqualTo(NocheSize.touch));
          expect(rect.height, greaterThanOrEqualTo(NocheSize.touch));
        }

        await _pumpPlans(
          tester,
          services: services,
          textDirection: TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('plans-screen'))),
          ),
          TextDirection.rtl,
        );
        final backRect = tester.getRect(find.byKey(const Key('plans-back')));
        final titleRect = tester.getRect(find.text(plansTitle));
        expect(backRect.center.dx, greaterThan(titleRect.center.dx));
      },
    );
  });
}
