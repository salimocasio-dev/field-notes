# Request: Implement `StreakDayProgressStore` in `PalabrasStore`

## What I need

In `coqui/packages/core/coqui_progress/`, make `PalabrasStore` implement `StreakDayProgressStore` in the legacy mode and in the multi-language mode, using the study calendar:

- `addLearningMinutes(m)` adds `m` to the total and to today's minutes. It never marks a streak day.
- `recordStreakDay()` marks today as a streak day and adds no minutes. A second call on the same day changes nothing. In the multi-language mode the streak is shared across languages.

`addMinutes` keeps its behaviour for old callers: it adds the minutes and marks the day. This applies to `addMinutes` in `lib/src/palabras_store.dart` (around line 909) and in `lib/src/shared_progress.dart` (around line 209).

The store also marks days in two other places:

- `storyFinished` (around line 685: `recordDayActivity` with `increment: true`, or `_dias` in the legacy mode).
- `_finishPresume` (around line 810: `recordDayActivity`, or `_dias` in the legacy mode), reached from `presume` and `presumeSpread`.

Salim's rule: "a streak is met when you meet all your needs in the game, you minute goal is met when you do all your minutes."

## Order

Do it in this order, so no learner's streak stops in between:

1. The store gets `StreakDayProgressStore`.
2. Town calls `recordStreakDay()` when the day's needs are met, and the features move to `addLearningMinutes`.
3. Only then do the old day marks go (in `addMinutes`, `storyFinished` and `_finishPresume`).

## Why

Story #793 adds `StreakDayProgressStore` to `coqui_contracts`. Today minutes and streak days are one act, so a streak cannot follow the rule above.

## What I am using meanwhile

The `ProgressStore` extension falls back to `addMinutes(m)` for `addLearningMinutes` and to `addMinutes(0)` for `recordStreakDay`. On a store without the capability this marks the day, as it does today.

## Order and branch

#793, `contracts/793`.
