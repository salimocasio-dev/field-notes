## What I need

In #1845, use `activeFamilyHouseDoorTarget(context, state)` from `@coqui/world` for `LocalFamilyHouseRunner.view().doorTarget`. Pass patio entropy when the action is the matching final door hop into the patio on `q12GoPatio` in `task` phase and no draw is stored, including while beats are pending. Attribute teaching and checks to `houseQuestNumber(result.actionStep ?? previous.step)` in the local runner's ledger.

## Why

#1844 makes the world reducer accept progress-making taps during pending audio. The local runner needs the shared door target for same-room prompts, the patio draw on a fast arrival, and the action's originating quest when settling crossed a quest boundary.

## What I am using meanwhile

`FamilyHouseSession` uses the shared door target, passes patio entropy on the eligible hop, and records the action's quest in the ledger. The world tests exercise those behaviors directly.

## Order and branch

#1844, `lane/next-world/1844`. Requested for #1845 in `lane:next-feature-town`.
