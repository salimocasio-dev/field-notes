// The call screen, state by state, on the scripted fake call.
// The screen makes its own controller; the test moves the clock and the fake time together.

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/call_screen.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/scripted_call.dart';
import 'support/world.dart';

Future<World> pump(
  WidgetTester tester, {
  Phone phone = Phone.android,
  Set<String> stub = const {'manual'},
  bool reduce = true,
  String? seed = 'todo',
}) async {
  phone.use(tester);
  final w = await World.create(seed: seed, stub: stub, reduceMotion: reduce);
  await tester.pumpWidget(
    w.app(CallScreen(services: w.services, placeId: 'casa')),
  );
  await tester.pump();
  return w;
}

Future<void> tapDisc(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('call-mic-stage')));
  await tester.pump();
}

TextStyle styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!;

void main() {
  group('a call-token refusal', () {
    final lines = {
      CallStartFailure.dailyLimit: SpeakWording.callsDoneToday,
      CallStartFailure.authRequired: SpeakWording.callsNotOpenForYou,
      CallStartFailure.serviceBusy: SpeakWording.partnerBusy,
    };

    Future<World> refused(WidgetTester tester, CallStartFailure kind) async {
      Phone.android.use(tester);
      final w = await World.create(
        reduceMotion: true,
        call: ScriptedCall(
          stub: {'manual'},
          startError: CallStartError(kind, 'refused'),
        ),
      );
      await tester.pumpWidget(
        w.app(CallScreen(services: w.services, placeId: 'casa')),
      );
      await tester.pump();
      await tapDisc(tester);
      await w.elapse(tester, 1000);
      return w;
    }

    for (final e in lines.entries) {
      testWidgets(
        '${e.key}: the calm line, one Back button, the X, nothing else',
        (tester) async {
          final w = await refused(tester, e.key);
          final lang = w.services.course.language;
          final line = e.value(lang.partnerName);
          expect(find.text(line), findsOneWidget);
          expect(styleOf(tester, line), CallText.error);
          final back = find.byKey(const Key('call-error-back'));
          expect(back, findsOneWidget);
          final speakTab =
              lang.tabNames[CoquiTabs.speakId] ?? CoquiLabels.speak;
          expect(
            find.descendant(of: back, matching: find.text('Back to $speakTab')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('call-close')), findsOneWidget);
          expect(find.byType(NochePrimaryButton), findsOneWidget);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(find.text('Start call'), findsNothing);
          expect(find.text(Language.spanish.micWords['ready']!), findsNothing);
          expect(find.text('Help'), findsNothing);
          expect(w.call.starts, 1);
          await w.elapse(tester, 3000);
          expect(w.call.starts, 1);
          expect(w.nav.backs, 0);
          await tester.tap(back);
          await tester.pump();
          expect(w.nav.backs, 1);
          await w.close(tester);
        },
      );
    }

    testWidgets('a generic failed start shows no Back button', (tester) async {
      final w = await refused(tester, CallStartFailure.failed);
      expect(find.text(CallTexts.notStarted), findsOneWidget);
      expect(find.byKey(const Key('call-error-back')), findsNothing);
      expect(find.byKey(const Key('call-close')), findsOneWidget);
      await w.close(tester);
    });
  });
}
