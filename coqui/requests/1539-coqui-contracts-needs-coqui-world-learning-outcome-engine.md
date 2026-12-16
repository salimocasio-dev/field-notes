## What I need

`TownWorldEngine` declares `implements LearningOutcomeTownEngine` (its existing `recordLearningOutcome` already matches the signature) and adds `@override`, so callers holding a `TownEngine` reach it through the `TownEngineLearningOutcome` extension instead of getting false.

## Why

#1539 adds the capability for #1522; feature_town (#1527) sends validated scripted results through a `TownEngine`.

## What I am using meanwhile

Nothing in coqui_contracts; the extension returns false for engines that do not implement it.

## Order and branch

#1539, `lane/coqui_contracts/1539`.
