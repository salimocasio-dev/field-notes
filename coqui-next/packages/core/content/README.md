# @coqui/content

Provide an async `ReadText(path)` that reads UTF-8 from repository-relative paths and rejects when a file is unavailable. Hosts resolve asset URLs and own playback.

- `ContentCatalog` implements the contracts course catalog. `load()` reads metadata, review sets, calls and audio indexes. Books and other stories load on demand. `SplitStoryLoader` reads the shared game, requested language lines and word table under `content/`. Declared language overlays inherit in order and story words override table defaults. Spanish course files can use the existing `historia/` story when its split game is absent. Requests for missing French or Arabic story lines reject.
- `TownPackLoader.load('es' | 'fr' | 'ar')` reads the canonical Town packs. `audioReport.skippedIds` reports manifest entries without recording evidence. Use `recordedTownLine` to get an audio entry together with its verbatim rendered subtitle. For rotating dialogue, keep one `TownLineDeck` per session with an injected `Rng`. Use a stable pool key for each candidate pool and call `recordSpoken` for lines played outside that deck. A temporarily blocked remaining card stays in the cycle and can cause `pick` to return null.
- `OfflineDictionary.load(readText)` uses the canonical Spanish TSV. `SPANISH_DICTIONARY_NOTICE_PATH` points to the original attribution and license terms for hosts bundling it. A missing or malformed dictionary returns empty lookups.
- `StageExamLoader.load('es')` returns the original A1 form and scripts with validated clip and picture references. `missingRecordedClipIds` reports unavailable recordings. The separate level-check audio manifest is outside this exam.

## Branching Ink dialogue

Use Ink for conversations that offer multiple choices at a reachable decision and exceed the Quest JSON line cap. The gate counts authored source lines that can render dialogue. Comments, declarations, tag-only lines, choice-only labels and other control lines add no dialogue lines.

```ts
import { compileAndCheckInk, createInkStory, generateInkWorldExternals } from '@coqui/content';

const headerSource = generateInkWorldExternals(worldManifest);
const result = await compileAndCheckInk({ source: inkSource, filename: 'market.ink', manifest: worldManifest });
if (!result.ok) {
  for (const issue of result.diagnostics) {
    console.error(`${issue.file}:${issue.line} ${issue.symbol} ${issue.message}`);
  }
  throw new Error('Ink gate failed');
}
const story = createInkStory(result.json, { manifest: worldManifest, host: worldHost });
while (story.canContinue) {
  renderLine(story.Continue(), story.currentTags);
}
renderChoices(story.currentChoices);
```

- Use the pinned workspace dependencies. The authoring gate runs in Node via the workspace's Vite SSR tool build, as in `tools/content-verification/build.mjs`. `compileAndCheckInk` loads the compiler on demand. `createInkStory` takes gate-validated JSON with the runtime-only engine. Omitting the host binding enables pure Ink fallbacks.
- The gate injects the generated `_world_externals.ink` header in memory. Authors can pass a literal manifest ID or a single generated LIST token. For example, `giveProp("key")` and `giveProp(world_props.id_props_006b00650079)` both call the host with `key`. World names use the `world_` and `id_` prefixes. Authored INCLUDE and EXTERNAL declarations, reserved-name shadowing, dynamic tags and computed external arguments fail validation.
- Use `# speaker: <npc-id>`, `# audio: <clip-id>` and `# vocab: <vocab-id>[, <vocab-id>...]` on lines or choices. The gate validates the parsed source even in untaken branches, and checks emitted tags and bound host arguments during exploration. Host queries must be pure. Place host effects on standalone Ink logic lines.
- Exploration checks every indexed choice for the fixed Ink seed and for the initial held/unlocked combinations of the queried IDs. The simulated host applies prop and door effects and restores them when exploring a sibling choice. World changes outside the dialogue and other RNG seeds are outside this coverage. Compiler or runtime warnings, loose ends, unvisited authored knots and exhausted exploration limits fail the gate. Defaults are 500 evaluated states, a path depth of 30 choices and 10,000 VM steps per state.
- Run `pnpm --dir coqui-next --filter @coqui/content test:ink` for the gate tests.

The choice traversal adapts [inkcheck v0.1.0's `src/explore.ts`](https://github.com/chaoz23/inkcheck/blob/fb44654b56451f34845a6ca1d9705b90183cea87/src/explore.ts) by Daniel Strader, pinned to commit `fb44654b56451f34845a6ca1d9705b90183cea87`. This port uses inkjs for compilation and execution, breadth-first indexed choice traversal, full serialized Ink and simulated world state, a fixed seed, a deterministic VM step budget, and strict source diagnostics. The [upstream MIT license](src/ink/LICENSE.inkcheck) is included in full.

## Family House Q0–Q15

`loadFamilyHouseQuests(readText, townPack?, mode?)` loads the sixteen consecutive quests from `quests/family_house/`. Omit the Town pack to load the Puerto Rican Spanish Town pack. Both modes return the validated world and quests, the original speech slots from `house_v4_turns.json`, the compiled Ink and coverage, and recorded playback cues for both learner genders. The loader checks captions and speakers against the recorded audio inventory. The tests check the MP3 files on disk.

- Use `loadFamilyHouseQuests(readText, townPack, 'precompiled')` at runtime. It imports the generated Ink JSON and playback cues on demand, without reading `.ink` source, compiling and gating Ink, or running an Ink story to resolve the cues.
- The default `'source'` mode runs the Ink gate and resolves playback cues from `family_house.ink`. Run `pnpm --dir coqui-next --filter @coqui/content generate:family-house-ink` after authoring changes and commit the resulting `src/family-house-ink.generated.json`. The regular package tests verify that the precompiled load equals a fresh source load.

- On step entry, play the cue named by `inkKnot`. After a successful trigger, play the step's `lines` or its `<stepId>_result` cue. The latter supplies a gendered result when the JSON lines are empty. A choice also has result lines on the selected option. The Ink catalogue is for the compiler's branch traversal. Gameplay selects the named cue directly.
- For a plain speech slot, play `<stepId>_model` as the first-attempt example or when the host assists. `house_now_you` is the live-turn invitation or retry. Use the numbered `<stepId>_redirect1` cue when the corresponding redirect in the Town slot matches. The tutorial has its own first-miss `helpLine` and `q0SayMami_speech_assisted` completion cue. On an assisted tutorial completion, that cue replaces the success line.
- A spoken choice uses `<stepId>_<optionId>_model` for a button or alternate tap, then plays the selected option's result lines. A recognized answer begins with the result lines. The second guineo offer has buttons and taps, with its model already in the selected option's lines. The small pots share the step result and each tap applies its own state patch.
- Evaluate `skipIf` before playing the entry cue. A Q12 decline sets `q12Draw` to `declined` so every throwing step is skipped. The `sleep` trigger follows the bed tap and its recording. The host matches that trigger only after the new day is committed.

The current Family House host owns the microphone and retry policy, input gating while a live speech turn is active, wrong-ball check cancellation, navigation and seating side effects, the spatial ball swap, and the two guineo bunch decrements (Q10 pickup and Q13 arrival with an offer). UF01 describes fixed state patches and recorded hints. Its hint shape has no state effects and its state patches have no arithmetic. The three settle waits record the 1,200 ms default. The host starts them after the prior audio and applies its reduced-motion timing. Q15 opens and enters through the same door. Other porch door interactions are in-room actions until the corresponding navigation step.
