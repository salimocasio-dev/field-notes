import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/feature_speaking.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/hablar_route.dart';
import 'package:feature_speaking/src/hablar_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fixtures/call_catalog.dart';
import 'support/world.dart';

class _Course extends FakeCourseCatalog {
  @override
  final List<Place> places = [
    for (final (i, id) in hablarCallCatalog.keys.indexed)
      Place(id: id, n: i + 1, name: id, en: id),
  ];

  final calls = [
    for (final place in hablarCallCatalog.values)
      for (final spec in place)
        CallBrief(
          id: spec.id,
          placeId: spec.placeId,
          minutes: spec.minutes,
          title: spec.titleEs,
          job: spec.jobFor(Language.spanish.partnerName),
          opening: 'Hola',
          isMain: spec.isMain,
        ),
  ];
  @override
  List<CallBrief> callsFor(String placeId) =>
      calls.where((c) => c.placeId == placeId).toList();
  @override
  CallBrief? callFor(String placeId) =>
      callsFor(placeId).where((c) => c.isMain).firstOrNull;
}

void main() {
  test('live short house calls precede the legacy main, with no story prerequisite', () {
    final p = FakeProgressStore();
    final course = _Course();
    expect(course.calls.length, 31);
    CallRoute? next({bool short = true}) =>
        nextConversation(course, p, shortCallsEnabled: short, completed: {});
    expect(next(short: false), const CallRoute('casa'));
    expect(next(), const CallRoute('casa', callId: 'casa_saludo'));
    p.markCallDone('casa_saludo');
    expect(next(), const CallRoute('casa', callId: 'casa_agua'));
    p.markCallDone('casa_agua');
    expect(next(), const CallRoute('casa'));
    for (final brief in course.calls) {
      brief.opening = '  ';
    }
    expect(next(), isNull);
    course.callFor('parque')!.opening = 'Hola';
    expect(next(), const CallRoute('parque'));
  });
  for (final phone in [Phone.iphone, const Phone('375x667', 375, 667, 3)]) {
    testWidgets(
      '${phone.name} from the dashboard through a whole call and back',
      (tester) async {
        phone.use(tester);
        const module = SpeakingModule(shortCallsEnabled: true);
        final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 6});
        final w = await World.create(
          seed: null,
          stub: {'manual', 'nofin'},
          entitlements: plan,
          reduceMotion: true,
        );
        w.progress.presume([], [], []);
        w.progress.put(
          WordRecord(w: 'agua', primera: 1, ear: SkillRecord(etapa: 1, due: 1)),
        );
        final home = w.app(HablarTab(services: w.services));
        await tester.pumpWidget(home);
        await tester.pumpAndSettle();
        expect(find.text('agua'), findsOneWidget);
        expect(find.text('word'), findsOneWidget);
        expect(w.call.starts, 0);
        await tester.tap(find.text('Call ${Language.spanish.partnerName}'));
        final route = w.nav.last!;
        expect(route, const CallRoute('casa'));
        // The shell probes screenFor before mounting the same route.
        expect(module.screenFor(route, w.services), isNotNull);
        await tester.pumpWidget(w.app(module.screenFor(route, w.services)!));
        await tester.pump();
        expect(w.call.starts, 1);
        expect(w.call.variables!['words_heard'], 'agua');
        w.call.go('connect');
        await tester.pump();
        w.call.emit(const AgentLine('¿Quieres agua?'));
        w.call.emit(const Mode('listening'));
        await tester.pump();
        w.call.emit(const Heard('Quiero agua.'));
        await w.elapse(tester, 61000, step: 1000);
        expect(w.progress.answers.where((a) => a[1] == 'ear'), [
          ['agua', 'ear', true, null],
        ]);
        await tester.tap(find.byKey(const Key('call-close')));
        await tester.pump();
        expect(find.text(CallTexts.done), findsOneWidget);
        expect(find.text('Back to Hablar'), findsOneWidget);
        expect(find.textContaining('Coming back'), findsNothing);
        await tester.tap(find.byKey(const Key('call-end-back')));
        expect(w.nav.backs, 1);
        await tester.pumpWidget(home);
        await tester.pumpAndSettle();
        expect(find.text('5 min left'), findsOneWidget);
        expect(CallMinutes.of(w.services).remainingMs, 299000);
        expect(w.call.starts, 1);
        expect(tester.takeException(), isNull);
        await w.close(tester);
        plan.dispose();
      },
    );
  }
}
