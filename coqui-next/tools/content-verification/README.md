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
