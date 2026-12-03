## What I need

Update the `minutesOn(DateTime day)` documentation on `LanguageProgressStore`, the `LanguageProgress` extension, and `ProgressStoreCollection`. The date is the store's calendar date containing the supplied instant. Production defaults to the device's local calendar and accepts an explicit fixed UTC offset. Callers selecting a local date can pass a locally constructed `DateTime`.

## Why

Daily minutes and streaks now roll over on the learner's civil date. The current contract tells consumers to pass UTC midnight, which can select the prior day west of UTC.

## What I am using meanwhile

The concrete stores project the supplied instant onto their calendar. The method signatures stay the same.

## Order and branch

#794, `lane/coqui_progress/794`.
