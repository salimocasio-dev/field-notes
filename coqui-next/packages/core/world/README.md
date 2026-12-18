# Declarative quests

`compileQuest` validates the manifest, room data, and one quest or an ordered array of quests using the shared extended schema. Core quest definitions are accepted as-is. It throws `QuestCompileError` for invalid definitions, including unknown prerequisite quests, prerequisite cycles, dangling room and arrival-spawn references, and rooms outside the directed portal graph.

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

`initial()`, `step(snapshot, event)`, and `replay(events, from?)` drive the same XState machine. `view(snapshot)` reports the current room and spawn, quest statuses, and available objectives. A step objective includes the HUD prompt and its physical anchors. A dialogue objective includes a response line and whether it can advance. The view also exposes current playback, including Ink prompts, help, and hints. `enabledEvents(snapshot)` supplies the quest-relevant inputs for a headless player.

## Spatial rules

- An authored portal is directed. A bidirectional declaration adds a return portal when that door ID has no explicit return at the destination. Its source anchor is the outbound arrival spawn and its arrival is the original room's default spawn. Parallel door IDs retain their own routes and arrival spawns. Lock effects apply to every portal with that door ID.
- A `useDoor` step can identify the source room or the destination. When the target room has an authored instance of that door, the objective points to its local anchor. Otherwise the objective points to the authored ingress source. Synthesized portals support travel. Canonical Family House porch-door steps act on the local anchor. `q15CheckAbre` opens and crosses it.
- Portal travel requires an unlocked, usable door. A matching wrong-door hint in the current step plays feedback in place. The machine checks `useDoor` at the source and `enterRoom` on real arrival. A crossing advances at most one step, giving the source trigger priority and evaluating shared targets in quest declaration order. A named arrival door uses the crossing's source anchor. Arrival prompts start before travel. The highlighted door can interrupt a prompt when the step allows it. An initial spawn only initializes location.
- Anchored entities default to spawned, visible, and interactable. `entityOverrides` changes those properties per room and entity. Supply a pure `isWalkable` query that checks the anchor's position against the baked navmesh named by the room. A known unwalkable anchor is unusable. Unknown evidence permits structural replay and fails the solver's proof.

## Progress and replay

- Quests become active when their prerequisites are completed. All supplied quests must complete to win. `completedQuestIds` represents external completions. A missing flag is false. Delivery requires the held prop, and inventory changes come from explicit effects.
- Effects run on success, after the last dialogue line if the step has lines. Aborting closes dialogue and allows a fresh attempt. Leaving the active step's room with `keepActive` preserves the cursor, which can resume in the dialogue room. `resetStep` clears its partial dialogue. `abandonQuest` records a losing outcome. A qualifying `useDoor` crossing protects its own step from the exit policy on that crossing and opens any dialogue in the arrival room.
- `tapAny` and entity-tap choice options check the individual entity's anchor. Buttons require an authored button choice, and spoken turns require the recognizer's matching slot and option, when applicable. The host signals unavailable speech explicitly. `useHeld` checks the exact prop. These controls operate in the step's target room.
- Supply `resolveKnot({ knot, questId, stepId, gender })` to load a gendered entry prompt. Room-entry steps can play their instruction from the approach room. Resolved lines must match the manifest. Valid taps can interrupt prompt, help, and hint lines when `interruptibleAudio` permits. Response lines keep the dialogue and exit rules above.
- `skipIf` skips a newly active step when its nonempty condition list all matches. The skipped step contributes no dialogue or effects. On completion, common effects run before the selected option's effects. Initialize typed values with `fields` and `draws`. A draw writes the same value for `stateEquals` and `drawIn`. An explicit initial field overrides the corresponding initial draw. Setting a drawn key to another string updates both guards. A non-string value or `null` clears its draw, and `null` also clears the field. `proveNeed` and `recordCheck` persist separate outcomes, and a check after help, a hint, or speech fallback is recorded as assisted.
- The QA snapshot is XState's persisted state for the same definitions and options. It includes pending responses, outcomes, virtual time, and seeded PRNG position. A wait counts elapsed time while its control is ready. Sleep requires the bed tap followed by a day advance. When a matching bed-tap step immediately precedes sleep, its completed response arms sleep for that same tap. `advanceTime` advances the clock and resets daily needs on UTC day rollover. `drawRandom` explicitly consumes a seeded value. Existing Town player saves use their existing API.

## Family House adapter

`new DeclarativeFamilyHouseAdapter(input, options)` compiles authored steps and exposes `view()`, `apply(cue, input)`, and JSON `serialize()` and `restore()`. Supply `mapStep` or `mapRoom` when authored IDs differ from Family House IDs. Use the current cue for taps, recognizer results, and playback acknowledgements. An acknowledgement must also match the current line key and clip. Text-only lines can use `advanceUnrecorded`.

The view supplies the authored doorway mode and the shortest usable next door, including a local door action. During an interruptible Family House reaction, the adapter previews the next target and accepts its valid tap. The reaction and the new action commit together. A wrong tap or a stale cue leaves the current reaction, effects, and random stream intact. Live speech models, waits, and host-confirmed sleep keep their normal playback boundaries. The adapter guards off-route House travel. Idle help can guide the player while approaching a step. Known authored step suffixes and House liquid props map to their existing view IDs. Use the mapping options for other aliases.

Pass the loader's gendered cue map as `cues` and select the learner's gender on the compiler input. The compiler validates both genders' lines against the quest manifest. Entry knots play first. Steps with empty JSON responses use the authored result cue. Spoken choices play their selected result, and button or alternate-entity choices can play the corresponding model first.

Use `setQuietMode` and `setSpeechAvailable` for microphone changes. Supply the Family House recognizer context or a trusted `matchSpeech` callback. Live plain turns play their opening model and invitation when authored. The default matcher supports authored redirects. A valid unmatched transcript counts as a miss, including `null` from a custom matcher. Invalid or unusable audio leaves the turn open. A timeout or second miss assists a plain or tutorial turn, or closes speaking for a choice while leaving its buttons available. Assisted tutorial playback can replace the success response. The host microphone setting persists across turns.

Use `advanceTime` for elapsed wait ticks or the timeout input when the advertised duration elapses. Sleep requires `getTownDay` backed by the host's committed day counter. The optional `sleep` hook requests a host day advance. The adapter checks that counter against the day on which the bed action armed sleep, including after restore. UF06 owns learner-outcome persistence and wiring the adapter's snapshots into the Town save. The existing session continues to own those operations during the cutover.

## Solver results

The bounded solver runs forward BFS over quest-relevant player actions, including off-objective crossings and dialogue aborts. It treats completion and abandonment as terminal for the attempt. Reverse BFS starts at every completion and identifies every reachable state that cannot win. An active state needs an accessible objective or available dialogue controls. The graph follows every executable choice and draw outcome, using the seeded branch first and checking alternate draw combinations within the budget. The proof keys progression and guard state. Replay snapshots retain recorded needs and check histories. The proof requires baked evidence for each anchor involved in a reachable action.

Results include state and edge counts, the shortest completion witness, the shortest soft-lock trace, and the first affordance failure trace. Use `replay` for witnesses and failure traces, including the QA-only draw selections. Live player events always use the seeded stream. An empty trace locates a failure at initialization. On state-budget exhaustion, `exhaustive` is false and the reverse proof counts are null.
