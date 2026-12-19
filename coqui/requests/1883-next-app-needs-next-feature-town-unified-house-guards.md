## What I need
In `@coqui/feature-town`, while a kid's unified Family House story (`FamilyHouseQuestRunner`) is active, the Town feature must guard what the old world engine used to refuse. The map's Sleep, travel to another building, and incoming `placeRoute` travel do nothing, and the learner returns to the house room; going back to the room, runner-directed travel and the house's own Q15 sleep stay allowed. An actor or item tap the runner does not take is consumed: no free-roam reaction, and the quest caption and Replay recording stay the quest's own. Each house check also needs its own outcome id even when two inputs share a millisecond (`family-house-outcomes.ts`). Story #1885 holds the full "Done when".

## Why
Story #1883 builds `AppTownEngine` without the native Family House (`start.ts` no longer passes `familyHouse: true`). The world engine's guard (`family_house_action_requires_cue`) is therefore gone. The cross-company review of PR #1884 showed with probes that, at `q3PickWater1`, the map's Sleep advanced the day and El colmado saved `grocery_store` mid-quest. It also showed that tapping the house replaced the quest line and Replay audio.

## What I am using meanwhile
Nothing: PR #1884 stays open and unmerged until #1885 merges, so the live app keeps the native house and its guards until then.

## Order and branch
- Issue #1883 (`lane/next-app/1883`, PR #1884)
- Fulfilled by #1885 (`lane/next-feature-town/1885`). #1884 merges after it.
