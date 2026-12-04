# Request: Implement `StreakDayProgressStore` in `FakeProgressStore`

## What I need

In `coqui/packages/core/coqui_testing/`, make `FakeProgressStore` (`lib/src/fake_progress.dart`) implement `StreakDayProgressStore`:

- `addLearningMinutes(m)` adds `m` to the total and to today's minutes. It never marks a streak day.
- `recordStreakDay()` marks today as a streak day and adds no minutes. A second call on the same day changes nothing.

`addMinutes` (around line 422) keeps adding the minutes and marking the day.

## Why

Story #793 adds `StreakDayProgressStore` to `coqui_contracts`. A feature test that runs on the fake needs to see the two acts apart, as the real store will.

## What I am using meanwhile

The `ProgressStore` extension falls back to `addMinutes(m)` and `addMinutes(0)` on the fake.

## Order and branch

#793, `contracts/793`.
