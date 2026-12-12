// The Hablar tab (order 25: one "Up next" call and a 10-stop journey by place) and its notes, in the states of the
// reference pictures. Runs on the fakes only: no real call is ever placed.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_catalog.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/hablar_model.dart';
import 'package:feature_speaking/src/hablar_tab.dart';
import 'package:feature_speaking/src/speech_note.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/call_rig.dart';
import 'support/dev_app.dart' show devVoiceTestEntry;
import 'support/scripted_call.dart';
import 'support/world.dart';

/// A call session that counts how often it is asked whether it is available (the old page loaded the voice
/// library when Hablar showed an open card).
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

  group('call catalog: titles and rules', () {
    test('every place has a main call plus 2-3 smaller calls, 31 total', () {
      expect(hablarCallCatalog.length, 10);
      var total = 0;
      for (final entry in hablarCallCatalog.entries) {
        final mains = entry.value.where((c) => c.isMain).toList();
        final smalls = entry.value.where((c) => !c.isMain).toList();
        expect(mains.length, 1, reason: entry.key);
        expect(smalls.length, inInclusiveRange(2, 3), reason: entry.key);
        for (final c in entry.value) {
          expect(c.placeId, entry.key, reason: c.id);
          expect(c.titleEs.trim(), isNotEmpty);
          expect(c.jobEn.trim(), isNotEmpty);
          expect(c.titleEs.toLowerCase(), isNot(contains('call danny')));
          expect(c.titleEs.toLowerCase(), isNot(contains('llamar a danny')));
          expect(
            c.pixelAsset,
            isNull,
          ); // none until original pixel art is drawn
          total++;
        }
      }
      expect(total, 31);
      final ids = [
        for (final l in hablarCallCatalog.values)
          for (final c in l) c.id,
      ];
      expect(ids.toSet().length, ids.length, reason: 'call ids are unique');
    });

    test('the catalog names the course\'s places, in its order', () async {
      final course = FixtureCourse();
      await course.load();
      expect(hablarCallCatalog.keys, [for (final l in course.places) l.id]);
    });
  });

  group('hablar: the snapshot without a widget', () {
    test('completing stories does not unlock calls, placement does', () async {
      final course = FixtureCourse();
      await course.load();
      final p = RecordingProgress();
      HablarSnapshot snap({Set<String> done = const {}}) => buildHablarSnapshot(
        course: course,
        progress: p,
        callsAvailable: () => true,
        completedCallIds: done,
      );
      expect(snap().stops.map((s) => s.state).toSet(), {
        HablarCallState.upcoming,
      });
      for (final l in course.places.take(3)) {
        for (final id in l.stories) {
          p.storyFinished(StoryResult(id: id));
        }
      }
      expect(snap().nextCall!.canStart, isFalse);
      p.presume([], [], []);
      final s = snap();
      expect(s.stops.map((c) => c.state).take(4), [
        HablarCallState.ready,
        HablarCallState.soon,
        HablarCallState.soon,
        HablarCallState.soon,
      ]);
      expect(s.stops[1].statusLine, 'Coming soon · El parque');
      expect(s.nextCall!.spec.id, 'casa_main');
      expect(s.nextCall!.spec.minutes, course.callFor('casa')!.minutes);
      expect(s.completedCount, 0);
      // the smaller calls of an open place are not backed by course data in FixtureCourse yet
      expect(s.stops.first.smallerCalls, isNotEmpty);
      for (final c in s.stops.first.smallerCalls) {
        expect(c.state, HablarCallState.soon, reason: c.spec.id);
        expect(c.canStart, isFalse, reason: c.spec.id);
        expect(c.statusLine, 'Coming soon · La casa');
        expect(c.cardMetaLine, '2 min · coming soon');
      }
      // once the main call is done it is offered again
      final again = snap(done: const {'casa_main'});
      expect(again.stops.first.state, HablarCallState.done);
      expect(again.nextCall!.spec.id, 'casa_main');
      expect(again.nextCall!.state, HablarCallState.done);
      expect(again.completedCount, 1);
    });
  });

  group('hablar: Noche Speak card and reached places', () {
    testWidgets(
      'nothing played: shows Speak header, De visita en la casa, Opens when you finish La casa, and no call disc',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'vacio');
        await tester.pumpWidget(tab(w));
        expect(find.text('SPANISH'), findsOneWidget);
        expect(find.text('Speak'), findsOneWidget);
        expect(find.text('Call Danny'), findsNothing);
        expect(find.text('De visita en la casa'), findsOneWidget);
        expect(
          find.text(
            SpeakWording.callOpensWhenYouFinish(
              'De visita en la casa',
              'La casa',
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('speak-call-disc')), findsNothing);
        expect(find.text('I said it'), findsNothing);
        await tester.tap(
          find.text(
            SpeakWording.callOpensWhenYouFinish(
              'De visita en la casa',
              'La casa',
            ),
          ),
        );
        await tester.pump();
        expect(w.nav.routes, isEmpty);
        expect(w.haptics.ticks, 0);
        w.dispose();
      },
    );

    testWidgets('10 of 11 stories of La casa played: still locked', (
      tester,
    ) async {
      Phone.android.use(tester);
      final w = await World.create(seed: null);
      for (final id in w.course.places.first.stories.take(10)) {
        w.progress.storyFinished(StoryResult(id: id));
      }
      await tester.pumpWidget(tab(w));
      expect(
        find.text(
          SpeakWording.callOpensWhenYouFinish(
            'De visita en la casa',
            'La casa',
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('speak-call-disc')), findsNothing);
      w.dispose();
    });

    testWidgets(
      'open: featured call card with 96 px orange mic disc that goes to the call with a tick',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        await tester.pumpWidget(tab(w));
        expect(find.text('NEXT CALL WITH DANNY · 5 MIN'), findsOneWidget);
        expect(find.text('De visita en la casa'), findsOneWidget);
        expect(
          find.text('Greet Danny, introduce yourself, and accept a drink.'),
          findsOneWidget,
        );
        expect(find.text('Call Danny'), findsOneWidget);
        final discFinder = find.byKey(const Key('speak-call-disc'));
        expect(discFinder, findsOneWidget);
        final discSize = tester.getSize(discFinder);
        expect(discSize.width, 96);
        expect(discSize.height, 96);

        await tester.tap(discFinder);
        await tester.pump();
        expect(w.nav.routes, [const CallRoute('casa')]);
        expect(w.haptics.ticks, 1);
        w.dispose();
      },
    );

    testWidgets(
      'other calls show below the featured card; unbacked smaller calls stay locked and tapping a reached place switches the card',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        await tester.pumpWidget(tab(w));
        expect(find.text('La casa'), findsOneWidget);
        expect(find.text('El parque'), findsOneWidget);
        expect(find.text('La cocina'), findsOneWidget);
        expect(
          find.byKey(const Key('speak-locked-place-pill')),
          findsOneWidget,
        );

        // Smaller unbacked calls of La casa show below the featured card and do not start
        expect(find.text('Un vaso de agua'), findsOneWidget);
        expect(find.text('¿Cómo estás?'), findsOneWidget);
        expect(find.text('Nos vemos'), findsOneWidget);
        expect(find.text('2 min · coming soon'), findsNWidgets(3));
        await tester.tap(find.text('Un vaso de agua'));
        await tester.pump();
        expect(w.nav.routes, isEmpty);

        // Tapping another reached place switches the featured call card
        await tester.tap(find.text('El parque'));
        await tester.pump();
        expect(find.text('El perro en el parque'), findsOneWidget);
        w.dispose();
      },
    );

    testWidgets(
      'the level check counts: after it, La casa\'s call can start (its 11 stories count as played)',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'nivel');
        await tester.pumpWidget(tab(w));
        expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
        w.dispose();
      },
    );

    testWidgets('mid-course: La casa\'s call can start', (tester) async {
      Phone.android.use(tester);
      final w = await World.create(seed: 'curso');
      await tester.pumpWidget(tab(w));
      expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
      expect(find.text('De visita en la casa'), findsOneWidget);
      w.dispose();
    });

    testWidgets('the call opens at 20 speaking words, not at the last story', (
      tester,
    ) async {
      Phone.android.use(tester);
      final w = await World.create(seed: null);
      final stories = w.course.places.first.stories;
      for (final id in stories.take(10)) {
        w.progress.storyFinished(StoryResult(id: id));
      }
      await tester.pumpWidget(tab(w));
      expect(find.byKey(const Key('speak-call-disc')), findsNothing);
      w.progress.storyFinished(StoryResult(id: stories.last));
      for (var i = 0; i < 19; i++) {
        w.progress.put(
          WordRecord(w: 'w$i', primera: 1, ear: SkillRecord(etapa: 3)),
        );
      }
      await tester.pump();
      expect(find.byKey(const Key('speak-call-disc')), findsNothing);
      w.progress.put(
        WordRecord(w: 'last', primera: 1, mouth: SkillRecord(n: 1)),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
      w.dispose();
    });

    testWidgets('a done main call is offered again', (tester) async {
      Phone.android.use(tester);
      final w = await World.create(seed: 'todo');
      await tester.pumpWidget(tab(w, completedCallIds: const {'casa_main'}));
      expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
      await tester.tap(find.byKey(const Key('speak-call-disc')));
      await tester.pump();
      expect(w.nav.routes, [const CallRoute('casa')]);
      w.dispose();
    });

    testWidgets(
      'no horizontal overflow at the sizes of the old checks, with vacio and todo',
      (tester) async {
        for (final phone in [
          Phone.android,
          Phone.iphone,
          Phone.small,
          Phone.side,
        ]) {
          for (final seed in ['vacio', 'todo']) {
            phone.use(tester);
            final w = await World.create(seed: seed);
            await tester.pumpWidget(tab(w));
            expect(
              tester.takeException(),
              isNull,
              reason: '${phone.name} $seed',
            );
            final box = tester.getRect(find.byType(HablarTab));
            expect(
              box.right,
              lessThanOrEqualTo(phone.width),
              reason: phone.name,
            );
            await tester.tap(find.text('La casa'));
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: '${phone.name} $seed, La casa tapped',
            );
            w.dispose();
          }
        }
      },
    );
  });

  group('hablar: entitlements', () {
    testWidgets(
      'Plan.course and Plan.free show the calm plan card, hide call disc, never read call.available, and open PlansRoute on See plans',
      (tester) async {
        for (final plan in [Plan.course, Plan.free]) {
          Phone.android.use(tester);
          final entitlements = FakeEntitlements(plan: plan);
          final call = CountingCall();
          final w = await World.create(
            seed: 'todo',
            call: call,
            entitlements: entitlements,
          );
          await tester.pumpWidget(tab(w));
          expect(find.byKey(const Key('speak-call-disc')), findsNothing);
          expect(find.byKey(const Key('speak-plan-card')), findsOneWidget);
          expect(find.byKey(const Key('speak-plan-tag')), findsOneWidget);
          expect(find.text(SpeakWording.planCardTitle), findsOneWidget);
          expect(find.text(SpeakWording.planCardBody('Danny')), findsOneWidget);
          expect(find.text(SpeakWording.seePlans), findsOneWidget);
          expect(call.asked, 0);
          expect(call.starts, 0);

          await tester.tap(find.byKey(const Key('speak-next-call-card')));
          await tester.pump();
          expect(w.nav.routes, isEmpty);

          await tester.ensureVisible(
            find.byKey(const Key('speak-see-plans-button')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('speak-see-plans-button')));
          await tester.pump();
          expect(w.nav.routes, [const PlansRoute()]);
          expect(call.asked, 0);
          expect(call.starts, 0);
          entitlements.dispose();
          w.dispose();
        }
      },
    );
  });

  group('hablar: calls come later on this build', () {
    testWidgets(
      'call.available false: no call disc, nothing goes to the call; by default it says "Calls with Danny open later."',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo', callAvailable: false);
        await tester.pumpWidget(tab(w));
        expect(find.byKey(const Key('speak-call-disc')), findsNothing);
        expect(find.text(SpeakWording.callsLaterFor('Danny')), findsOneWidget);
        await tester.tap(find.text(SpeakWording.callsLaterFor('Danny')));
        await tester.pump();
        expect(w.nav.routes, isEmpty);
        w.dispose();
      },
    );

    testWidgets('the module\'s `callsLater` overrides the default line', (
      tester,
    ) async {
      Phone.android.use(tester);
      final w = await World.create(seed: 'todo', callAvailable: false);
      await tester.pumpWidget(tab(w, callsLater: 'Calls are coming.'));
      expect(find.text('Calls are coming.'), findsOneWidget);
      expect(find.text(SpeakWording.callsLaterFor('Danny')), findsNothing);
      w.dispose();
    });

    testWidgets('an empty `callsLater` leaves no line and nothing to start', (
      tester,
    ) async {
      Phone.android.use(tester);
      final w = await World.create(seed: 'todo', callAvailable: false);
      await tester.pumpWidget(tab(w, callsLater: ''));
      expect(find.byKey(const Key('speak-call-disc')), findsNothing);
      expect(find.byKey(const Key('speak-locked-status')), findsNothing);
      expect(find.text(SpeakWording.callsLaterFor('Danny')), findsNothing);
      w.dispose();
    });

    testWidgets('the line is only there when this build cannot place a call', (
      tester,
    ) async {
      Phone.android.use(tester);
      final w = await World.create(seed: 'todo'); // the call can be placed
      await tester.pumpWidget(tab(w));
      expect(find.text(SpeakWording.callsLaterFor('Danny')), findsNothing);
      expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
      w.dispose();
    });

    testWidgets(
      'the voice library is asked for only when an open call is shown (the old precarga)',
      (tester) async {
        Phone.android.use(tester);
        final locked = await World.create(seed: 'vacio', call: CountingCall());
        await tester.pumpWidget(tab(locked));
        expect((locked.call as CountingCall).asked, 0);
        locked.dispose();
        final open = await World.create(seed: 'todo', call: CountingCall());
        await tester.pumpWidget(tab(open));
        expect((open.call as CountingCall).asked, greaterThan(0));
        open.dispose();
      },
    );
  });

  group('hablar: a call library that did not load', () {
    testWidgets(
      'the failed answer is kept: the tab does not ask again at each rebuild, only when it is made again',
      (tester) async {
        Phone.android.use(tester);
        // a call session whose library did not load: `available` is false, and each read of it is counted (each read
        // of the real one starts another try at the network)
        final call = CountingCall(available: false);
        final w = await World.create(seed: 'todo', call: call);
        await tester.pumpWidget(tab(w));
        expect(call.asked, 1);
        expect(find.text(SpeakWording.callsLaterFor('Danny')), findsOneWidget);
        expect(find.byKey(const Key('speak-call-disc')), findsNothing);
        // the tab is built again at every change of the progress
        for (var i = 0; i < 7; i++) {
          w.progress.add('word $i');
          await tester.pump();
        }
        expect(call.asked, 1);
        expect(find.text(SpeakWording.callsLaterFor('Danny')), findsOneWidget);
        // a screen opened afresh asks again, once
        await tester.pumpWidget(tab(w));
        expect(call.asked, 2);
        w.progress.add('another word');
        await tester.pump();
        expect(call.asked, 2);
        w.dispose();
      },
    );

    testWidgets(
      'an answer of true is not kept: the call can start and follows the session',
      (tester) async {
        Phone.android.use(tester);
        final call = CountingCall();
        final w = await World.create(seed: 'todo', call: call);
        await tester.pumpWidget(tab(w));
        expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
        final first = call.asked;
        w.progress.add('a word');
        await tester.pump();
        expect(call.asked, greaterThan(first));
        expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
        w.dispose();
      },
    );
  });

  group('hablar: words open for speaking', () {
    testWidgets(
      'nothing met: header says 0 words ready to say, the sheet shows the plain sentence',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'vacio');
        await tester.pumpWidget(tab(w));
        await tester.tap(find.text(SpeakWording.wordsReadyToSay(0)));
        await tester.pumpAndSettle();
        expect(find.text(SpeakWording.wordsTitle), findsOneWidget);
        expect(find.text(SpeakWording.wordsNone), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Close'));
        await tester.pumpAndSettle();
        expect(find.text(SpeakWording.wordsTitle), findsNothing);
        w.dispose();
      },
    );

    testWidgets(
      'the words where progress.openForSpeaking is true, in the order the store has them, one chip each in the sheet',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        await tester.pumpWidget(tab(w));
        final open = [
          for (final r in w.progress.words)
            if (w.progress.openForSpeaking(r.w)) r.w,
        ];
        expect(open.length, greaterThan(50));
        expect(wordsOpenForSpeaking(w.progress), open);
        await tester.tap(find.text('${open.length} words ready to say'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: find.byType(NocheSheet),
            matching: find.text(CallTexts.chip(open.first)),
          ),
          findsOneWidget,
        );
        w.dispose();
      },
    );

    test('a word said by mouth with ear stage under 3 is listed via progress.openForSpeaking', () {
      final p = RecordingProgress();
      p.heard('hola'); // ear etapa 1
      p.answer('hola', Skill.mouth, ok: true);
      expect(p.openForSpeaking('hola'), isTrue);
      expect(wordsOpenForSpeaking(p), ['hola']);
    });

    test('wordsOpenForSpeaking respects custom ProgressStore.openForSpeaking overrides in both directions', () {
      final p = _OverrideOpenProgress({
        'uno': true, // ear etapa 1, explicitly opened by store override
        'dos': false, // ear etapa 3, explicitly closed by store override
      });
      p.import(
        jsonEncode({
          'palabras': {
            'uno': WordRecord(
              w: 'uno',
              primera: 1794751200000,
              oida: 1,
              ear: SkillRecord(etapa: 1, n: 1, bien: 1),
            ).toJson(),
            'dos': WordRecord(
              w: 'dos',
              primera: 1794751200000,
              oida: 4,
              ear: SkillRecord(etapa: 3, n: 2, bien: 2),
            ).toJson(),
            'tres': WordRecord(
              w: 'tres',
              primera: 1794751200000,
              oida: 4,
              ear: SkillRecord(etapa: 3, n: 2, bien: 2),
            ).toJson(),
          },
        }),
      );
      expect(p.word('uno')!.ear.etapa, lessThan(3));
      expect(p.word('dos')!.ear.etapa, greaterThanOrEqualTo(3));
      expect(wordsOpenForSpeaking(p), ['uno', 'tres']);
    });

    test('HablarSnapshot.previewWordsFor scopes to placeWords with normalization and falls back when null or empty', () {
      const snap = HablarSnapshot(
        nextCall: null,
        stops: [],
        openWords: [
          'café',
          'parque',
          'agua',
          'puerta',
          'silla',
          'mesa',
          'casa',
        ],
        callsEntitled: true,
        completedCount: 0,
      );
      expect(snap.previewWordsFor(null), [
        'café',
        'parque',
        'agua',
        'puerta',
        'silla',
      ]);
      expect(snap.previewWordsFor(const []), [
        'café',
        'parque',
        'agua',
        'puerta',
        'silla',
      ]);
      expect(
        snap.previewWordsFor(const [
          'CAFE',
          'agua',
          'mesa',
          'casa',
          'ventana',
          'puerta',
          'silla',
        ]),
        ['café', 'agua', 'puerta', 'silla', 'mesa'],
      );
    });

    testWidgets(
      'HablarTab scopes call-card preview chips to the selected place and never leaks words from another place',
      (tester) async {
        Phone.android.use(tester);
        final clock = FakeClock();
        final progress = RecordingProgress(clock: clock);
        progress.presume([], [], []);
        final course = _ScopedPlacesCourse();
        await course.load();
        // Finish all stories in casa and parque so both are reached.
        for (final p in course.places.take(2)) {
          for (final id in p.stories) {
            progress.storyFinished(StoryResult(id: id));
          }
        }
        // Open words from parque first, then casa.
        for (final w in ['perro', 'árbol', 'casa', 'agua']) {
          progress.heard(w);
          progress.answer(w, Skill.mouth, ok: true);
        }
        final call = ScriptedCall();
        final services = fakeServices(
          progress: progress,
          course: course,
          call: call,
          nav: FakeNavigator(),
          haptics: FakeHaptics(),
          speech: FakeSpeechListener(),
          clock: clock,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Scaffold(body: HablarTab(services: services)),
          ),
        );
        // Pump so loadPlaceCallWords completes and updates the card.
        await tester.pump();
        await tester.pump();

        final card = find.byKey(const Key('speak-next-call-card'));
        // Default selected stop is casa (the only place with an open backed call).
        expect(
          find.descendant(of: card, matching: find.text('casa')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('agua')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('perro')),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.text('árbol')),
          findsNothing,
        );

        // Switching to El parque loads El parque's words and hides La casa's words.
        await tester.tap(find.byKey(const Key('speak-place-parque')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text('perro')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('árbol')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('casa')),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.text('agua')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox());
        call.dispose();
      },
    );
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
        w.dispose();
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
        can.dispose();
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
        cannot.dispose();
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
        w.dispose();
      },
    );
  });

  group('hablar: CallsCatalog readiness and CallProgressStore persistence', () {
    testWidgets(
      'finished call via progress.markCallDone stays marked done across restart without completedCallIds',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        w.progress.markCallDone('casa');

        final restoredProgress = RecordingProgress(clock: w.clock)
          ..import(w.progress.export());
        final restoredServices = fakeServices(
          progress: restoredProgress,
          course: w.course,
          call: w.call,
          nav: w.nav,
          haptics: w.haptics,
          speech: w.speech,
          clock: w.clock,
        );

        final snap = buildHablarSnapshot(
          course: w.course,
          progress: restoredProgress,
          callsAvailable: () => true,
        );
        expect(snap.stops.first.state, HablarCallState.done);
        expect(snap.completedCount, 1);

        await tester.pumpWidget(
          w.app(HablarTab(key: UniqueKey(), services: restoredServices)),
        );
        expect(find.text('CALL WITH DANNY · 5 MIN · DONE'), findsOneWidget);
        expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
        w.dispose();
      },
    );

    test('legacy casa completion counts once even when completedCallIds also includes casa_main', () async {
      final course = FixtureCourse();
      await course.load();
      final p = RecordingProgress()..presume([], [], []);
      for (final id in course.places.first.stories) {
        p.storyFinished(StoryResult(id: id));
      }
      p.markCallDone('casa');

      final snap = buildHablarSnapshot(
        course: course,
        progress: p,
        callsAvailable: () => true,
        completedCallIds: const {'casa_main'},
      );
      expect(snap.stops.first.mainCall!.state, HablarCallState.done);
      expect(snap.completedCount, 1);
    });
  });

  group('hablar: #606 locked cards look locked and explain what opens them', () {
    testWidgets(
      'vacio: featured card is NocheQuietLock with lock icon and muted title, footer is calm note, and tapping featured + each small card explains how to open it without duplicating footer',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'vacio');
        await tester.pumpWidget(tab(w));

        final featuredCard = find.byKey(const Key('speak-next-call-card'));
        expect(featuredCard, findsOneWidget);
        expect(tester.widget(featuredCard), isA<NocheQuietLock>());
        expect(find.byKey(const Key('speak-next-call-lock')), findsOneWidget);
        final featuredTitle = tester.widget<Text>(
          find.descendant(
            of: featuredCard,
            matching: find.text('De visita en la casa'),
          ),
        );
        expect(featuredTitle.style?.color, NocheColors.label);

        final footer = find.byKey(const Key('speak-locked-status'));
        expect(footer, findsOneWidget);
        expect(tester.widget(footer), isNot(isA<NocheQuietLock>()));
        expect(tester.widget(footer), isNot(isA<NocheCard>()));
        expect(
          find.descendant(
            of: footer,
            matching: find.text(
              'De visita en la casa opens when you finish La casa.',
            ),
          ),
          findsOneWidget,
        );

        // Tapping featured card shows hint banner and deduplicates the footer.
        await tester.tap(featuredCard);
        await tester.pump();
        expect(find.byKey(const Key('speak-locked-call-hint')), findsOneWidget);
        expect(
          find.text('De visita en la casa opens when you finish La casa.'),
          findsOneWidget,
        );
        expect(w.nav.routes, isEmpty);
        expect(w.haptics.ticks, 0);
        expect(find.byType(NocheSheet), findsNothing);
        expect(find.byType(Dialog), findsNothing);

        // Story 3 has StoryMeta in FixtureCourse; stories 6 and 9 use fallback wording.
        await tester.tap(find.byKey(const Key('speak-other-call-casa_agua')));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text(
              'Un vaso de agua opens after story 3 (¿Dónde está el pájaro?) in La casa.',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('speak-other-call-casa_saludo')));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text('¿Cómo estás? opens after story 6 in La casa.'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('speak-other-call-casa_despedida')),
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text('Nos vemos opens after story 9 in La casa.'),
          ),
          findsOneWidget,
        );
        expect(w.nav.routes, isEmpty);
        expect(w.haptics.ticks, 0);
        w.dispose();
      },
    );

    testWidgets(
      'soon cards (small card and featured card) look locked with NocheQuietLock + lock icon and explain coming soon on tap',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo');
        for (final id in w.course.places[1].stories) {
          w.progress.storyFinished(StoryResult(id: id));
        }
        await tester.pumpWidget(tab(w));

        // On La casa (default selected because casa_main is open): small card is soon.
        final smallSoon = find.byKey(const Key('speak-other-call-casa_agua'));
        expect(tester.widget(smallSoon), isA<NocheQuietLock>());
        expect(
          find.descendant(of: smallSoon, matching: find.byType(NocheIcon)),
          findsOneWidget,
        );
        await tester.tap(smallSoon);
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text('Un vaso de agua is coming soon.'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('speak-call-disc')), findsOneWidget);
        expect(w.nav.routes, isEmpty);

        // Switching to El parque clears the hint and shows soon featured card.
        await tester.tap(find.byKey(const Key('speak-place-parque')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('speak-locked-call-hint')), findsNothing);

        final parqueFeatured = find.byKey(const Key('speak-next-call-card'));
        expect(tester.widget(parqueFeatured), isA<NocheQuietLock>());
        expect(find.byKey(const Key('speak-next-call-lock')), findsOneWidget);
        expect(find.byKey(const Key('speak-coming-soon')), findsOneWidget);

        await tester.tap(parqueFeatured);
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text('¿De qué color es? is coming soon.'),
          ),
          findsOneWidget,
        );

        final parqueMain = find.byKey(
          const Key('speak-other-call-parque_main'),
        );
        expect(tester.widget(parqueMain), isA<NocheQuietLock>());
        await tester.tap(parqueMain);
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('speak-locked-call-hint')),
            matching: find.text('El perro en el parque is coming soon.'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('speak-coming-soon')), findsOneWidget);
        expect(w.nav.routes, isEmpty);
        w.dispose();
      },
    );

    testWidgets(
      'later featured card looks locked, explains on tap, and shows no hint when callsLater is empty',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(seed: 'todo', callAvailable: false);
        await tester.pumpWidget(tab(w));

        final featuredCard = find.byKey(const Key('speak-next-call-card'));
        expect(tester.widget(featuredCard), isA<NocheQuietLock>());
        expect(find.byKey(const Key('speak-next-call-lock')), findsOneWidget);
        final footer = find.byKey(const Key('speak-locked-status'));
        expect(footer, findsOneWidget);
        expect(tester.widget(footer), isNot(isA<NocheQuietLock>()));
        expect(tester.widget(footer), isNot(isA<NocheCard>()));

        await tester.tap(featuredCard);
        await tester.pump();
        expect(find.byKey(const Key('speak-locked-call-hint')), findsOneWidget);
        expect(find.text('Calls with Danny open later.'), findsOneWidget);
        expect(w.nav.routes, isEmpty);

        // Empty callsLater: tapping the card shows no hint banner.
        await tester.pumpWidget(tab(w, callsLater: ''));
        await tester.tap(find.byKey(const Key('speak-next-call-card')));
        await tester.pump();
        expect(find.byKey(const Key('speak-locked-call-hint')), findsNothing);
        w.dispose();
      },
    );
  });
}

class _OverrideOpenProgress extends RecordingProgress {
  _OverrideOpenProgress(this.overrides);
  final Map<String, bool> overrides;

  @override
  bool openForSpeaking(String w) => overrides[w] ?? super.openForSpeaking(w);
}

class _ScopedPlacesCourse extends FixtureCourse {
  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (places[0].stories.contains(id)) {
      return {
        'place': places[0].name,
        'focus_words': ['casa', 'agua'],
      };
    }
    if (places[1].stories.contains(id)) {
      return {
        'place': places[1].name,
        'focus_words': ['perro', 'árbol'],
      };
    }
    return super.story(id);
  }
}
