# Request: the fake Town stage also implements Town actions

## What I need

`FakeTownStage` in `@coqui/testing` also implements `TownStageActions` from `@coqui/contracts` (#1732):

- `townActionSupport`, settable by the test.
- `startAction` answers with `townActionRejection`, plus a `createTownActionLedger` for `duplicateAction`, `actorBusy` and `propBusy`.
- Test helpers that emit contact, holding and ended events through the ledger.
- `cancelAction` and `releaseAction` that follow the contract in `town-actions.ts`.
- `dispose()` ends every running action `disposed`.
- A recorded list of the action requests it received.

## Why

#1735 (the stage) and #1737 (the feature) test against the fake.

## What I am using meanwhile

Tests can build a small local fake from `createTownActionLedger`.

## Order and branch

After #1732 merges. A `lane/next-testing/<n>` story.
