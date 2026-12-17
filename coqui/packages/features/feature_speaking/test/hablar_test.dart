import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/feature_speaking.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/hablar_tab.dart';
import 'package:feature_speaking/src/speech_note.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart' show devVoiceTestEntry;
import 'support/scripted_call.dart';
import 'support/world.dart';

class CountingCall extends ScriptedCall {
  CountingCall({super.available});
  int asked = 0;
  @override
  bool get available {
    asked++;
    return super.available;
  }
}

/// The note is read after the first frame and shown on the next: two frames.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Widget tab(
  World w, {
  String? callsLater,
  String? entry,
  bool note = false,
  Set<String> completedCallIds = const {},
}) => w.app(
  HablarTab(
    key: UniqueKey(), // a new tab each time: the note is read when the tab is made
    services: w.services,
    callsLater: callsLater,
    voiceTestLabel: entry,
    showSpeechNote: note,
    completedCallIds: completedCallIds,
  ),
);

void main() {
  setUp(resetSpeechNoteDay);

  testWidgets(
    '19 to 20 unlocks while mounted and a later lapse never relocks',
    (tester) async {
      Phone.iphone.use(tester);
      final call = CountingCall();
      final w = await World.create(seed: null, call: call);
      for (final id in w.course.places.first.stories) {
        w.progress.storyFinished(StoryResult(id: id));
      }
      for (var i = 0; i < 19; i++) {
        w.progress.put(
          WordRecord(w: 'w$i', primera: 1, ear: SkillRecord(etapa: 3)),
        );
      }
      w.progress.put(
        WordRecord(w: 'hearing', primera: 1, ear: SkillRecord(etapa: 2)),
      );
      await tester.pumpWidget(tab(w));
      expect(find.text('19 of 20'), findsOneWidget);
      expect(call.asked, 0);
      w.progress.put(
        WordRecord(w: 'last', primera: 1, mouth: SkillRecord(n: 1)),
      );
      await settle(tester);
      expect(find.text('Call ${Language.spanish.partnerName}'), findsOneWidget);
      expect(call.asked, 1);
      w.progress.put(
        WordRecord(w: 'w1', primera: 1, ear: SkillRecord(etapa: 1)),
      );
      await settle(tester);
      expect(CallPlan.read(w.progress).speaking.length, 19);
      expect(find.text('Call ${Language.spanish.partnerName}'), findsOneWidget);
      await tester.pumpWidget(tab(w));
      expect(find.text('Call ${Language.spanish.partnerName}'), findsOneWidget);
      final reloaded = FakeProgressStore()..import(w.progress.export());
      expect(CallPlan.read(reloaded).open, isTrue);
      expect(CallPlan.read(FakeProgressStore()).open, isFalse);
      await w.close(tester);
    },
  );

  test('open mouth words first, then due ear words without duplicates', () {
    final p = FakeProgressStore();
    p.put(
      WordRecord(
        w: 'both',
        primera: 1,
        ear: SkillRecord(etapa: 3, due: 3),
        mouth: SkillRecord(etapa: 1, due: 2),
      ),
    );
    p.put(WordRecord(w: 'ear', primera: 1, ear: SkillRecord(etapa: 1, due: 1)));
    p.put(
      WordRecord(w: 'closed', primera: 1, mouth: SkillRecord(etapa: 1, due: 1)),
    );
    p.put(
      WordRecord(
        w: 'mouth',
        primera: 1,
        mouth: SkillRecord(n: 1, etapa: 1, due: 1),
      ),
    );
    final plan = CallPlan.read(p);
    expect(plan.speaking, {'mouth', 'both'});
    expect(plan.listeningCount, 2);
    expect(plan.mouth, {'mouth', 'both'});
    expect(plan.ear, {'ear', 'both'});
    expect(plan.review, ['mouth', 'both', 'ear']);
  });

  testWidgets(
    'review chips equal the trusted due subset of both capped call lists',
    (tester) async {
      Phone.iphone.use(tester);
      final w = await World.create(seed: null, stub: {'manual'});
      final mouth = [for (var i = 0; i < 81; i++) 'say$i'];
      final ear = [for (var i = 0; i < 81; i++) 'hear$i'];
      w.course.repaso = RepasoData(
        sentences: [],
        words: [
          for (final word in [...mouth, ...ear])
            RepasoWord(
              word: word,
              place: 'other',
              scoring: RepasoScoring.queOyes,
            ),
        ],
      );
      // One word from the place is due in both skills. Another is known
      // but not due. Neither appears in the Repaso catalog.
      w.progress.put(
        WordRecord(
          w: 'agua',
          primera: 1,
          mouth: SkillRecord(n: 1, etapa: 1, due: 1),
          ear: SkillRecord(etapa: 1, due: 1),
        ),
      );
      w.progress.put(
        WordRecord(w: 'hola', primera: 1, ear: SkillRecord(etapa: 3)),
      );
      for (final word in ['private', ...mouth]) {
        w.progress.put(
          WordRecord(
            w: word,
            primera: 1,
            mouth: SkillRecord(n: 1, etapa: 1, due: 1),
          ),
        );
      }
      for (final word in ['unknown', ...ear]) {
        w.progress.put(
          WordRecord(w: word, primera: 1, ear: SkillRecord(etapa: 1, due: 1)),
        );
      }
      await tester.pumpWidget(tab(w));
      await tester.pumpAndSettle();
      final preview = tester
          .widgetList<CallWord>(find.byType(CallWord))
          .map((c) => c.word)
          .toList();
      expect(preview, ['agua', ...mouth.take(79), ...ear.take(80)]);
      expect(find.text('160'), findsOneWidget);
      await tester.tap(find.text('Call ${Language.spanish.partnerName}'));
      final screen = const SpeakingModule().screenFor(w.nav.last!, w.services)!;
      await tester.pumpWidget(w.app(screen));
      await tester.pump();
      final vars = w.call.variables!;
      expect(preview, [
        ...vars['words_open']!.split(', '),
        ...vars['words_heard']!.split(', '),
      ]);
      await w.close(tester);
    },
  );

  testWidgets('only due chips appear when there is room for other words', (
    tester,
  ) async {
    final w = await World.create(seed: null);
    w.progress.presume(['hola', 'agua'], [], []);
    w.progress.put(
      WordRecord(w: 'jugo', primera: 1, ear: SkillRecord(etapa: 1, due: 1)),
    );
    await tester.pumpWidget(tab(w));
    await tester.pumpAndSettle();
    expect(tester.widget<CallWord>(find.byType(CallWord)).word, 'jugo');
    w.progress.put(
      WordRecord(w: 'agua', primera: 1, ear: SkillRecord(etapa: 3, due: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CallWord), findsNWidgets(2));
    await w.close(tester);
  });

  testWidgets('placement alone unlocks and a plan change updates the tab', (
    tester,
  ) async {
    final plan = FakeEntitlements(
      plan: Plan.course,
      minutes: {Plan.courseAndCalls: 9},
    );
    final w = await World.create(seed: null, entitlements: plan);
    w.progress.presume([], [], []);
    await tester.pumpWidget(tab(w));
    expect(find.text('See plans'), findsOneWidget);
    await tester.tap(find.text('See plans'));
    expect(w.nav.last, const PlansRoute());
    plan.plan = Plan.courseAndCalls;
    await settle(tester);
    expect(find.text('9 min left'), findsOneWidget);
    expect(find.text('Call ${Language.spanish.partnerName}'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(3));
    plan.plan = Plan.free;
    await settle(tester);
    expect(find.text('Call ${Language.spanish.partnerName}'), findsNothing);
    expect(find.text('See plans'), findsOneWidget);
    await w.close(tester);
    plan.dispose();
  });

  testWidgets('a build without calling shows its override and no action', (
    tester,
  ) async {
    final w = await World.create(callAvailable: false);
    await tester.pumpWidget(tab(w, callsLater: 'Unavailable'));
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('Call ${Language.spanish.partnerName}'), findsNothing);
    expect(w.call.starts, 0);
    await w.close(tester);
  });

  group('hablar: the entry to the voice test, the note', () {
    testWidgets(
      'with a label there is an entry that goes to VoiceTestRoute; without one there is none',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        await tester.pumpWidget(tab(w));
        expect(find.text(devVoiceTestEntry), findsNothing);
        await tester.pumpWidget(tab(w, entry: devVoiceTestEntry));
        await tester.scrollUntilVisible(
          find.text(devVoiceTestEntry),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text(devVoiceTestEntry));
        await tester.pump();
        expect(w.nav.routes, [const VoiceTestRoute()]);
        await w.close(tester);
      },
    );

    testWidgets(
      'notaHabla: a phone that can take a speaking turn is told nothing',
      (tester) async {
        Phone.android.use(tester);
        final can = await World.create(seed: 'todo');
        await tester.pumpWidget(tab(can, note: true));
        await settle(tester);
        expect(find.text(speechNoteText), findsNothing);
        expect(can.progress.setting('notaHabla'), isNull);
        await can.close(tester);
      },
    );

    testWidgets(
      'notaHabla: a phone that cannot is told once a day: kept in the settings, kept on screen while the app stays open, not again after a reload the same day, again the next day',
      (tester) async {
        Phone.android.use(tester);
        final cannot = await World.create(
          seed: 'todo',
          speech: FakeSpeechListener(isAvailable: false),
        );
        await tester.pumpWidget(tab(cannot, note: true));
        await settle(tester);
        expect(find.text(speechNoteText), findsOneWidget);
        expect(cannot.progress.setting('notaHabla'), '2026-11-19');
        // it stays while the app stays open
        await tester.pumpWidget(tab(cannot, note: true));
        await settle(tester);
        expect(find.text(speechNoteText), findsOneWidget);
        // after a reload the same day it does not come back; the next day it does
        resetSpeechNoteDay();
        await tester.pumpWidget(tab(cannot, note: true));
        await settle(tester);
        expect(find.text(speechNoteText), findsNothing);
        cannot.clock.advance(const Duration(days: 1));
        resetSpeechNoteDay();
        await tester.pumpWidget(tab(cannot, note: true));
        await settle(tester);
        expect(find.text(speechNoteText), findsOneWidget);
        expect(cannot.progress.setting('notaHabla'), '2026-11-20');
        await cannot.close(tester);
      },
    );

    testWidgets(
      'the note is not on the tab unless it is asked for (v=39 shows it in Yo)',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(
          seed: 'todo',
          speech: FakeSpeechListener(isAvailable: false),
        );
        await tester.pumpWidget(tab(w));
        await settle(tester);
        expect(find.text(speechNoteText), findsNothing);
        await w.close(tester);
      },
    );
  });
}
