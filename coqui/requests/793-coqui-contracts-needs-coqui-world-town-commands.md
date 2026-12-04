# Request: Handle `CompleteStop`, `PayExpense` and `SchedulePlan` in `TownWorldEngine.dispatch`

## What I need

In `coqui/packages/core/coqui_world/`, replace the no-op arm in `TownWorldEngine.dispatch` (`lib/src/town_world_engine.dart`, answering `town_command_not_wired` for `CompleteStop() || PayExpense() || SchedulePlan()`) with real handling:

- `CompleteStop` calls `completeStop` with the same three fields.
- `PayExpense` calls `payExpense` with the same four fields.
- `SchedulePlan` calls `schedulePlan` and answers `TownPlanScheduledEvent(plan: plan)`.

`schedulePlan` throws `ArgumentError` for an unknown building and for a day below 1. `dispatch` must not throw for bad input. It must answer those two cases with a `TownNoOpEvent` that has a reason.

A repeated plan id should not add a second plan.

A negative `rewardMoney` on `CompleteStop` must never take money away. `completeStop` ignores it today; keep that, with a test.

`payExpense` already answers `invalid_amount` for an amount of 0 or less.

A blank `expenseId`, `wordId` or `buildingId` must get a `TownNoOpEvent` with a reason.

Add tests for each command, including the case where the command discovers a pass-out (the clock sync inside `dispatch` already returns the pass-out event first).

## Why

Story #793 adds the three commands and the `TownPlanScheduledEvent` to `coqui_contracts`, so `feature_town` can send them through `TownEngine.dispatch`. The `TownWorldEngine` methods exist, but the commands only reach them with this change.

## What I am using meanwhile

A no-op arm in `TownWorldEngine.dispatch` that answers `TownNoOpEvent(reason: 'town_command_not_wired')`. The `tool/dev_main.dart` arm in `feature_town` is also a no-op today. Once `coqui_world` handles the commands, `feature_town` can dispatch them.

## Order and branch

#793, `contracts/793`.
