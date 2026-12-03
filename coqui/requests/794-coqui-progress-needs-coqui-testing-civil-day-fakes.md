## What I need

Update the daily activity, `minutesOn`, and streak calculations in `FakeProgressStore` to use the fake clock's local civil dates. Keep yesterday's consecutive streak visible before today's activity. When a fake provides language visibility for stored check records, count valid completed results, checkpoints, and stage exams.

## Why

The fake's UTC keys and today-only streak can mask profile regressions near midnight and on mornings before the first activity.

## What I am using meanwhile

Progress-package tests run the production stores with an in-memory key-value store and an injected clock under UTC and America/New_York.

## Order and branch

#794, `lane/coqui_progress/794`.
