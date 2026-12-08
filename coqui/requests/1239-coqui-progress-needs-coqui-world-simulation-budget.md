## What I need

Please diagnose the four-bot 30-day simulation in `coqui_world/test/sim_30_days_test.dart` and restore its existing under-2,000 ms budget on Chrome CI. Keep the acceptance target and the coverage of all four bots and all 30 days.

## Why

#1239 requires green Coquí CI. On `e3f5afb`, the simulation took 2,331 ms and 2,123 ms across two Chrome CI attempts. The other 131 Chrome tests passed each time. The same assertion failed at 2,226 ms on base commit `63916b25`. The timed simulation does not call either backup validator changed by #1239.

- [Branch CI, attempt 1](https://github.com/salimocasio-dev/field-notes/actions/runs/48127759297/attempts/1)
- [Branch CI, attempt 2](https://github.com/salimocasio-dev/field-notes/actions/runs/48127759297/attempts/2)
- [Base CI](https://github.com/salimocasio-dev/field-notes/actions/runs/48118204318)

## What I am using meanwhile

The `coqui_progress` package tests pass on VM and Chrome. The local Chrome simulation passed at 1,902 ms. [PR #1250](https://github.com/salimocasio-dev/field-notes/pull/1250) awaits green CI.

## Order and branch

[#1239](https://github.com/salimocasio-dev/field-notes/issues/1239), `lane/coqui_progress/1239`.
