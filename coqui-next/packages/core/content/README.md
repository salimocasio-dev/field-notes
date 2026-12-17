# @coqui/content

Provide an async `ReadText(path)` that reads UTF-8 from repository-relative paths and rejects when a file is unavailable. The package uses it for all input. Hosts resolve asset URLs and own playback.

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
