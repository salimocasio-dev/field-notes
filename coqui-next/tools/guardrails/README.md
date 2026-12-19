# Coquí migration guardrails

From `coqui-next/`, run `pnpm check:<name>` or `pnpm --filter @coqui/guardrails test`. The CLI works from any directory. Exit codes are 0 for success, 1 for policy violations and 2 for invocation or input errors. Diagnostics include the workspace-relative path, line and rule.

| Check | Scope |
| --- | --- |
| `lanes` | Package manifests and source ownership from the repo's `tools/lanes.json`, including source roots without a manifest. The repo's Python lane check handles branch diffs. |
| `boundaries` | Library exports, manifests, TypeScript aliases, static module references, Vite asset URLs and CSS imports. Use public package names or package-local relative paths. Vite globs use the importing file as their base and accept static options that preserve it. |
| `strict` | TypeScript syntax, type-check settings and TS/ESLint suppressions, including triple-slash TS directives. The root typecheck and lint scripts also run their type-aware rules. |
| `size` | Every production `.ts`, `.tsx`, `.mts` and `.cts` file, with a hard limit of 1,500 physical lines. |
| `noche` | CSS, HTML styles and authored script styles, including JSX styling attributes and Three.js color calls with named, packed or RGB inputs. Use Noche tokens for paint and typography outside `packages/core/ui`, including when the paint value is a CSS named color. |
| `motion` | CSS and HTML animation, transitions and smooth scrolling plus scripted motion. Put motion under the OS no-preference query or supply a reduce override that wins the CSS cascade. Guard scripted motion with `matchMedia` or an imported `useReducedMotion` from the UI package. |
| `pedagogy` | Translation protection on the app's HTML entry and throughout HTML and JSX subtrees. Authored text checks cover scripts, HTML and JSON, including encoded labels and text split across inline tags. Hosted YouTube captions and word-tap meanings keep working. |
| `release` | Client-exposed `VITE_*` secret names in source, env files and Vite config, and QA hook markers in production or emitted scripts and HTML. Use tests or `import.meta.env.DEV` for QA hooks. Build first and run the check again to scan package-root `dist/` and `build/`. |

Production checks include all of `src/`, including directories named `build` and `test`. Package-root generated outputs and native hosts follow the workspace ESLint ignore policy, with the release bundle scan described above.

Town Borders (Salim, 2026-12-19): `@coqui/town-stage` alone owns 3D space. `boundaries` rejects `three` and `@types/three` in shipped files of `packages/features/**` and `packages/core/**` (imports, references and non-dev manifest dependencies); their tests and `dev/` tools may still use it. Their `src/**` files also cannot import the metric helpers `Vec3`, `WorldBox3`, `worldPointToLayout`, `layoutPointToWorld`, `box3`, `box3FromCenter`, `vec3`, `StageVec3`, `StageWorldBox3` or `StageFloorSpaceMapping` from `@coqui/town-stage` or `@coqui/town-scenes`, or write `{ x: <number>, y: <number>, z: <number> }`, `vec3(<number>, ...)` or `new Vector3(...)`. This covers named, namespace (`stage.vec3`, `stage["vec3"]`), destructured and dynamic-import (`await import(...)`, `.then(({ vec3 }) => ...)`) access, and the same packages reached through package `#imports` or `npm:`/`workspace:` dependency aliases; `three` aliases such as `"renderer": "npm:three@..."` in the package or root manifest count as `three`. Re-exporting a helper or a whole spatial module is never allowed. Name places by the stage's anchor and spot IDs. `spatialRatchet` in `town-borders.mjs` lists the legacy Town feature files on `main` when the rule landed, each with its exact allowance: a listed helper may appear once, as its single import binding. Never add a file or raise a number; a lower count or a deleted file passes, and the entry is lowered or removed after the Town slice that deletes it merges.

For `boundaries`, declare `@coqui/testing` and its aliases only in `devDependencies`. Use them only under the owning package's or workspace root's `test/` or `dev/`, or in files named `*.test.*` or `*.spec.*`. All other boundary rules still apply in those files.

Noche counts orange next actions in static JSX render trees, stylesheet selector groups and HTML. In HTML, the document is the default screen. Each `main`, `dialog` and element with `data-screen` defines a separate screen. Orange on a control and its styled descendants counts as one action. A second distinct orange control in that screen violates the rule. The tab bar's Map disc is exempt, including HTML elements with the `map-disc` or `noche-map-disc` class. Visual tests cover composed screens and runtime layout.

Boundaries, strictness, Noche, motion, pedagogy and release checks share the same executable inline HTML script scope. Each classic JavaScript or module script is parsed separately, with its own bindings and diagnostics on the original HTML lines. Boundaries also checks `<script type="module" src="...">` against the importing HTML file's package. In `apps/coqui/index.html`, Vite's `/src/` shorthand resolves from the app root.

The pure entry point is `runCheck(name, sources, lanes, directories)` in `checks.mjs`. Supply a map of workspace-relative POSIX paths to text, the parsed lane registry and, when relevant, the directory list. Fixtures run without loading the app or calling services.

The guardrails use the workspace root's pinned `typescript` devDependency. Adding a dependency to this package's manifest requires a lockfile change co-owned with `next-workspace`, outside this lane.

## Quest flowchart and static lint

The Quest Factory tools run locally with the dependencies pinned at the `coqui-next` workspace root. Run these commands from the repo root after `pnpm --dir coqui-next install --frozen-lockfile`.

```sh
node coqui-next/tools/guardrails/quest-flowchart.mjs quest.json
node coqui-next/tools/guardrails/quest-flowchart.mjs --source quest.json
node coqui-next/tools/guardrails/quest-lint.mjs --json quest.json world-manifest.json content/town/es/audio_manifest.json
```

Pass a QF02 `DeclarativeQuest` JSON file to the flowchart generator. The default stdout is a fenced Mermaid block for a pull request comment or `$GITHUB_STEP_SUMMARY`. `--source` emits the Mermaid source alone. The chart groups the start and steps by room and shows prerequisite quests, step preconditions, trigger IDs, ordered transitions and vocabulary from dialogue and `teachVocab` effects. It describes the authored step order. The solver checks reachability. `quest-flowchart.mjs` exports `questFlowchart(quest)` and `questFlowchartMarkdown(quest)`.

The linter takes the quest, a QF02 `WorldManifest` and a Spanish Town `audio_manifest.json` with `schemaVersion: 1` and a `clips` object keyed by ID. Supply the quest's expected audio inventory in `WorldManifest.audioClips`, including any expected IDs that the draft omitted. The Town manifest can cover the whole game. The linter checks only the scoped inventory and uses the other world ID lists to validate the quest with the public QF02 schema, including the 80-character HUD limit.

- Each spoken NPC line requires an ID. Each recorded ID must appear once, and its manifest text and speaker must match the line verbatim. Learner lines have `speakerId: null`. A learner line without a clip needs no playback, and a provided clip is checked.
- Town entries are recorded if `metadata.recorded` is true or `recordedVoice` is nonblank. An explicit `metadata.recorded: false` takes precedence. A pending A2 entry needs nonblank `text` and `speakerId` and a `metadata` object whose `wave` is 2 or omitted for legacy entries. The linter reports these entries in `skipped` and exempts them from recording and uniqueness checks. Every dialogue line that references a pending entry still needs to match its text and speaker verbatim. A referenced empty entry or unrecorded wave 1 entry fails. The linter checks manifest metadata and does not open MP3 files.
- Every Unicode letter token in the Spanish dialogue, including learner dialogue, must resolve to a headword (`L`) or listed inflection (`F`) in the existing `coqui/app/assets/dictionary/es-en.tsv`. Lookup uses NFC and lowercase with accents preserved. `--dictionary <path>` supplies another TSV in the same format.
- `--max-lemma-rank <rank>` sets the inclusive frequency cutoff and defaults to 5,000. The linter uses the best available lemma rank in the TSV's headword order, derived from FrequencyWords. This is a configurable frequency heuristic and does not assign a CEFR level or disambiguate the intended word sense.
- Exact normalized repetitions and stemmed word bigram sets with Jaccard similarity of at least 0.8 are flagged across all NPC lines in the quest. The diagnostic identifies a previous match. Stemming only serves the repetition check.

Readable diagnostics use `file:line` and include the field path. `--json` puts a single object on stdout with `diagnostics`, `skipped` and `exitCode`. Each record has `file`, `line` (one-based), `path` (an array of keys and indices), `rule` and `message`. Exit codes are 0 for a pass, 1 for quest or manifest policy violations and 2 for invocation or input errors. The async `lintQuest({ quest, world, audio, dictionary, maxLemmaRank })` export takes `{ file, text }` inputs and returns the same object. `dictionary` and `maxLemmaRank` are optional.
