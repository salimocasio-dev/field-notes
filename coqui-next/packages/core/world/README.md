# Declarative quests

`compileQuest` validates the manifest, room data, and one quest or an ordered array of quests using the shared contracts. It throws `QuestCompileError` for invalid definitions, including unknown prerequisite quests, prerequisite cycles, dangling room and arrival-spawn references, and rooms outside the directed portal graph.

```ts
import { compileQuest, solveQuest } from '@coqui/world';

const quest = compileQuest({ manifest, rooms, quests, isWalkable });
const report = solveQuest(quest);
if (!report.ok || report.witness === null) {
  throw new Error(JSON.stringify(report.errors));
}
const completion = quest.replay(report.witness);
const saved = quest.serialize(completion);
const restored = quest.restore(saved);
```

`initial()`, `step(snapshot, event)`, and `replay(events, from?)` drive the same XState machine. `view(snapshot)` reports the current room and spawn, quest statuses, and available objectives. A step objective includes the HUD prompt and its physical anchors. A dialogue objective includes the current line and whether it can advance. `enabledEvents(snapshot)` supplies the quest-relevant inputs for a headless player.

## Spatial rules

- An authored portal is directed. A bidirectional declaration adds a return portal when that door ID has no explicit return at the destination. Its source anchor is the outbound arrival spawn and its arrival is the original room's default spawn. Parallel door IDs retain their own routes and arrival spawns. Lock effects apply to every portal with that door ID.
- A `useDoor` step can identify the source room or the destination. When the target room has an authored instance of that door, the objective points to its local anchor. Otherwise the objective points to the authored ingress source. Synthesized portals support travel.
- A crossing is available whenever its door is unlocked and spatially usable. The machine checks `useDoor` at the source and `enterRoom` on real arrival. A crossing advances at most one step, giving the source trigger priority and evaluating shared targets in quest declaration order. The initial spawn is initialization.
- Anchored entities default to spawned, visible, and interactable. `entityOverrides` changes those properties per room and entity. Supply a pure `isWalkable` query that checks the anchor's position against the baked navmesh named by the room. A known unwalkable anchor is unusable. Unknown evidence permits structural replay and fails the solver's proof.

## Progress and replay

- Quests become active when their prerequisites are completed. All supplied quests must complete to win. `completedQuestIds` represents external completions. A missing flag is false. Delivery requires the held prop, and inventory changes come from explicit effects.
- Effects run on success, after the last dialogue line if the step has lines. Aborting closes dialogue and allows a fresh attempt. Leaving the active step's room with `keepActive` preserves the cursor, which can resume in the dialogue room. `resetStep` clears its partial dialogue. `abandonQuest` records a losing outcome. A qualifying `useDoor` crossing protects its own step from the exit policy on that crossing and opens any dialogue in the arrival room.
- The QA snapshot is XState's persisted state for the same definitions and options. It includes dialogue position, virtual epoch time, and seeded PRNG position. `advanceTime` advances the clock and resets daily needs on UTC day rollover. `drawRandom` explicitly consumes a seeded value. QF02 triggers and effects have deterministic outcomes. Existing Town player saves use their existing API.

## Solver results

The bounded solver runs forward BFS over quest-relevant player actions, including off-objective crossings and dialogue aborts. It treats completion and abandonment as terminal for the attempt. Reverse BFS starts at every completion and identifies every reachable state that cannot win. An active state needs at least one enabled objective with a valid anchor and unlocked directed route, or an available dialogue control. The proof requires baked evidence for each anchor involved in a reachable action.

Results include state and edge counts, the shortest completion witness, the shortest soft-lock trace, and the first affordance failure trace. Traces are replayable quest events. An empty trace locates a failure at initialization. On state-budget exhaustion, `exhaustive` is false and the reverse proof counts are null.
