# Town visual QA

The harness boots the production `ThreeTownStage` on loopback Vite with the Spanish `TownPackLoader`, active topology overlays, and all descriptors from `buildActiveTownScenes`. It compares the resulting room IDs against `ACTIVE_TOWN_SCENE_IDS` and checks canonical touch areas and doorway destinations. The host supplies player and NPC snapshots and handles map and room routing through the stage contract.

## Run from the repository root

```sh
pnpm --dir coqui-next install --frozen-lockfile
pnpm --dir coqui-next --filter @coqui/town-visual-qa typecheck
pnpm --dir coqui-next --filter @coqui/town-visual-qa build
pnpm --dir coqui-next test
pnpm --dir coqui-next test:visual
```

Use Node 22.18 or newer and the workspace's pinned pnpm. The runner tries Playwright Chromium first and falls back to installed Google Chrome when the pinned executable is missing. Set `COQUI_QA_CHROME` to select a local executable. Both launches use `--use-angle=swiftshader --enable-unsafe-swiftshader`. The test host blocks remote requests and disables stage SFX.

The runner checks `coqui-next/assets/models` by default. Point `COQUI_QA_MODELS` at a local directory of GLBs to capture those assets. For example, point it at the original spike's `public/models` directory for a visual round. The report records files discovered and the models that actually loaded or were unavailable by ID. A missing file uses production procedural or character fallback rendering. A file in the inventory that fails to load is a browser failure. CI can check geometry and input with an empty model inventory. Use real local models for visual sign-off and record the asset source in the critic's notes.

The lockfile remains in the workspace lane. pnpm 10 may materialize an empty importer for this dependency-free test package during frozen install. Keep that generated lockfile change out of this lane.

## Family House with the production HUD

`test` and `test:visual` include the Family House pass. Run it alone from the repository root with

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa test:house
```

The browser mounts `TownRoomScreen`, its caption and word controls, and the shared `NocheTabBar`. Each checkpoint restores a Spanish Family House save into `TownWorldEngine`. The stage uses its production reduced-motion path. Playwright clicks the glass, checks the new table objective and hand attachment, and taps *puerta* to open its English meaning.

At 393×852, 360×800, 390×844 and 1280×800, the runner checks the active guide against the rendered canvas, measured insets, HUD rectangles, DOM hit testing and the stage picker. It also inspects the visible door and shutter hinges, window sightline, and actor and prop bounds against columns and walls. Console, page and WebGL errors fail the run.

Open `playwright-report/town-contact-sheet.png` in this package for the six labelled phone captures. Set `COQUI_TOWN_CONTACT_SHEET_PATH` to choose a different output file. The browser canvas preserves the original resolution. Individual phone and desktop PNGs and the measurements in `report.json` stay in `test-results/<run-id>/`. The runner writes the sheet once all six checkpoints finish, even when a spatial assertion reports a defect (a crashing checkpoint stops early and writes `failed-<name>.png` instead). CI runs the package tests but its workflow does not upload files. Use the same model inventory when reproducing a finding.

## Family House interaction proof (story #1739)

`test:proof` runs the Family House through the real `TownRoomScreen`, `TownWorldEngine` and `ThreeTownStage` with real pointer input, in three asset modes. It writes its evidence outside the repository.

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa test:proof
```

| Mode | Models | When it runs |
|---|---|---|
| `procedural` | none; the stage draws its own fallback art. The only mode where procedural geometry is allowed. | always |
| `starter` | GLBs from `COQUI_QA_MODELS` (the "original" path). An id without a file is counted as `missing`, separately from a GLB that fails to decode. | when the inventory has models |
| `enhanced` | the private #1738 house test build in `COQUI_HOUSE_TEST_BUILD` (a `dist` folder with `house-profile.json`, `models/`, `motion/`). Served read-only on loopback at `/qa-house/*`, and only when the variable is set. | when the variable is set. Otherwise the report says `not run: COQUI_HOUSE_TEST_BUILD unset`, never a pass. |

Evidence goes to `COQUI_HOUSE_PROOF_OUT` (default `$TMPDIR/coqui-house-proof/<run id>`): screenshots, one contact sheet per mode and profile, `report.json` and `proof-report.json`. The report holds measured numbers and model names. It holds no model bytes, no hashes and no paths to the private build. Never copy the private build or its output into the repository.

`COQUI_PROOF_ONLY="s1,enhanced,front,a"` narrows a run (scenarios `s1` `s2` `s3`, modes, profiles `a` `b`, room keys). A narrowed run is a debugging aid, not evidence.

### What it measures

- **S3, six rooms.** Each room is mounted for saved profiles `a` and `b`, at 360×800 and 390×844, in the overview and the follow camera, on a 3× device. Profile `a` is `DEFAULT_KID_APPEARANCE`; profile `b` is a different body, hair, skin and colours picked from the creator catalog (an interpretation of "both profiles", to be confirmed by the story owner). Per room it records triangles, draw calls, the largest texture edge, peak simultaneous GLB loads and the renderer pixel ratio, then the scene checks: production `auditActiveSceneLayout` plus the validator's spatial checks (these fail the run), duplicated placements and duplicate `hair_*` pieces on actors, walls and columns between the camera and the player or the guided target, actor and prop bounds against walls, and canvas lighting.
- **Budgets (hard gates):** at most 50,000 visible triangles, 60 draw calls, a 512 px texture edge, 6 simultaneous GLB loads and a pixel ratio of 1.5 on a 3× device, measured in the overview camera. The harness asserts that these numbers equal the production `MOBILE_STAGE_LIMITS`. They fail the run in `starter` and `enhanced`. In `procedural` they are recorded as findings (`BUDGET_GATED_MODES`).
- **Decode accounting.** Every GLB goes through a Meshopt-capable loader that records requests, decodes, failures, `EXT_meshopt_compression`, triangles and texture edge. In `enhanced` every model in the room's `house-profile.json` placements must be decoded and Meshopt-compressed, and a missing model, a failed decode or a procedural fallback fails the run.
- **S1, Abuela's water.** Restores `q6NeedThirst` on the porch, taps Abuela, takes the water, drinks it from the production HUD pill and declines the juice through the choice buttons. It asserts the held item and the stage's held-prop owner, the drink's `accepted`, `sip` contact and single `ended` events in order, one drink action in total, and arrival at `q7PickGlass` with nothing held. If Abuela never starts a `handOff` action, that is recorded as a finding for the feature owner.
- **S2, the living-room cat.** Steps the stage in virtual time and reads `getAnimalStates()` until the cat plays idle, stand_up, walk, stand, sit_down, idle with a position change while walking and none while standing. In `procedural` it asserts that no animal controller exists. `enhanced` gates it; `starter` records the same facts as findings.
- **Motion.** In `enhanced` the stage's `actionClipResolver` turns the profile's motion JSON into clips and contact beats through `cues[step]`. The motion for an action is used only if it belongs to that action. Motion is preloaded from `/qa-house/motion/` before mount and never fetched by the resolver.

Recorded findings (duplicates, occlusion, clipping, lighting, S1/S2 observations) do not fail the run. Harness integrity problems, spatial-validator errors, budget gates in `starter` and `enhanced`, decode gates in `enhanced` and S1/S2 assertions do.

Not in this pass yet (phase B of the story): the tap-area measurement (`tapAreas` in `test/proof-probes.ts` reports `not run: phase B`), the flow-integrity checks S4 and the tap matrix S5.

## What the browser checks

- The production spatial validator runs for every room. A separate footprint check compares the NPC anchor positions with floor obstacles.
- At 360×800 and 390×844, the stage projects each live hit proxy. The runner projects canonical centers independently with the camera observed after a real WebGL draw. Drift above 4 CSS px fails. A center obscured by another target can still pass picking if the real raycaster finds that target within 4 CSS px of an independently projected face sample. The report keeps the center pick and any alternate point.
- A separate pass keeps the production camera configuration and tests positive mouse taps and 8 px and 25 px drags in each room. It exercises every doorway with browser taps and one independent walk into each destination kind per room. The tap path sends a real stage walk command. Both paths check completion, arrival at the doorway and at the reciprocal doorway in the destination room, or a Town Map exit with same-room re-entry.
- The four-angle pass uses the stage's SE, SW, NW and NE corners. A development-only camera copy enables corner turns for the six fixed-camera Family House rooms. Their authored-camera input pass keeps the original fixed view.
- For model-less markers hidden by an NPC, the populated pass checks actor identity and the underlying canonical vocabulary. A second actor snapshot removes the occupant and must expose the marker's own pick. Each role has its own observations.
- Each viewport loses and restores a real WebGL context, requires a new draw and pick, then compares same-room geometries and textures across 20 actual switches and verifies disposal. Browser errors, missing coverage, and failed transitions exit nonzero.
- The getter on `window.__COQUI_QA__` returns a fresh, deeply frozen data snapshot. Browser controls are mount events. The test and build commands compile the same stage entry for production, scan the emitted HTML and JavaScript for leaked test markers, and require the production renderer to remain in the bundle.

The default test runs both planted faults and their separate clean controls automatically. To reproduce one deliberate failure by itself, use either command below. Each exits nonzero and writes the measured failure for both viewports.

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa test --fault=overlap
pnpm --dir coqui-next --filter @coqui/town-visual-qa test --fault=drift
```

The overlap copy places Mamá on the bistro table. The drift copy translates the actual kitchen mug hit proxy by 48 CSS px along the captured camera's screen X axis. The canonical expected anchor stays fixed.

## Visual critic rounds

The capture and report steps adapt `world-taste-check.mjs` and `verify-e2e.mjs` from the Coquí House prototype. Every run writes a new ignored `test-results/<run-id>/` directory. A complete room sweep writes 184 CSS-resolution PNGs and eight labeled contact sheets. Use `report.md` to open the sheets and `report.json` for shot keys, source commit, raw frame metrics, production camera evidence, errors, and asset coverage. The prototype's luminance and saturation flags are prompts for a critic to inspect the images.

1. An independent critic opens the contact sheets and the full PNG for each room and angle at both sizes. Compare each with the closest approved art reference or source-spike frame. Check light and shadow direction, texture and scale, legibility at the phone crop, grounded feet and props, and believable surfaces and placement.
2. Copy the run's shot keys into a fresh critic-round JSON using the template command. Supply the reviewer, round number, reference and specific observation for each shot. Record each defect with `kind` (`fake`, `clipping`, `floating`, or `other`), `subject`, and `detail`. Use an empty list only for an inspected frame with no defects.
3. Return actionable findings to the owning lane. Compare the new images with the previous run after each fix round and record findings against the new run and commit. After two unsuccessful fix rounds, ask the owning lane to reconsider the approach.
4. Run the critic check on the latest report and completed notes. It rejects incomplete shot coverage, any reported defect, and unresolved browser invariants. The harness leaves critic sign-off pending until a separate reviewer records the result.

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa check:critic /absolute/path/report.json /absolute/path/critic-round.json --template
pnpm --dir coqui-next --filter @coqui/town-visual-qa check:critic /absolute/path/report.json /absolute/path/critic-round.json
```

## Quest Factory capture

`test` and `test:visual` also run the quest pass at 390×844. To run only the quest capture and its checks:

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa test:quest
pnpm --dir coqui-next --filter @coqui/town-visual-qa test:quest --checkpoints=/absolute/path/quest-checkpoints.json
```

The included fixture teaches `nevera` and `estufa` in the authored `home_kitchen` descriptor. The QA HUD, Spanish dialogue, and English word meanings come from the fixture and its live quest session. A stage pointer tap opens the dialogue, and tapping a word reveals its meaning. The bundled fixture and HUD are local QA tools for a workspace with no shipped quest pack. The optional input accepts a QF09 checkpoint object or an array produced against the matching harness. To adapt the host to another fixture, provide its harness, descriptor and navmesh map, step rules, and glossary to the QA adapter.

The Node bot walks on a navcat mesh built from the authored walk bounds and obstacles. The browser restores the same serialized quest session, including virtual time, RNG, learner progress, player position and heading. The runner jumps to the last step first, reopens an active dialogue from its own checkpoint, and rejects corrupt inputs. Playwright pauses its clock before navigation and advances it in bounded 16 ms steps. Room readiness requires a new WebGL2 draw and settled local assets. The renderer, stage, and session stay private to the dev entry. Release builds scan both the harness and app outputs for the QA hooks, audit names, and fixture markers.

- **Raycast** sends nine distinct interior rays through the target's projected visible geometry. QF08's BVH must yield the target as the first visible hit, with walls, actors, and other props participating as occluders. The production tap picker must independently agree at each point.
- **Spatial layout** runs the existing scene and NPC footprint checks, verifies the spawn and restored pose on navcat polygons, and checks the doorway approach and landing clearances.
- **Beacon** observes the rendered guide diamond, checks line of sight, and compares it with the independently projected descriptor anchor within the production bob range.
- **Render health** samples the WebGL2 drawing buffer before DOM overlays, enforces the mobile draw-call cap, and compares geometry and texture counts for both rooms across 20 real rebuilds after warm-up. The report also records the controls for a missing target, a visible obstruction, a shifted beacon, a blank frame, an over-budget frame and a geometry leak.

Every quest step has four unscaled PNGs, a labeled contact sheet and a JSON file with the prompt, target, room, draw count and audit evidence. `check:critic --template` validates those artifacts before writing notes for an independent reviewer. A focused report contains the quest panels. A full visual report includes the existing room sweeps as well.

### Quest clarity rubric

Use the approved Coquí room reference and the full-size PNGs alongside each sheet. Record where the player's eye lands first and what they would tap or do next from the screen alone.

| Panel | Inspect |
| --- | --- |
| Arrival | The spawn reads as a believable place to enter. Feet and props are grounded, paths and surfaces read clearly, and light, shadow, and scale match the room reference. |
| Objective + beacon | Someone new can name the next action and identify the exact object. The beacon sits over that object, stays visible, and agrees with the Spanish prompt. Check shadows, clipped props and anything competing for attention. |
| Navmesh + hitboxes | Walkable areas lead to the target and door landings. The debug outlines line up with their visible subjects, and furniture and actors leave room to approach. |
| Dialogue + glossary | The line is readable at phone size. The glossary chip corresponds to a word in the line and reveals its meaning. Check tap size, safe-area margins, overlapping elements and the room context around the panel. |

An independent critic records their name, confirms independence, and fills in each step summary and frame observation. Record every must-fix in the frame's defects list with its subject and the observed problem. Correct and recapture with fresh evidence before the next round. The gate accepts rounds 1–3 with complete evidence and zero unresolved defects. The builder's report leaves critic sign-off pending.
