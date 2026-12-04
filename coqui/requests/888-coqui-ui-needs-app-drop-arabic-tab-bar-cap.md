# coqui_ui needs app: drop the Arabic tab bar cap

## What I need

In `coqui/app/lib/src/shell.dart`, remove `_arabicBarMaxTextScale` and the `MediaQuery.withClampedTextScaling` around
`NocheTabBar`.

## Why

`NocheTabBar` now caps its own label scale (one scale for all five labels, and for Arabic also to fit the column), so the
shell's cap is no longer needed.

## What I am using meanwhile

The shell's 1.3 cap stays. It is harmless: the bar's own Arabic cap is 1.25 at most, which is lower.

## Order and branch

888, `lane/coqui_ui/888`. The change in the shell is a separate story in the app lane.
