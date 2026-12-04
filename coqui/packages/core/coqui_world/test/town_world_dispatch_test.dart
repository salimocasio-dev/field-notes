import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

void main() {
  test(
    'CompleteStop forwards need and reward options and emits once',
    () async {
      final (:clock, :progress, :engine) = mkEnv(money: 20);
      dueWord(progress, clock, 'pan');
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.high);
      final events = <TownEvent>[];
      final sub = engine.events.listen(events.add);
      addTearDown(sub.cancel);

      final rewarded = engine.dispatch(
        const CompleteStop(
          clearedNeedArea: NeedArea.hungry,
          rewardMoney: 5,
          countsAsNeed: false,
        ),
      );
      expect(
        rewarded,
        const TownDayAdvancedEvent(
          townDay: 1,
          timeBlock: TownTimeBlock.midday,
          passedOut: false,
        ),
      );
      expect(engine.state.timeBlock, TownTimeBlock.midday);
      expect(engine.state.money, 25);
      expect(engine.needsClearedToday, 0);

      final negativeReward = engine.dispatch(
        const CompleteStop(clearedNeedArea: NeedArea.hungry, rewardMoney: -10),
      );
      expect(
        negativeReward,
        const TownDayAdvancedEvent(
          townDay: 1,
          timeBlock: TownTimeBlock.afternoon,
          passedOut: false,
        ),
      );
      expect(engine.state.timeBlock, TownTimeBlock.afternoon);
      expect(engine.state.money, 25);
      expect(engine.needsClearedToday, 1);
      await Future<void>.delayed(Duration.zero);
      expect(events, [rewarded, negativeReward]);
    },
  );

  group('PayExpense', () {
    test('pays once, credits the need and honors the clock option', () async {
      final (:clock, :progress, :engine) = mkEnv(money: 20);
      dueWord(progress, clock, 'pan');
      engine.syncClock();
      expect(engine.state.areaNeeds[NeedArea.hungry], NeedSeverity.high);
      final events = <TownEvent>[];
      final sub = engine.events.listen(events.add);
      addTearDown(sub.cancel);

      const expense = PayExpense(
        ' bill ',
        amount: 5,
        clearedNeedArea: NeedArea.hungry,
        advanceTownClock: false,
      );
      final paid = engine.dispatch(expense);
      expect(
        paid,
        const TownInventoryChangedEvent(
          itemId: ' bill ',
          money: 15,
          placed: false,
        ),
      );
      expect(engine.state.money, 15);
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(engine.needsClearedToday, 1);

      final state = engine.state;
      final save = engine.exportSave();
      final duplicate = engine.dispatch(expense);
      expect(duplicate, const TownNoOpEvent(reason: 'already_paid'));
      expect(engine.state, state);
      expect(engine.exportSave(), save);

      final next = engine.dispatch(const PayExpense('rent', amount: 10));
      expect(
        next,
        const TownInventoryChangedEvent(
          itemId: 'rent',
          money: 5,
          placed: false,
        ),
      );
      expect(engine.state.money, 5);
      expect(engine.state.timeBlock, TownTimeBlock.midday);
      expect(engine.needsClearedToday, 1);
      await Future<void>.delayed(Duration.zero);
      expect(events, [paid, duplicate, next]);
    });

    for (final (command, reason) in const [
      (PayExpense(' \t', amount: 5), 'blank_expense_id'),
      (PayExpense('bill', amount: 0), 'invalid_amount'),
      (PayExpense('bill', amount: -5), 'invalid_amount'),
      (PayExpense('bill', amount: 21), 'insufficient_funds'),
    ]) {
      test(
        'rejects ${command.amount} for "${command.expenseId}" as $reason',
        () {
          final engine = mkEnv(money: 20).engine;
          final state = engine.state;
          final save = engine.exportSave();

          expect(engine.dispatch(command), TownNoOpEvent(reason: reason));
          expect(engine.state, state);
          expect(engine.exportSave(), save);
        },
      );
    }
  });

  group('SchedulePlan', () {
    test(
      'preserves supplied fields, emits once and rejects the same ID',
      () async {
        final engine = mkEnv().engine;
        final events = <TownEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        const accepted = TownPlan(
          id: ' reminder ',
          wordId: ' pan ',
          buildingId: 'colmado',
          townDay: 4,
          timeBlock: TownTimeBlock.evening,
        );
        final result = engine.dispatch(
          const SchedulePlan(
            wordId: ' pan ',
            buildingId: 'colmado',
            kind: TownPlanKind.recurring,
            townDay: 4,
            timeBlock: TownTimeBlock.evening,
            id: ' reminder ',
          ),
        );
        expect(result, const TownPlanScheduledEvent(plan: accepted));
        expect(engine.state.activePlans, [accepted]);

        final state = engine.state;
        final save = engine.exportSave();
        final duplicate = engine.dispatch(
          const SchedulePlan(
            wordId: 'pollo',
            buildingId: 'home',
            id: ' reminder ',
          ),
        );
        expect(duplicate, const TownNoOpEvent(reason: 'duplicate_plan_id'));
        expect(engine.state, state);
        expect(engine.exportSave(), save);
        await Future<void>.delayed(Duration.zero);
        expect(events, [result, duplicate]);
      },
    );

    for (final (command, reason) in const [
      (SchedulePlan(wordId: ' \t', buildingId: 'home'), 'blank_word_id'),
      (SchedulePlan(wordId: 'pan', buildingId: ' \n'), 'blank_building_id'),
      (SchedulePlan(wordId: 'pan', buildingId: 'absent'), 'unknown_building'),
      (
        SchedulePlan(wordId: 'pan', buildingId: 'home', townDay: 0),
        'invalid_town_day',
      ),
      (
        SchedulePlan(
          wordId: 'pan',
          buildingId: 'home',
          townDay: -1,
          timeBlock: TownTimeBlock.night,
        ),
        'invalid_town_day',
      ),
      (
        SchedulePlan(wordId: 'pan', buildingId: 'home', id: ' \t'),
        'blank_plan_id',
      ),
    ]) {
      test('rejects $command as $reason', () {
        final engine = mkEnv().engine;
        final state = engine.state;
        final save = engine.exportSave();

        expect(engine.dispatch(command), TownNoOpEvent(reason: reason));
        expect(engine.state, state);
        expect(engine.exportSave(), save);
      });
    }

    test('regular and recurring allocated IDs skip explicit active IDs', () {
      final engine = mkEnv().engine;
      for (final id in ['plan_1', 'plan_3']) {
        final event = engine.dispatch(
          SchedulePlan(wordId: 'pollo', buildingId: 'home', townDay: 5, id: id),
        );
        expect(event, isA<TownPlanScheduledEvent>());
      }

      final event = engine.dispatch(
        const SchedulePlan(
          wordId: 'pan',
          buildingId: 'home',
          kind: TownPlanKind.recurring,
          townDay: 1,
          timeBlock: TownTimeBlock.midday,
        ),
      );
      expect(
        event,
        const TownPlanScheduledEvent(
          plan: TownPlan(
            id: 'plan_2',
            wordId: 'pan',
            buildingId: 'home',
            townDay: 1,
            timeBlock: TownTimeBlock.midday,
          ),
        ),
      );

      engine.dispatch(const CompleteStop());
      expect(engine.lastResolvedPlans.single.plan.id, 'plan_2');
      expect(engine.state.activePlans.map((plan) => plan.id), [
        'plan_1',
        'plan_3',
        'plan_4',
      ]);
      expect(engine.state.activePlans.last.townDay, 2);
      expect(engine.state.activePlans.last.timeBlock, TownTimeBlock.midday);
      expect(
        engine.schedulePlan(wordId: 'pan', buildingId: 'home').id,
        'plan_5',
      );
    });
  });

  group('pass-out discovered by dispatch', () {
    for (final command in const [
      CompleteStop(clearedNeedArea: NeedArea.hungry, rewardMoney: 5),
      PayExpense('bill', amount: 5, clearedNeedArea: NeedArea.hungry),
      SchedulePlan(wordId: 'pan', buildingId: 'home'),
    ]) {
      test('$command emits only the pass-out and skips the action', () async {
        final (:clock, :progress, :engine) = mkEnv(money: 20);
        engine.dispatch(const TravelTo('colmado'));
        engine.recordWordMet('pan');
        progress.answer('pan', Skill.ear, ok: true, intro: true);
        // One day until the word is due, then six missed days.
        clock.advanceDays(7);
        final events = <TownEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        final event = engine.dispatch(command);
        expect(
          event,
          const TownDayAdvancedEvent(
            townDay: 2,
            timeBlock: TownTimeBlock.morning,
            passedOut: true,
          ),
        );
        expect(engine.state.currentBuildingId, 'home');
        expect(engine.state.timeBlock, TownTimeBlock.morning);
        expect(engine.state.money, 20);
        expect(engine.needsClearedToday, 0);
        expect(engine.state.activePlans, isEmpty);
        expect(engine.exportSave().worldFlags['world.paidExpenses'], isEmpty);
        await Future<void>.delayed(Duration.zero);
        expect(events, [event]);
      });
    }
  });
}
