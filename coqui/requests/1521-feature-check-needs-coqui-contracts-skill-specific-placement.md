## What I need

A progress contract for spreading Level Check word presumptions separately for reading (`Skill.read`) and speaking (`Skill.mouth`). It needs an explicit skill, a word batch, the injected RNG, and a day range. It must preserve existing evidence and schedules, pending session rechecks, and every other skill on the word. A speaking presumption can schedule a check. Only a successful spoken answer heard and graded by the app can award spoken mastery.

## Why

#1521 asks for skill-specific word placement. The Level Check keeps separate reading, listening, and speaking levels, so each needs its own word placement ceiling. The current `ProgressStore.presumeSpread` contract schedules listening only.

## What I am using meanwhile

`ProgressStore.presumeSpread` seeds untouched listening records using the kept listening level. The result screen describes listening placement.

## Order and branch

#1521, `lane/feature_check/1521`.
