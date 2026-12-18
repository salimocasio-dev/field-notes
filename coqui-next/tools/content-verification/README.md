# Coquí content verification

These Node CLIs read local files and run offline. The Town engine runs with an in-memory progress store, fixed clock, and seeded RNG. The audio planner estimates the existing Dart recorder’s costs without starting a recording or contacting a provider.

From the repository root, install the workspace and build the CLI entries.

```sh
corepack pnpm@10.34.9 --dir coqui-next install --frozen-lockfile
corepack pnpm@10.34.9 --dir coqui-next --filter @coqui/content-verification build
```

The build uses the workspace’s installed Vite for a local SSR bundle. Node runs the resulting entry points in the package’s ignored `dist/` directory. The package also exposes `verify-town`, `score`, `audio-plan`, `test`, and `typecheck` scripts. Paths passed through package scripts resolve from the package directory.

## Verify Town packs

```sh
node coqui-next/tools/content-verification/dist/verify-town.mjs
node coqui-next/tools/content-verification/dist/verify-town.mjs fr
```

Select `es`, `fr`, `ar`, or `all`, with `all` as the default. Use `--root <repo-directory>` to point at another checkout. The Spanish verifier checks cast schedules, room geometry, building gates, quest signs and dialogue, and an in-memory es-419 overlay. It verifies vocabulary clip transcripts, recorded voices, and non-empty MP3 files for each authored item clip. The French and Arabic verifiers load the canonical packs and simulate listening, speaking, retry, quiet replies, sleep, and save restoration. They check authored clip references directly and expect the engine to provide playable IDs only when the loader marks those clips as recorded.

## Score Gate #3 sessions

```sh
node coqui-next/tools/content-verification/dist/score.mjs --print-checklist
node coqui-next/tools/content-verification/dist/score.mjs --format json --exit-on-fail \
  coqui/tool/test/fixtures/speech_eval/pass_android_ios.json
```

Supply one or more exported schema-v1 session files. Use `--help` for suite, threshold, platform, coverage, and output options. Markdown is the default. JSON and Markdown reports also support shell redirection. The explicit report file flags reject destinations under `historia/cuentos/`.

The command exits 2 for invalid inputs. With `--exit-on-fail`, a NO-GO exits 1. An incomplete scorecard exits 0 and reports the missing runs or coverage.

## Preview the Day 1 recording plan

```sh
node coqui-next/tools/content-verification/dist/audio-plan.mjs --slice day1 --dry-run \
  --pack content/town/es
```

The only slice is `day1`. The pack defaults to the canonical Spanish pack. Optional `--voices <file.json>` supplies a flat map from cast slot IDs to voice names. The plan shows selection order, unvoiced rules, rate estimates, and cap math. It exits 1 for invalid pack or voice data and 2 for invalid arguments, including `--record`.

## Parity tests

The tests check full speech scorecards against the Dart pass and fail session fixtures. They compare parsed JSON values and exact Markdown bytes, check the checklist with the migrated command, and compare the complete canonical audio dry-run output. The Town CLI tests compare all three canonical summaries. Mutations exercise rejected sessions, recording flags, unsafe paths, broken casts, schedules, geometry, and changed dialogue.

## Verify a Quest Factory pack

From the repository root, install the Coquí Next workspace and Playwright Chromium before running the verifier.

```sh
pnpm --dir coqui-next exec playwright install chromium
pnpm --dir coqui-next/tools/content-verification --silent verify:quest family_house
pnpm --dir coqui-next/tools/content-verification --silent verify:quest q12
pnpm --dir coqui-next/tools/content-verification --silent verify:quest qa-kitchen-tour
```

The command writes one JSON report to stdout and exits nonzero at the first failed gate. Findings include the source file and field, with a replay trace when available. The report gives the paths of its generated artifacts.

### Family House

`family_house` audits all 16 authored quests in `packages/core/content/quests/family_house`. Exact aliases `q00` through `q15` select one quest's graph and visual evidence. The runtime proves and plays the prerequisite prefix from its first quest so the selected quest inherits real flags, inventory, dialogue and draws.

1. Match quest targets, hints, door sources and alternatives to Town scene bindings. Test complete navcat paths from the authored spawns and door arrivals. Held items are runtime inventory actions.
2. Validate the extended schema and chain identity, and write the deterministic Mermaid graph.
3. Typecheck once. Count and check dialogue, short speech cues, hints, choice responses, Town vocabulary and the real recorded MP3 files for both Ink variants.
4. Run the exhaustive Reverse-BFS solver and seeded fast-check exploration over enabled XState actions. Persist and restore sampled states during fuzzing.
5. Replay solver witnesses and committed branch alternatives. Store the exact state, event and pose of each checkpoint in `quest-checkpoints.json`.
6. Render restored checkpoints in local Chromium on the production TownStage. The audit checks WebGL2 on SwiftShader, nonblank scene frames, and real screen coordinates that return the expected item, door or actor ID. The report includes matching screen picks, checkpoint indices and a PNG per scene.

The browser uses the TownStage's procedural assets when no local GLBs are installed. Set `COQUI_QA_MODELS` to a local directory of production GLBs to include them. `COQUI_QA_CHROME` optionally selects a local Chromium executable. The verifier uses only loopback and local assets.

### Legacy kitchen fixture

The legacy path uses the original QF03 lint and dialogue rubric, Ink check, solver, fuzzing, and headless bot. It keeps QF10's ordered checkpoints, nine ray probes per target, contact sheets, and evidence for objectives, dialogue and glossary. The QF10 fixture must agree with the candidate report before the command passes. Its independent visual critic remains pending.

### Add a local pack

Create `quests/<quest-id>/` with these files:

- `quest.json` contains the QF02 quest, with `questId` matching the directory.
- `world.json` contains the quest-scoped QF02 manifest and `audio.json` contains the QF03 clip manifest.
- `qa.json` supplies an active Town room ID, the offsets in `approachOffsetsX` relative to authored prop approaches, the `glossary` keyed by vocabulary ID, `seed`, `startTimeMs`, and `initialProgress`. The current spatial builder handles a single active room and interactive props.
- Optional `dialogue.ink` supplies a branching exchange for QF07. Without it, the report marks Ink as not applicable. QF10 currently cannot render Ink.

The stage functions under `dev/quest/` take a typed pack and use public package APIs. A new browser fixture needs an adapter in `visual.ts` that can render the same candidate and prove its checkpoint and content coverage. Stage 5 fails when that coverage is unavailable. The kitchen fixture sets a local ceiling of 8,000 for the word *estufa* (rank 7,854). Other packs inherit QF03's 5,000 ceiling unless specified in their QA data.

### Dialogue evaluation

The pinned `vitest-evals` suite runs the actual quest lines and three planted failure controls. Its deterministic rubric checks sentence readability, Spanish punctuation and common language mistakes, and whether tagged words occur in context. The rubric and content key local recordings in `.vitest-evals/recordings/`. Update `rubricVersion` when the scoring rules change. The default run uses no judge or network service.

To add an offline local judge for a developer run, set `COQUI_QUEST_JUDGE=1` and `COQUI_QUEST_JUDGE_EXECUTABLE` to an absolute path. The executable reads one JSON object on stdin with `rubricVersion`, `text`, `vocabIds`, and `glossary`. It returns only `{"findings":[]}` or a finding array containing `rule` and `message` for each issue. Allowed rules are `clarity`, `spanish-naturalness`, and `learning`. Judge findings supplement the deterministic verdict. The judge runs with a minimal environment and is disabled in CI.
