# Request: the runbook table still gives coqui_ui a contracts row

## What I need

In `coqui/AGENTS.md` (docs lane), the packages table row `| coqui_ui | Flutter | contracts, Flutter | - |` becomes `| coqui_ui | Flutter | Flutter only | - |`. The paragraph "The orchestrator changed two things in the plan's table on Nov 19, 2026. coqui_ui's row was "Flutter only" and is now "contracts, Flutter": ..." must say that coqui_ui's row is "Flutter only" again: it depends on no Coquí package, and `coqui_wiring` depends on `coqui_ui`. The table also has no `coqui_wiring` row although `tool/check_boundaries.dart` has one (`contracts, ui`); add it.

## Why

Order 1096 drops `coqui_contracts` from `coqui_ui`. `tool/check_boundaries.dart` now enforces `coqui_ui -> {}`, so the runbook table is stale.

## What I am using meanwhile

`tool/check_boundaries.dart` and `coqui_ui/AGENTS.md` already state the new row.

## Order and branch

1096 (`lane:wiring_move`), `lane/wiring_move/1096`.
