## What I need

In `@coqui/app`, stop building `AppTownEngine` with `familyHouse: true` in `apps/coqui/src/start/start.ts`, and stop treating the `quest.family_house` save flag as engine-owned in `town-external-change.ts` (`isEngineOwnedFlag`). The Town feature then plays the Family House itself with the unified quests (`FamilyHouseQuestRunner` in `@coqui/feature-town`), owns that flag, and migrates saves written by the old hand-coded house when a learner opens the app.

Before or together with that change, `AppTownEngine` must also forward `recordWordMet(wordId)` and `recordLearningOutcome(outcome)` to the inner engine. Today it forwards neither, so a word the house teaches or checks is written straight to the learner's progress and does not count in the day's learning (new words today, the streak day) the way it does when the engine plays the house.

After that change lands, a follow-up in `@coqui/feature-town` deletes the transitional branch that still defers to the engine's own house.

## Why

While the engine plays its own house, it blocks travel, sleep and taps for the house's rooms and owns the `quest.family_house` flag. The Town feature cannot host the unified house next to it, so the live app keeps the old world reducer until the engine stops doing this. Story #1863 moves the Town feature onto the unified quests and deletes its hand-coded copy of the old house.

## What I am using meanwhile

When the engine offers `recordWordMet` and `recordLearningOutcome`, the Town feature uses them. Otherwise (`AppTownEngine` today) it writes the learner's progress directly, so the words are kept but the day's learning and streak do not count them.

`@coqui/feature-town` uses the engine's own house only while `engine.familyHouse` is not null. In every other case (a wrapped engine, or an engine built without the house) it runs the unified quests through `FamilyHouseQuestRunner`. The tests cover both ways.

## Order and branch

- Issue #1863 (`lane/next-feature-town/1863`)
- This request comes first for the live app; the feature-town follow-up that deletes the transitional branch comes after the `@coqui/app` change.
