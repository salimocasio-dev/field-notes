# Prune the Town rows from the tap baseline

## What I need

Remove the 45 Town rows from `e2e/acceptance/test/tap-baseline.json` (the `Town · front`, `Town · house map` and `Town · after reload` rows for the Room targets buttons, 32 px tall). You may also add a journey step that opens the room-targets sheet and checks its rows are at least 48 px tall.

## Why

M38 #1609 listed these as undersized in `1609-next-e2e-needs-next-feature-town-room-target-touch-size` (now fulfilled and deleted). In #1792 the always-visible chip row is gone. The targets live behind one 48 × 48 button (`Room targets`) that opens a sheet, and each row in the sheet is at least 48 px tall. A baseline row that no longer exists should not stay in the file.

## What I am using meanwhile

Nothing. The audit matches each measured control to a baseline row and does not fail for rows that are missing, so the stale rows are harmless until pruned.

## Order and branch

M38 #1609 follow-up, from #1792, `lane/next-feature-town/1792`. Small.
