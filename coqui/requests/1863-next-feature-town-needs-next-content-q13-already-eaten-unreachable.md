# Request: the q13 "already eaten" branch can never be reached

## What I need

In `coqui-next/packages/core/content/quests/family_house/q13.json`, the step `q13NeedHungry_alreadyEaten` requires `kitchenGuineo == eaten`. The content lane should either fix that condition (or the state it reads) so the branch can happen, or remove the step.

## Why

The step before it, `q13WashHands`, always sets `kitchenGuineo` to `on_table`. Nothing sets it to `eaten` before `q13NeedHungry` runs, so the "already eaten" step can never be reached by any learner. It is dead story content that the tests have to skip.

## What I am using meanwhile

The feature-town playthrough test lists `q13NeedHungry_alreadyEaten` as an unreachable step (`UNREACHABLE_STEPS`) and checks every other step of the sixteen quests. Nothing in the app is changed because of this.

## Order and branch

This is a content change in `coqui-next/packages/core/content`, so it belongs to the content lane and does not block story #1863. When it lands, the feature-town test can drop the step from its unreachable list (or the step disappears with the removal). The content lane picks its own branch.
