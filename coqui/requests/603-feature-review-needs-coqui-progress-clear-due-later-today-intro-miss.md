## What I need

In `PalabrasStore._responde` (`coqui_progress`), allow a right `intro: false` answer to clear a same-day `prevDue` (due later today) even when `prevFallos == 0`.

Currently, when a word is missed in a story, `_applyIntro` sets `due = t + 10 min`, `ultima = t`, `n >= 1`, and `fallos = 0`. If the learner then answers that word right in an early same-day Repaso (`answer(..., ok: true, intro: false)`) before the 10 minutes elapse, `_responde` hits:

```dart
if (alreadyGradedToday && ok) {
  if (prevFallos == 0 && (prevDue == 0 || prevDue > t)) return e;
}
```

and returns early with `due` still pointing later today instead of clearing or advancing it.

## Why

Story `#603` aligns Repaso with the Words tab so words due later on the same local calendar date are treated as due today (`intro: false`) rather than extra practice. For Repaso misses (`fallos > 0`), `intro: false` already clears the same-day `due`. For story intro misses (`prevFallos == 0`, `prevDue > t` on the same day), `_responde` leaves the word stuck as due later today even after a right Repaso answer.

## What I am using meanwhile

`feature_review` already passes `intro: false` for all due-today words (due now and due later today). That immediately clears Repaso misses (`fallos > 0`) and will automatically clear story intro misses once `coqui_progress` updates `_responde`.

## Order and branch

#603, `lane/feature_review/603`.
