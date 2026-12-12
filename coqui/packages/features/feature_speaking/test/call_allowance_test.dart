import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/call_rig.dart';

void main() {
  test('local month boundary splits a live call and reload preserves the new balance', () async {
    final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 10});
    final store = FakeKeyValueStore();
    final clock = FakeClock(
      DateTime(2026, 12, 31, 23, 59, 30).millisecondsSinceEpoch,
    );
    final meter = CallMinutes(plan, clock, store);
    final start = clock.now;
    expect(meter.untilRefill, const Duration(seconds: 30));
    clock.advance(const Duration(seconds: 55));
    meter.spend(start, clock.now);
    expect(meter.remainingAt(start), 570000);
    expect(meter.remainingMs, 575000);
    await Future<void>.value();
    await pumpEventQueue();
    expect(CallMinutes(plan, clock, store).remainingMs, 575000);
    plan.dispose();
  });

  testWidgets(
    'only connected time counts, through seven minutes to the last second',
    (tester) async {
      final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 9});
      final rig = await CallRig.create(stub: {'manual', 'nofin'});
      final meter = CallMinutes(plan, rig.clock, FakeKeyValueStore());
      CallController makeCall() => CallController(
        session: rig.call,
        clock: rig.clock,
        course: rig.course,
        progress: rig.progress,
        placeId: 'casa',
        entitlements: plan,
        minutes: meter,
      )..open();
      final c = makeCall();
      unawaited(c.start());
      await tester.pump();
      rig.clock.advance(const Duration(seconds: 12));
      c.tick();
      expect(meter.remainingMs, 540000);
      rig.call.go('connect');
      await tester.pump();
      void runSeconds(int seconds) {
        for (var i = 0; i < seconds; i++) {
          rig.clock.advance(const Duration(seconds: 1));
          c.tick();
        }
      }

      expect(rig.call.variables!['minutes'], '5');
      runSeconds(480);
      expect(meter.displayMinutes, 1);
      expect(rig.call.sent, isEmpty);
      expect(c.state, CallState.danny);
      runSeconds(50);
      final tooShort = makeCall();
      expect(tooShort.available, isFalse);
      tooShort.dispose();
      expect(meter.canStart, isFalse);
      expect(rig.call.sent, [CallTexts.sendEnd]);
      runSeconds(10);
      expect(c.state, CallState.done);
      expect(meter.displayMinutes, 0);
      expect(rig.call.ended, isTrue);
      c.dispose();
      expect(rig.progress.minutes, 9);
      final blocked = makeCall();
      expect(blocked.state, CallState.err);
      await blocked.start();
      expect(rig.call.starts, 1);
      blocked.dispose();
      rig.clock.advance(meter.untilRefill);
      expect(meter.displayMinutes, 9);
      final renewed = makeCall();
      expect(renewed.available, isTrue);
      renewed.dispose();
      rig.dispose();
      plan.dispose();
    },
  );

  testWidgets(
    'no per-day call count, partial minutes add up across calls and exits',
    (tester) async {
      final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 2});
      final clock = FakeClock();
      final meter = CallMinutes(plan, clock, FakeKeyValueStore());
      for (var i = 0; i < 4; i++) {
        final rig = await CallRig.create(stub: {'manual'});
        final c = CallController(
          session: rig.call,
          clock: clock,
          course: rig.course,
          progress: rig.progress,
          placeId: 'casa',
          entitlements: plan,
          minutes: meter,
        )..open();
        unawaited(c.start());
        await tester.pump();
        rig.call.go('connect');
        await tester.pump();
        for (var second = 0; second < 15; second++) {
          clock.advance(const Duration(seconds: 1));
          c.tick();
        }
        clock.advance(const Duration(milliseconds: 500));
        if (i.isEven) {
          c.closeX();
        } else {
          c.pageHide();
        }
        c.dispose();
        rig.dispose();
      }
      expect(meter.remainingMs, 58000);
      plan.dispose();
    },
  );

  testWidgets(
    'silence prompts one repeat, echoes and nonanswers do not grade, Help cannot double-grade',
    (tester) async {
      final rig = await CallRig.create(stub: {'manual'});
      for (final word in ['agua', 'jugo']) {
        rig.progress.put(
          WordRecord(w: word, primera: 1, ear: SkillRecord(etapa: 3, due: 1)),
        );
      }
      final c = rig.controller..open();
      unawaited(c.start());
      await tester.pump();
      rig.call.go('connect');
      await tester.pump();
      rig.call.emit(const AgentLine('¿Quieres agua?'));
      rig.call.emit(const Mode('listening'));
      await tester.pump();
      rig.clock.advance(const Duration(seconds: 8));
      c.tick();
      rig.call.emit(const Heard(CallTexts.sendHelp));
      rig.call.emit(const Heard('...'));
      await tester.pump();
      rig.clock.advance(const Duration(seconds: 8));
      c.tick();
      expect(rig.call.sent, [CallTexts.sendHelp]);
      expect(rig.progress.answers, isEmpty);
      expect(c.helped, isEmpty);
      rig.call.emit(const Heard('Quiero agua.'));
      rig.call.emit(const AgentLine('¿Agua o jugo?'));
      await tester.pump();
      c.help();
      rig.call.emit(const AgentLine('¿Jugo?'));
      rig.call.emit(const Heard('Sí'));
      await tester.pump();
      expect(rig.progress.answers.where((a) => a[1] == 'ear'), [
        ['agua', 'ear', true, null],
        ['jugo', 'ear', false, null],
      ]);
      expect(c.helped, ['jugo']);
      expect(c.said, unorderedEquals(['quiero', 'agua', 'sí']));
      c.closeX();
      rig.dispose();
    },
  );

  testWidgets('an unset allowance keeps the release safety limit', (
    tester,
  ) async {
    final rig = await CallRig.create(stub: {'manual', 'nofin'});
    final c = rig.controller..open();
    unawaited(c.start());
    await tester.pump();
    rig.call.go('connect');
    await tester.pump();
    rig.clock.advance(const Duration(seconds: 419));
    c.tick();
    expect(c.state, isNot(CallState.done));
    expect(rig.call.sent, [CallTexts.sendEnd]);
    rig.clock.advance(const Duration(seconds: 1));
    c.tick();
    expect(c.state, CallState.done);
    expect(rig.call.ended, isTrue);
    rig.dispose();
  });

  testWidgets('suspension gaps are dropped on ticks and on exit', (
    tester,
  ) async {
    final plan = FakeEntitlements(minutes: {Plan.courseAndCalls: 5});
    final rig = await CallRig.create(stub: {'manual'});
    final meter = CallMinutes(plan, rig.clock, null);
    final c = CallController(
      session: rig.call,
      clock: rig.clock,
      course: rig.course,
      progress: rig.progress,
      placeId: 'casa',
      entitlements: plan,
      minutes: meter,
    )..open();
    unawaited(c.start());
    await tester.pump();
    rig.call.go('connect');
    await tester.pump();
    rig.clock.advance(const Duration(hours: 1));
    c.tick();
    expect(meter.remainingMs, 298000);
    rig.clock.advance(const Duration(hours: 1));
    c.closeX();
    expect(meter.remainingMs, 296000);
    expect(rig.progress.minutes, closeTo(4 / 60, .001));
    c.dispose();
    rig.dispose();
    plan.dispose();
  });

  test(
    'placement requires all skills at A1 or higher, even with a legacy log',
    () {
      final p = FakeProgressStore()..presume([], [], []);
      for (final skill in CheckSkill.values) {
        p.saveSkillCheckResult(
          SkillCheckResult.fromSielePoints(
            skill: skill,
            points: skill == CheckSkill.speaking ? 0 : 55,
            completedAtMs: 1,
          ),
        );
        expect(CallPlan.read(p).open, isFalse);
      }
      expect(p.checkPlacementStage, CheckLevel.a1);
      p.saveSkillCheckResult(
        SkillCheckResult.fromSielePoints(
          skill: CheckSkill.speaking,
          points: 55,
          completedAtMs: 2,
        ),
      );
      expect(CallPlan.read(p).open, isTrue);
    },
  );

  testWidgets('a direct link cannot consume a stale or mismatched tap', (
    tester,
  ) async {
    final rig = await CallRig.create();
    final s = rig.services();
    const route = CallRoute('casa');
    expect(CallLaunch.take(s, route), isFalse);
    CallLaunch.request(s, route);
    expect(CallLaunch.take(s, const CallRoute('otro')), isFalse);
    CallLaunch.request(s, route);
    rig.clock.advance(const Duration(seconds: 8));
    expect(CallLaunch.take(s, route), isFalse);
    rig.dispose();
  });
}
