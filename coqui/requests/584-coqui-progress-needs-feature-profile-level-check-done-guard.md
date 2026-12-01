# coqui_progress needs feature_profile: guard level-check done suffix on historias

## What I need

In `coqui/packages/features/feature_profile/lib/src/yo_screen.dart` (around line 236), check `levelResult != null && levelResult['historias'] != null` (instead of `levelResult != null`) when choosing between `meLevelCheckDoneSuffix(...)` and `yoLevelCheckNotDone`:

```dart
final levelSuffix = levelResult != null && levelResult['historias'] != null
    ? meLevelCheckDoneSuffix(...)
    : yoLevelCheckNotDone;
```

## Why

Now that `PalabrasStore.levelResult` always contains `{'cefr': 'A1'}` from the first run (even before the learner takes the placement level check), checking only `levelResult != null` causes `yo_screen.dart` to render `"Done: undefined stories skipped."` instead of `"Covers the stories built so far."` (`yoLevelCheckNotDone`).

## What I am using meanwhile

`PalabrasStore` stores `{'cefr': 'A1'}` in `db.nivel` without fabricating `'historias'` (which would falsely display `"Done: 0 stories skipped."`).

## Order and branch

Order 584, branch `lane/coqui_progress/584`.
