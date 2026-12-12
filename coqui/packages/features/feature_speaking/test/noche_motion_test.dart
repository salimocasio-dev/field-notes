import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_screen.dart';
import 'package:feature_speaking/src/hablar_tab.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/world.dart';

void main() {
  for (final reduce in [false, true]) {
    testWidgets(
      'Call transition and transcript respect reduced motion = $reduce',
      (tester) async {
        Phone.iphone.use(tester);
        final w = await World.create(reduceMotion: reduce, stub: {'manual'});
        await tester.pumpWidget(w.app(HablarTab(services: w.services)));
        await tester.pumpAndSettle();
        final cta = find.byKey(const Key('speak-call-disc'));
        final hero = find.ancestor(of: cta, matching: find.byType(Hero));
        expect(hero, reduce ? findsNothing : findsOneWidget);
        if (!reduce) {
          expect(tester.widget<Hero>(hero).tag, SpeakingMotion.callMicHeroTag);
        }
        await tester.pumpWidget(
          w.app(CallScreen(services: w.services, placeId: 'casa')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('call-mic-stage')));
        await tester.pump();
        w.call.go('connect');
        w.call.emit(const AgentLine('Hola'));
        await tester.pump();
        await tester.pump();
        final partner = find.byKey(const ValueKey('call-partner-line-motion'));
        double rise() =>
            tester.widget<Transform>(partner).transform.getTranslation().y;
        expect(rise(), reduce ? 0 : greaterThan(0));
        await tester.pump(NocheMotion.normal.move);
        expect(rise(), 0);
        expect(find.text('Hola'), findsOneWidget);
        await w.close(tester);
      },
    );
  }
}
