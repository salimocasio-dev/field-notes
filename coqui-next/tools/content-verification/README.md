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

From the repository root, with the Coquí Next workspace installed and QF10's Chromium available:

```sh
pnpm --dir coqui-next/tools/content-verification --silent verify:quest qa-kitchen-tour
```

The command writes one JSON report to stdout and exits nonzero on a failed gate. It runs active Town spatial/navmesh compilation, Zod and wire-schema validation, TypeScript and QF03 lint, local dialogue evaluation, Ink and solver/fuzz checks, and the headless bot before starting Playwright. The first failed gate includes the source file and field, with a line or a replay trace when available. Repair the pack and rerun the same command. The command writes evidence under `artifacts.directory` and the QF10 test-results folder. It leaves pack source files untouched.

A green machine report includes the Mermaid source, replay checkpoints, per-step contact sheets and raycast evidence, and the pedagogy pass rate. The independent visual critic remains pending. QF10 currently renders only the kitchen-tour fixture and one line per step. The verifier checks the fixture's rendered objectives, dialogue, glossary and replay against the candidate before accepting its report.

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
