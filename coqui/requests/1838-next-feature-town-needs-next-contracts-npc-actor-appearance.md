# 1838: next-feature-town needs next-contracts: npc actors may carry an appearance

## What I need

In `coqui-next/packages/core/contracts/src/town-stage.ts`, `validateTownStageSnapshot` must stop reporting `npc actor "<id>" has an appearance` (lines 293-295 on main at db8453f37). A player actor must still have an appearance. The doc comment on `TownStageActorView.appearance` (line 46) should say: required for the player; optional for npcs, used when the scene has no authored anchor for that npc. `TOWN_STAGE_CONTRACT_VERSION` stays the same because the rule only gets looser. Tracked as story #1839 (lane:next-contracts).

## Why

Story #1838 (FH05) puts `pack.npcs[npcId].appearance` on every npc actor in `coqui-next/packages/features/town/src/stage-snapshot.ts`. That way `@coqui/town-stage` (`resolveActorModelSpec`, `stage-helpers.ts:259-276`) loads a visiting family member's real GLB in rooms with no static anchor for them. Today `validatedSnapshot` (`stage-helpers.ts:99-103`) throws on the contract problem, so doing #1838 before this change would break every room with a family member in it.

## What I am using meanwhile

Nothing. npc actors keep `appearance: null` and still show the fallback figure in rooms without an anchor. #1838 waits on #1839.

## Order and branch

Order 1838, branch `lane/next-feature-town/1838`. Unblocks #1838 once #1839 is merged.
