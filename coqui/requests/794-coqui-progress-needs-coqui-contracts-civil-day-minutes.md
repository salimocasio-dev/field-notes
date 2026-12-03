## What I need

Update the `minutesOn(DateTime day)` documentation on `LanguageProgressStore`, the `LanguageProgress` extension, and `ProgressStoreCollection`. The argument's year, month, and day select the stored date label. Its time and UTC flag are ignored. Callers select the date in the intended study calendar first, then may pass `DateTime.utc(y, m, d)` or a local `DateTime` with those fields.

## Why

Daily minutes and streaks roll over on the learner's civil date. The current wording describes an instant in UTC, which can lead callers to derive a date label from the wrong calendar when choosing which day to show.

## What I am using meanwhile

The concrete stores use the supplied calendar fields for lookups and project clock instants onto the configured calendar for writes and retention.

## Order and branch

#794, `lane/coqui_progress/794`.
