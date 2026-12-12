import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_screen.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/world.dart';

void main() {
  for (final phone in [
    Phone.iphone,
    const Phone('375x667', 375, 667, 3),
    Phone.side,
  ]) {
    testWidgets('${phone.name} one tap, call, Help, summary and back', (
      tester,
    ) async {
      phone.use(tester);
      final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 6});
      final w = await World.create(
        stub: {'manual', 'nofin'},
        seed: null,
        entitlements: plan,
      );
      w.progress.presume([], [], []);
      for (final word in ['agua', 'jugo', 'la mesa']) {
        w.progress.put(
          WordRecord(w: word, primera: 1, ear: SkillRecord(etapa: 1, due: 1)),
        );
      }
      w.progress.put(
        WordRecord(
          w: 'quiero',
          primera: 1,
          mouth: SkillRecord(n: 1, etapa: 1, due: 1),
        ),
      );
      CallLaunch.request(w.services, const CallRoute('casa'));
      await tester.pumpWidget(
        w.app(CallScreen(services: w.services, placeId: 'casa')),
      );
      await tester.pump();
      expect(w.call.starts, 1);
      expect(w.call.variables!['words_open']!.split(', ').first, 'quiero');
      expect(w.call.variables!['words_heard'], 'agua, jugo');
      expect(w.call.brief!.job, isNot(contains('say who you are')));
      w.call.go('connect');
      await tester.pump();
      w.call.emit(const AgentLine('¿Quieres agua?'));
      w.call.emit(const Mode('listening'));
      await w.elapse(tester, 300);
      expect(find.text('¿Quieres agua?'), findsOneWidget);
      expect(find.text(CallTexts.yourTurn), findsOneWidget);
      expect(find.byType(CallWord), findsNothing);
      expect(find.byType(PictureFrame), findsNothing);
      expect(find.text('00:00'), findsNothing);
      expect(find.text(SpeakWording.minutesLeft(6)), findsOneWidget);
      await tester.tap(find.text(CallTexts.help));
      await tester.pump();
      expect(w.call.sent, [CallTexts.sendHelp]);
      w.call.emit(const AgentLine('¿Quieres jugo?'));
      w.call.emit(const Heard('Quiero jugo.'));
      await w.elapse(tester, 300);
      expect(find.text('Quiero jugo.'), findsOneWidget);
      expect(w.progress.answers.where((a) => a[1] == 'ear'), [
        ['agua', 'ear', false, null],
        ['jugo', 'ear', true, null],
      ]);
      await w.elapse(tester, 300000, step: 2000);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<Text>(find.text(SpeakWording.minutesLeft(1)))
            .style!
            .color,
        NocheColors.next,
      );
      await tester.tap(find.byKey(const Key('call-close')));
      await tester.pump();
      expect(find.byKey(const Key('call-close')), findsNothing);
      expect(find.text(CallTexts.done), findsOneWidget);
      expect(find.text(CallTexts.summary(5, 2)), findsOneWidget);
      expect(find.text('quiero'), findsOneWidget);
      expect(find.text('jugo'), findsOneWidget);
      expect(find.text(SpeakWording.comingBack.toUpperCase()), findsOneWidget);
      expect(find.text('agua'), findsOneWidget);
      expect(find.text('la mesa'), findsNothing);
      expect(find.byType(MinutesPill), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('call-end-back')));
      expect(w.nav.backs, 1);
      expect(CallMinutes.of(w.services).displayMinutes, 1);
      expect(CallLaunch.take(w.services, const CallRoute('casa')), isFalse);
      await w.close(tester);
      plan.dispose();
    });
  }
}
