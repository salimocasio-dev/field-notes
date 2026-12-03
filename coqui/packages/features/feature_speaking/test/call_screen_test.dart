// The call screen, state by state, on the scripted fake call.
// The screen makes its own controller; the test moves the clock and the fake time together.
import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/call_mic.dart';
import 'package:feature_speaking/src/call_screen.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/call_rig.dart';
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

Rect rectOf(WidgetTester tester, Finder f) => tester.getRect(f.first);

TextStyle styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!;

bool helpVisible(WidgetTester tester) {
  final v = tester.widget<Visibility>(
    find.ancestor(of: find.text('Help'), matching: find.byType(Visibility)),
  );
  return v.visible;
}

double averageBarHeight(WidgetTester tester, String sidePrefix) {
  var total = 0.0;
  for (var i = 0; i < NocheMic.barsPerSide; i++) {
    total += tester
        .getSize(find.byKey(ValueKey('noche_mic_bar_${sidePrefix}_$i')))
        .height;
  }
  return total / NocheMic.barsPerSide;
}

/// The call up to the learner's turn: connected, Danny's line, his turn.
Future<void> toYourTurn(WidgetTester tester, World w) async {
  await tapDisc(tester);
  w.call.go('connect');
  await w.elapse(tester, 100);
  w.call.go('danny1');
  await w.elapse(tester, 2400);
  w.call.go('you1');
  await w.elapse(tester, 300);
}

void main() {
  group('idle: before the tap', () {
    testWidgets(
      'Noche lessonGround screen, single Spanish status word Toca y habla, X 48 px, timer 12 px, NocheMic 96 px disc, Help hidden, the dialog is named Call Danny',
      (tester) async {
        final handle = tester.ensureSemantics();
        final w = await pump(tester);
        expect(find.byKey(const Key('call-screen')), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (x) => x is ColoredBox && x.color == NocheColors.lessonGround,
          ),
          findsWidgets,
        );
        expect(find.text(Language.spanish.micWords['ready']!), findsOneWidget);
        expect(find.text('Start call'), findsNothing);
        expect(
          tester.getSize(find.byKey(const Key('call-close'))),
          const Size(48, 48),
        );
        expect(styleOf(tester, '00:00').fontSize, 12);
        expect(styleOf(tester, '00:00').color, CallColors.grey);
        final mic = tester.widget<NocheMic>(find.byType(NocheMic));
        expect(mic.state, NocheMicState.ready);
        expect(
          tester.getSize(find.byKey(const ValueKey('noche_mic_disc'))),
          const Size(NocheSize.mic, NocheSize.mic),
        );
        expect(helpVisible(tester), isFalse);
        expect(find.bySemanticsLabel(RegExp('Call Danny')), findsWidgets);
        handle.dispose();
        // "La casa · about 5 min", grey, 16 px, where Danny's line will be
        expect(styleOf(tester, 'La casa · about 5 min').color, CallColors.grey);
        expect(styleOf(tester, 'La casa · about 5 min').fontSize, 16);
        await w.close(tester);
      },
    );

    for (final phone in [
      Phone.android,
      Phone.iphone,
      Phone.small,
      Phone.side,
    ]) {
      testWidgets(
        'the picture is a whole number of device pixels per art pixel, and the layout is inside the screen with no overlaps: ${phone.name}',
        (tester) async {
          final w = await pump(tester, phone: phone);
          expect(tester.takeException(), isNull);
          final pic = tester.getSize(find.byType(PictureFrame));
          final kx = pic.width * phone.ratio / 196;
          final ky = pic.height * phone.ratio / 104;
          expect((kx - kx.round()).abs(), lessThan(1e-6));
          expect((ky - ky.round()).abs(), lessThan(1e-6));
          expect(kx.round(), ky.round());
          expect(
            kx.round(),
            CallMetrics.pictureScale(
              size: Size(phone.width, phone.height),
              devicePixelRatio: phone.ratio,
            ),
          );
          final screen = Rect.fromLTWH(0, 0, phone.width, phone.height);
          final parts = <String, Rect>{
            'picture': rectOf(tester, find.byType(PictureFrame)),
            'line': rectOf(tester, find.text('La casa · about 5 min')),
            'mic': rectOf(tester, find.byKey(const Key('call-mic-stage'))),
            'x': rectOf(tester, find.byKey(const Key('call-close'))),
            'timer': rectOf(tester, find.text('00:00')),
          };
          parts.forEach((k, r) {
            expect(
              screen.contains(r.topLeft) &&
                  screen.contains(r.bottomRight - const Offset(.01, .01)),
              isTrue,
              reason: '$k $r in ${phone.name}',
            );
          });
          final names = parts.keys.toList();
          for (var i = 0; i < names.length; i++) {
            for (var j = i + 1; j < names.length; j++) {
              final o = parts[names[i]]!.intersect(parts[names[j]]!);
              expect(
                o.width > 1 && o.height > 1,
                isFalse,
                reason: '${names[i]} and ${names[j]} overlap in ${phone.name}',
              );
            }
          }
          await w.close(tester);
        },
      );
    }

    testWidgets(
      'on its side the picture is at the left, the lines and the mic at the right',
      (tester) async {
        final w = await pump(tester, phone: Phone.side);
        final pic = rectOf(tester, find.byType(PictureFrame));
        final mic = rectOf(tester, find.byKey(const Key('call-mic-stage')));
        final line = rectOf(tester, find.text('La casa · about 5 min'));
        expect(pic.left, 16);
        expect(pic.right, lessThan(16 + 196 * 7 / 3 + 1));
        expect(mic.left, greaterThan(pic.right));
        expect(line.left, greaterThan(pic.right));
        await w.close(tester);
      },
    );

    testWidgets(
      'the X before the call closes the screen (back), the call was never started',
      (tester) async {
        final w = await pump(tester);
        await tester.tap(find.byKey(const Key('call-close')));
        await tester.pump();
        expect(w.nav.backs, 1);
        expect(w.call.starts, 0);
        await w.close(tester);
      },
    );
  });

  group('the states of the call', () {
    testWidgets(
      'connecting: shows within 200 ms, single Spanish word Un momento, NocheMic thinking dots pulse when motion is on',
      (tester) async {
        final w = await pump(tester, reduce: false);
        await tapDisc(tester);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.text(Language.spanish.micWords['thinking']!),
          findsOneWidget,
        );
        expect(find.text('Calling…'), findsNothing);
        expect(find.text(SpeakWording.callingPartner('Danny')), findsNothing);
        expect(
          tester.widget<NocheMic>(find.byType(NocheMic)).state,
          NocheMicState.thinking,
        );
        await w.elapse(tester, 200);
        final opacities = <double>{};
        for (var i = 0; i < 8; i++) {
          await w.elapse(tester, 100);
          final dotOpacity = tester.widget<Opacity>(
            find
                .ancestor(
                  of: find.byKey(const ValueKey('noche_mic_thinking_dot_0')),
                  matching: find.byType(Opacity),
                )
                .first,
          );
          opacities.add(double.parse(dotOpacity.opacity.toStringAsFixed(3)));
        }
        expect(opacities.length, greaterThan(3), reason: 'thinking dots pulse');
        expect(helpVisible(tester), isFalse);
        await w.close(tester);
      },
    );

    testWidgets('connecting with motion off: thinking dots stay still', (
      tester,
    ) async {
      final w = await pump(tester, reduce: true);
      await tapDisc(tester);
      await w.elapse(tester, 400);
      expect(find.text(Language.spanish.micWords['thinking']!), findsOneWidget);
      expect(find.text('Calling…'), findsNothing);
      expect(find.text(SpeakWording.callingPartner('Danny')), findsNothing);
      for (var i = 0; i < 3; i++) {
        final dotOpacity = tester.widget<Opacity>(
          find
              .ancestor(
                of: find.byKey(ValueKey('noche_mic_thinking_dot_$i')),
                matching: find.byType(Opacity),
              )
              .first,
        );
        expect(dotOpacity.opacity, 1.0);
      }
      await w.close(tester);
    });

    testWidgets(
      'danny: single Spanish word Escucha, NocheMic theySpeak with 5+5 plum bars; Danny\'s line NocheColors.text 18 px, two lines at most; Help visible, 48 px; the timer 00:00 at the start',
      (tester) async {
        final w = await pump(tester, reduce: false);
        await tapDisc(tester);
        w.call.go('connect');
        await w.elapse(tester, 120);
        expect(
          find.text(Language.spanish.micWords['theySpeak']!),
          findsOneWidget,
        );
        expect(find.text('Danny'), findsNothing);
        expect(find.text('00:00'), findsOneWidget);
        expect(
          tester.widget<NocheMic>(find.byType(NocheMic)).state,
          NocheMicState.theySpeak,
        );
        expect(
          find.byKey(const ValueKey('noche_mic_bars_start')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('noche_mic_bars_end')),
          findsOneWidget,
        );
        final bar = tester.widget<Container>(
          find.descendant(
            of: find.byKey(const ValueKey('noche_mic_bar_start_0')),
            matching: find.byType(Container),
          ),
        );
        expect((bar.decoration! as BoxDecoration).color, NocheColors.other);
        w.call.go('danny1');
        await w.elapse(tester, 200);
        final s = styleOf(tester, '¡Hola! Soy Danny. ¿Cómo estás?');
        expect(s.fontSize, 18);
        expect(s.color, NocheColors.text);
        expect(
          tester
              .widget<Text>(find.text('¡Hola! Soy Danny. ¿Cómo estás?'))
              .maxLines,
          2,
        );
        expect(helpVisible(tester), isTrue);
        expect(tester.getSize(find.byType(NocheOutlineButton)).height, 48);
        await w.close(tester);
      },
    );

    testWidgets('danny with motion off: theySpeak bars stand still', (
      tester,
    ) async {
      final w = await pump(tester, reduce: true);
      await tapDisc(tester);
      w.call.go('connect');
      await w.elapse(tester, 200);
      final before = averageBarHeight(tester, 'start');
      await w.elapse(tester, 400);
      final after = averageBarHeight(tester, 'start');
      expect(after, closeTo(before, 0.001));
      await w.close(tester);
    });

    testWidgets(
      'your turn: NocheMic listening with sky-blue bars that grow as the learner talks; single Spanish word Te escucho; Help 48 px',
      (tester) async {
        final w = await pump(tester);
        await toYourTurn(tester, w);
        expect(
          find.text(Language.spanish.micWords['listening']!),
          findsOneWidget,
        );
        expect(find.text('Your turn'), findsNothing);
        expect(
          tester.widget<NocheMic>(find.byType(NocheMic)).state,
          NocheMicState.listening,
        );
        final bar = tester.widget<Container>(
          find.descendant(
            of: find.byKey(const ValueKey('noche_mic_bar_start_0')),
            matching: find.byType(Container),
          ),
        );
        expect((bar.decoration! as BoxDecoration).color, NocheColors.listening);
        final quietLevel = tester.widget<NocheMic>(find.byType(NocheMic)).level;
        expect(quietLevel, closeTo(0.0, 0.01));
        w.call.go('talk1');
        await w.elapse(tester, 600);
        final talkingLevel = tester
            .widget<NocheMic>(find.byType(NocheMic))
            .level;
        expect(talkingLevel, greaterThan(0.2));
        expect(averageBarHeight(tester, 'start'), greaterThan(14));
        expect(tester.getSize(find.byType(NocheOutlineButton)).height, 48);
        await w.close(tester);
      },
    );

    testWidgets(
      'one moment: NocheMic thinking with three dots, single Spanish word Un momento, no bars; what the app heard in NocheColors.right, 16 px',
      (tester) async {
        final w = await pump(tester);
        await toYourTurn(tester, w);
        w.call.go('talk1');
        await w.elapse(tester, 1200);
        w.call.go('quiet1');
        await w.elapse(tester, 800);
        expect(
          find.text(Language.spanish.micWords['thinking']!),
          findsOneWidget,
        );
        expect(find.text('One moment'), findsNothing);
        expect(
          tester.widget<NocheMic>(find.byType(NocheMic)).state,
          NocheMicState.thinking,
        );
        expect(
          find.byKey(const ValueKey('noche_mic_bars_start')),
          findsNothing,
        );
        for (var i = 0; i < 3; i++) {
          expect(
            find.byKey(ValueKey('noche_mic_thinking_dot_$i')),
            findsOneWidget,
          );
        }
        w.call.go('heard1');
        await w.elapse(tester, 100);
        final s = styleOf(tester, 'Hola. Bien, gracias.');
        expect(s.fontSize, 16);
        expect(s.color, NocheColors.right);
        await w.close(tester);
      },
    );

    testWidgets(
      'show_picture: the picture of the word asked for is shown; an unknown key changes nothing',
      (tester) async {
        final w = await pump(tester);
        final pics = w.services.pictures as FakePictureSource;
        await tapDisc(tester);
        w.call.go('connect');
        await w.elapse(tester, 300);
        w.call.emit(const Tool('show_picture', {'picture': 'zzz'}));
        await w.elapse(tester, 100);
        final shownBefore = pics.shown.length;
        w.call.emit(const Tool('show_picture', {'picture': 'puerta'}));
        await w.elapse(tester, 100);
        expect(pics.shown.length, greaterThan(shownBefore));
        final pair = w.course.pairFor('puerta')!;
        expect(pics.shown.last.cam, pair.yes.cam);
        await w.close(tester);
      },
    );

    testWidgets('Help sends (ayuda), the note says so and goes after 5 s', (
      tester,
    ) async {
      final w = await pump(tester);
      await toYourTurn(tester, w);
      await tester.tap(find.text('Help'));
      await w.elapse(tester, 200);
      expect(w.call.sent, ['(ayuda)']);
      expect(find.text('Danny will say it again, slowly.'), findsOneWidget);
      await w.elapse(tester, 5200);
      expect(find.text('Danny will say it again, slowly.'), findsNothing);
      await w.close(tester);
    });

    testWidgets('the timer counts in mm:ss', (tester) async {
      final w = await pump(tester);
      await toYourTurn(tester, w);
      expect(find.text('00:02'), findsOneWidget);
      await w.elapse(tester, 1000);
      expect(find.text('00:03'), findsOneWidget);
      await w.close(tester);
    });
  });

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

  group('the end', () {
    testWidgets(
      'the X ends a live call with the summary: Call done, N min · M words said, the words as 40-high outline pills, a primary Back to Hablar of at least 48 px that goes back',
      (tester) async {
        final w = await pump(tester);
        await toYourTurn(tester, w);
        w.call.emit(const Heard('Hola. Bien, gracias.'));
        await w.elapse(tester, 100);
        await tester.tap(find.byKey(const Key('call-close')));
        await w.elapse(tester, 200);
        expect(find.text('Call done'), findsOneWidget);
        expect(find.text('1 min · 3 words said'), findsOneWidget);
        for (final word in ['hola', 'gracias', 'bien']) {
          expect(find.text(word), findsOneWidget);
        }
        // each word is a 40-high outline pill with lessonBorder, side by side
        final pill0Finder = find.byKey(const ValueKey('call-done-word-0'));
        final pill1Finder = find.byKey(const ValueKey('call-done-word-1'));
        expect(pill0Finder, findsOneWidget);
        expect(pill1Finder, findsOneWidget);
        final pill0 = tester.widget<Container>(pill0Finder);
        final pill0Dec = pill0.decoration! as BoxDecoration;
        expect(
          (pill0Dec.border! as Border).top.color,
          NocheColors.lessonBorder,
        );
        final r0 = rectOf(tester, pill0Finder);
        final r1 = rectOf(tester, pill1Finder);
        expect(r0.width, lessThan(120));
        expect(r0.height, 40);
        expect((r0.center.dy - r1.center.dy).abs(), lessThan(2));
        expect(find.text('Start call'), findsNothing);
        expect(find.text(Language.spanish.micWords['ready']!), findsNothing);
        expect(find.text('Help'), findsNothing);
        final back = find.byKey(const Key('call-end-back'));
        expect(back, findsOneWidget);
        expect(
          find.widgetWithText(NochePrimaryButton, 'Back to Hablar'),
          findsOneWidget,
        );
        expect(tester.getSize(back).height, greaterThanOrEqualTo(48));
        expect(w.call.ended, isTrue);
        expect(w.nav.backs, 0);
        await tester.tap(back);
        await tester.pump();
        expect(w.nav.backs, 1);
        await w.close(tester);
      },
    );

    testWidgets('the summary fits the screen at every size', (tester) async {
      for (final phone in [
        Phone.android,
        Phone.iphone,
        Phone.small,
        Phone.side,
      ]) {
        final w = await pump(tester, phone: phone);
        await toYourTurn(tester, w);
        w.call.emit(const Heard('Hola. Bien, gracias.'));
        await w.elapse(tester, 100);
        await tester.tap(find.byKey(const Key('call-close')));
        await w.elapse(tester, 100);
        expect(tester.takeException(), isNull, reason: phone.name);
        final back = rectOf(tester, find.byKey(const Key('call-end-back')));
        expect(
          back.bottom,
          lessThanOrEqualTo(phone.height),
          reason: phone.name,
        );
        expect(back.right, lessThanOrEqualTo(phone.width), reason: phone.name);
        await w.close(tester);
      }
    });

    testWidgets(
      'the natural call ends by itself with the summary (the goodbye)',
      (tester) async {
        final w = await pump(tester, stub: const {});
        await tapDisc(tester);
        for (var t = 0; t < 30000; t += 100) {
          await w.elapse(tester, 100);
          if (find.text('Call done').evaluate().isNotEmpty) break;
        }
        expect(find.text('Call done'), findsOneWidget);
        expect(find.text('1 min · 7 words said'), findsOneWidget);
        expect(w.call.sent, ['(fin)']);
        await w.close(tester);
      },
    );

    testWidgets(
      'refused microphone: one plain line, the X (and the timer) stay',
      (tester) async {
        final w = await pump(tester, stub: const {'mic'});
        await tapDisc(tester);
        await w.elapse(tester, 600);
        expect(
          find.text('The microphone is off. Allow it in your browser to call.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('call-close')), findsOneWidget);
        expect(find.text('00:00'), findsOneWidget);
        expect(find.byType(CallMicStage), findsNothing);
        await tester.tap(find.byKey(const Key('call-close')));
        await tester.pump();
        expect(w.nav.backs, 1);
        await w.close(tester);
      },
    );

    testWidgets('failed start: the plain line', (tester) async {
      final w = await pump(tester, stub: const {'fail'});
      await tapDisc(tester);
      await w.elapse(tester, 800);
      expect(
        find.text(
          'The call did not start. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      await w.close(tester);
    });

    testWidgets(
      'leaving the screen in a live call ends the call and counts its minutes',
      (tester) async {
        final w = await pump(tester);
        await toYourTurn(tester, w);
        await tester.pumpWidget(w.app(const SizedBox()));
        expect(w.call.ended, isTrue);
        expect(w.progress.minutes, greaterThan(0));
        await w.close(tester);
      },
    );
  });

  group('T07-26, T07-10, T07-16, T07-06, and I7 CallScreen behaviors', () {
    testWidgets(
      'T07-26: handshake timeout when Connected never arrives shows handshakeTimedOut with Back button and ends session',
      (tester) async {
        Phone.android.use(tester);
        final w = await World.create(
          seed: 'todo',
          stub: const {'manual'},
          reduceMotion: true,
        );
        await tester.pumpWidget(
          w.app(CallScreen(services: w.services, placeId: 'casa')),
        );
        await tester.pump();
        await tapDisc(tester);

        await w.elapse(tester, handshakeTimeoutMs - 100);
        expect(find.text(CallTexts.handshakeTimedOut), findsNothing);
        expect(
          find.text(Language.spanish.micWords['thinking']!),
          findsOneWidget,
        );

        await w.elapse(tester, 150);
        expect(find.text(CallTexts.handshakeTimedOut), findsOneWidget);
        expect(find.byKey(const Key('call-error-back')), findsOneWidget);
        expect(w.call.ended, isTrue);

        await tester.tap(find.byKey(const Key('call-error-back')));
        await tester.pump();
        expect(w.nav.backs, 1);
        await w.close(tester);
      },
    );

    testWidgets(
      'T07-26: handshake timeout when session.start hangs shows handshakeTimedOut and Back button',
      (tester) async {
        Phone.android.use(tester);
        final call = _HangingStartCall();
        final w = await World.create(
          seed: 'todo',
          call: call,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          w.app(CallScreen(services: w.services, placeId: 'casa')),
        );
        await tester.pump();
        await tapDisc(tester);

        await w.elapse(tester, handshakeTimeoutMs + 50);
        expect(find.text(CallTexts.handshakeTimedOut), findsOneWidget);
        expect(find.byKey(const Key('call-error-back')), findsOneWidget);
        expect(call.endCalls, 1);
        await w.close(tester);
      },
    );

    testWidgets(
      'T07-10: empty vocabulary shows noCallWords with Back button and not Check your connection',
      (tester) async {
        Phone.android.use(tester);
        final clock = FakeClock();
        final progress = RecordingProgress(clock: clock);
        final course = _EmptyWordsCourse();
        await course.load();
        course.overrideStories = true;
        for (final id in course.places.first.stories) {
          progress.storyFinished(StoryResult(id: id));
        }
        final call = ScriptedCall(stub: const {'manual'});
        final nav = FakeNavigator();
        final services = fakeServices(
          progress: progress,
          course: course,
          call: call,
          nav: nav,
          clock: clock,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Scaffold(
              body: CallScreen(services: services, placeId: 'casa'),
            ),
          ),
        );
        await tester.pump();
        await tapDisc(tester);
        await tester.pump();

        expect(find.text(CallTexts.noCallWords), findsOneWidget);
        expect(find.textContaining('Check your connection'), findsNothing);
        expect(find.byKey(const Key('call-error-back')), findsOneWidget);
        expect(call.starts, 0);

        await tester.tap(find.byKey(const Key('call-error-back')));
        await tester.pump();
        expect(nav.backs, 1);

        await tester.pumpWidget(const SizedBox());
        call.dispose();
      },
    );

    testWidgets(
      'T07-16: direct CallScreen for locked main call (0 or 10/11 stories) shows calm unlock explanation, hides mic stage, and never starts call',
      (tester) async {
        for (final storiesPlayed in [0, 10]) {
          Phone.android.use(tester);
          final w = await World.create(seed: null, reduceMotion: true);
          for (final id in w.course.places.first.stories.take(storiesPlayed)) {
            w.progress.storyFinished(StoryResult(id: id));
          }
          await tester.pumpWidget(
            w.app(CallScreen(services: w.services, placeId: 'casa')),
          );
          await tester.pump();

          expect(
            find.text(
              SpeakWording.callOpensWhenYouFinish(
                'De visita en la casa',
                'La casa',
              ),
            ),
            findsOneWidget,
          );
          expect(find.byKey(const Key('call-error-back')), findsOneWidget);
          expect(find.text('Back to Hablar'), findsOneWidget);
          expect(find.byType(CallMicStage), findsNothing);
          expect(w.call.starts, 0);

          await tester.tap(find.byKey(const Key('call-error-back')));
          await tester.pump();
          expect(w.nav.backs, 1);
          await w.close(tester);
        }
      },
    );

    testWidgets(
      'T07-16: direct CallScreen for locked short call (cocina_tomar below threshold) shows calm unlock explanation',
      (tester) async {
        Phone.android.use(tester);
        final clock = FakeClock();
        final progress = RecordingProgress(clock: clock);
        final course = _MultiCallScreenCourse();
        await course.load();
        final call = ScriptedCall(stub: const {'manual'});
        final nav = FakeNavigator();
        final services = fakeServices(
          progress: progress,
          course: course,
          call: call,
          nav: nav,
          clock: clock,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Scaffold(
              body: CallScreen(
                services: services,
                placeId: 'cocina',
                callId: 'cocina_tomar',
              ),
            ),
          ),
        );
        await tester.pump();

        final expectedUnlock = checkCallUnlock(
          course: course,
          progress: progress,
          place: course.places.firstWhere((p) => p.id == 'cocina'),
          brief: course.callFor('cocina')!,
        );
        expect(expectedUnlock.unlocked, isFalse);
        expect(
          find.textContaining('¿Qué quieres tomar? opens after story'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('call-error-back')), findsOneWidget);
        expect(find.text('Back to Hablar'), findsOneWidget);
        expect(find.byType(CallMicStage), findsNothing);
        expect(call.starts, 0);

        await tester.pumpWidget(const SizedBox());
        call.dispose();
      },
    );

    testWidgets(
      'T07-06: each live state shows a single Spanish status word with zero English duplicates',
      (tester) async {
        final w = await pump(tester);
        const englishLabels = [
          'Start call',
          'Calling…',
          'Calling Danny',
          'Your turn',
          'One moment',
          'Danny',
        ];
        void expectSingleWord(String expectedSpanish) {
          expect(find.text(expectedSpanish), findsOneWidget);
          for (final eng in englishLabels) {
            expect(find.text(eng), findsNothing, reason: 'No "$eng"');
          }
          for (final otherEs in [
            Language.spanish.micWords['ready']!,
            Language.spanish.micWords['theySpeak']!,
            Language.spanish.micWords['listening']!,
            Language.spanish.micWords['thinking']!,
          ]) {
            if (otherEs != expectedSpanish) {
              expect(find.text(otherEs), findsNothing);
            }
          }
        }

        // idle
        expectSingleWord(Language.spanish.micWords['ready']!);

        // connecting
        await tapDisc(tester);
        await w.elapse(tester, 200);
        expectSingleWord(Language.spanish.micWords['thinking']!);

        // danny
        w.call.go('connect');
        await w.elapse(tester, 200);
        expectSingleWord(Language.spanish.micWords['theySpeak']!);

        // you
        w.call.go('you1');
        await w.elapse(tester, 200);
        expectSingleWord(Language.spanish.micWords['listening']!);

        // proc
        w.call.go('talk1');
        await w.elapse(tester, 400);
        w.call.go('quiet1');
        await w.elapse(tester, 800);
        expectSingleWord(Language.spanish.micWords['thinking']!);

        await w.close(tester);
      },
    );

    testWidgets(
      'I7: calm last-minute warning at 6:00 (360 s) before 7:00 cutoff uses NocheColors.next, zero red, and restores after Help',
      (tester) async {
        final w = await pump(tester, stub: const {'manual', 'nofin'});
        await tapDisc(tester);
        await tester.pump();
        w.call
          ..go('connect')
          ..go('danny1')
          ..go('you1');
        await w.elapse(tester, 100);

        // Advance to 5:59 (359 s total elapsed).
        w.clock.advance(const Duration(seconds: 359));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text(SpeakWording.callLastMinuteNote), findsNothing);
        expect(styleOf(tester, '05:59').color, NocheColors.lessonLabel);

        // Advance 1 s to 6:00 (360 s).
        w.clock.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text('06:00'), findsOneWidget);
        expect(find.text(SpeakWording.callLastMinuteNote), findsOneWidget);
        expect(styleOf(tester, '06:00').color, NocheColors.next);
        expect(_isReddish(styleOf(tester, '06:00').color!), isFalse);

        // Tapping Help shows help note temporarily, then restores the last-minute warning after 5 s.
        await tester.tap(find.text('Help'));
        await w.elapse(tester, 200);
        expect(find.text('Danny will say it again, slowly.'), findsOneWidget);
        expect(find.text(SpeakWording.callLastMinuteNote), findsNothing);

        w.clock.advance(const Duration(milliseconds: 4500));
        await w.elapse(tester, 500, step: 100);
        await tester.pump();
        expect(find.text('Danny will say it again, slowly.'), findsNothing);
        expect(find.text(SpeakWording.callLastMinuteNote), findsOneWidget);

        await w.close(tester);
      },
    );

    testWidgets(
      'I7: 2-minute call shows calm last-minute warning at 3:00 (180 s)',
      (tester) async {
        Phone.android.use(tester);
        final clock = FakeClock();
        final progress = RecordingProgress(clock: clock);
        final course = _MultiCallScreenCourse();
        await course.load();
        for (final id
            in course.places.firstWhere((p) => p.id == 'cocina').stories) {
          progress.storyFinished(StoryResult(id: id));
        }
        final call = ScriptedCall(stub: const {'manual', 'nofin'});
        final services = fakeServices(
          progress: progress,
          course: course,
          call: call,
          nav: FakeNavigator(),
          clock: clock,
          reduceMotion: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Scaffold(
              body: CallScreen(
                services: services,
                placeId: 'cocina',
                callId: 'cocina_tomar',
              ),
            ),
          ),
        );
        await tester.pump();
        await tapDisc(tester);
        await tester.pump();
        call
          ..go('connect')
          ..go('danny1');
        await tester.pump();
        // Advance to 2:59 (179 s)
        clock.advance(const Duration(seconds: 179));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text(SpeakWording.callLastMinuteNote), findsNothing);
        expect(styleOf(tester, '02:59').color, NocheColors.lessonLabel);

        // Advance to 3:00 (180 s = warningAtSeconds for 2-min call)
        clock.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text('03:00'), findsOneWidget);
        expect(find.text(SpeakWording.callLastMinuteNote), findsOneWidget);
        expect(styleOf(tester, '03:00').color, NocheColors.next);

        await tester.pumpWidget(const SizedBox());
        call.dispose();
      },
    );
  });
}

bool _isReddish(Color c) {
  final r = (c.r * 255).round();
  final g = (c.g * 255).round();
  final b = (c.b * 255).round();
  return r > 170 && g < 110 && b < 110;
}

class _HangingStartCall extends ScriptedCall {
  _HangingStartCall() : super(stub: const {'manual'});
  int endCalls = 0;

  @override
  Future<void> start(CallBrief brief, Map<String, String> variables) {
    starts++;
    return Completer<void>().future;
  }

  @override
  Future<void> end() {
    endCalls++;
    return super.end();
  }
}

class _EmptyWordsCourse extends FixtureCourse {
  bool overrideStories = false;

  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (!overrideStories) return super.story(id);
    return const {'place': 'La casa', 'focus_words': <String>[]};
  }
}

class _MultiCallScreenCourse extends FixtureCourse implements CallsCatalog {
  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (places.any((p) => p.id == 'cocina' && p.stories.contains(id))) {
      return const {
        'place': 'La cocina',
        'focus_words': ['agua', 'jugo'],
      };
    }
    return super.story(id);
  }

  final Map<String, List<CallBrief>> _calls = {
    'cocina': [
      CallBrief(
        id: 'cocina_tomar',
        placeId: 'cocina',
        title: '¿Qué quieres tomar?',
        jobEn: 'Say what you want to drink.',
        minutes: 2,
        job: 'Ask for a drink.',
        opening: '¡Hola! ¿Qué quieres tomar?',
        isMain: false,
      ),
      CallBrief(
        id: 'cocina_main',
        placeId: 'cocina',
        title: 'Tengo hambre',
        jobEn: 'Order food.',
        minutes: 5,
        job: 'Order food.',
        opening: '¡Hola! ¿Tienes hambre?',
        isMain: true,
      ),
    ],
  };

  @override
  List<CallBrief> callsFor(String placeId) => _calls[placeId] ?? const [];

  @override
  CallBrief? callFor(String placeId) {
    final list = callsFor(placeId);
    for (final c in list) {
      if (c.isMain) return c;
    }
    return list.isEmpty ? null : list.first;
  }
}
