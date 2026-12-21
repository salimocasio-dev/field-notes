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

The proof runs the Family House through the real `TownRoomScreen`, `TownWorldEngine` and `ThreeTownStage` with real pointer and keyboard input. It writes its evidence outside the repository. There are two entry points:

```sh
pnpm --dir coqui-next test                                          # default run, including a small proof subset
pnpm --dir coqui-next --filter @coqui/town-visual-qa test:proof     # the full proof
```

The default `test` runs the **CI subset** (D11) after the existing house and quest passes: the procedural fallback only, profile `a`, 390×844 only, with S1, S4 (without the reduced-motion comparison), the S6 pick-up and put-down of the glass, and the follow-camera taps of every named target at room entry and at the approach (without the glass). Budgets are recorded by the full proof, not gated by the subset. Its time is printed as `Proof CI subset: <s> s` and written to `proof-ci/proof-ci-report.json` in the run directory.

### Modes and environment

| Mode | Models | When it runs |
|---|---|---|
| `procedural` | none; the stage draws its own fallback art. This is an explicit fallback test, not a shipping path, and the only mode where procedural geometry is allowed. | always |
| `starter` | GLBs from `COQUI_QA_MODELS` (the original path). An id without a file is counted as `missing`, separately from a GLB that fails to decode (`failed`). The expected set of a page is every model the stage requests for that room through its shipped mappings, and all of them must decode. | when the inventory has models. Any gap on any page makes the mode `incomplete` (never `run`) and fails the run as `E_STARTER_INCOMPLETE`; an inventory of unrelated files requests nothing it can serve, so it is `incomplete` too. |
| `enhanced` | the private house test build in `COQUI_HOUSE_TEST_BUILD` (a `dist` folder with `house-profile.json`, `models/`, `motion/`). Served read-only on loopback under `/qa-house/*`, and only when the variable is set. | when the variable is set. Otherwise the report says `not run: COQUI_HOUSE_TEST_BUILD unset`, never a pass. |

Environment variables: `COQUI_QA_MODELS` (starter models), `COQUI_HOUSE_TEST_BUILD` (the enhanced build), `COQUI_HOUSE_PROOF_OUT` (where evidence goes; default `$TMPDIR/coqui-house-proof/<run id>`), `COQUI_QA_CHROME` (browser), `COQUI_PROOF_ONLY` (debug filter). Only these names appear here; set the values on your machine.

**Evidence stays outside the repository.** Screenshots, contact sheets, `report.json` and `proof-report.json` go to `COQUI_HOUSE_PROOF_OUT`. They hold measured numbers and model names, with no model bytes, hashes or private paths. Never copy the private build or its output into the repository.

`COQUI_PROOF_ONLY="s1,enhanced,front,a"` narrows a run (scenarios `s1` to `s6`, modes, profiles `a` `b`, room keys); a token that names none of these fails the run. `COQUI_PROOF_CASES=sit-chair,balls` narrows S6 to those cases. Either one (and `COQUI_PROOF_MOTION_CONTROL=prefix`, the negative control of `E_MOTION_NOT_BOUND`: it re-adds the cast prefix to every joint track, so nothing binds) sets `narrowed: true` in `proof-report.json`. A narrowed run is a debugging aid, not evidence. `proof-report.json` lists under `modes` only the modes in which a scenario really ran (with `run` or `incomplete: …`), the others under `notRun` with the reason, and a selection that runs nothing exits nonzero.

### "Both profiles": a choice made by the agent

The plan does not say what "both profiles" are. The harness uses two saved kid appearances: profile `a` is `DEFAULT_KID_APPEARANCE`, profile `b` is a different body, hair, skin and colours from the creator catalog (dress, braids, deep skin, black hair, coral shirt). The agent that planned the proof chose this reading. Salim has not confirmed it. S3 runs both profiles in every mode. The S5 tap matrix runs profile `a` in full and profile `b` once (enhanced only, follow camera, 390×844), because profile only changes the kid's own body.

### What is gated and what is recorded

Gated (a failure fails the run):

- harness integrity: page errors, WebGL errors, failed requests, a probe that crashes, a flow that cannot reach its state;
- the production `auditActiveSceneLayout` and the validator's spatial checks;
- the budgets in `starter` and `enhanced`: at most 50,000 visible triangles, 60 draw calls, 512 px textures, 6 simultaneous GLB loads (the larger of the stage's `peakConcurrentGlbs` and the harness's own count of in-flight loads in the instrumented loader), pixel ratio 1.5 on a 3× device (the harness asserts these equal the production `MOBILE_STAGE_LIMITS`);
- decode accounting on every starter and enhanced page, whichever scenario opened it (S1, S2, S4, S5, S6 as well as S3): in `enhanced` every model in the profile must be decoded and Meshopt-compressed; in `starter` every model the page's stage requested must be decoded; a missing model, a failed decode, a requested model that never decoded, an empty request set or a procedural fallback fails (`E_STARTER_INCOMPLETE`, `E_ENHANCED_FALLBACK`, `E_DECODE_FAILED`, `E_EXPECTED_NOT_DECODED`, `E_NOT_MESHOPT`). The pages are audited when they close, and identical gaps are folded into one failure line with a page count;
- a settled camera: every view is measured only after the camera position, target, fov, zoom step and corner have been stable for six consecutive readings with no fade running, the requested zoom step is verified, and the budget and the screenshot of S3 come from that one view. The room's own idle animation adds a few draws on some frames (the porch goes from 88 to 90 draws for about one frame in every five seconds, on the real clock), so the gated draws and triangles are the largest frame the stage really draws over a 6 s window of that settled view (`budget.window` in `proof-report.json` keeps the minimum and maximum, `frameDraws` the frame on screen), the camera is settled again after the window, and after the screenshot the camera must be the same view and the frame in the picture must lie inside the measured window (`E_CAMERA_UNSETTLED`). Settled means within 1 mm (a tenth of a pixel on a phone): the camera's easing keeps creeping below that for much longer. The same wait runs after every page open, viewport change and doorway entry, so the S5 probes and the framing table read a settled camera;
- motion binding in `enhanced` (S6): every body track of a selected motion must bind on the actor's real rig through the stage's own exported `bindActionClipToRig`, and the stage must report playing a bound clip (`E_MOTION_NOT_BOUND`);
- S1, S4 and S6 assertions (request, `accepted`, contacts in order, one `ended` or one `holding`, one step, held owner, scripted state), and S2 in `enhanced`.

Recorded (listed by code in `proof-report.json`, for the feature or stage owner, never failing the run): the procedural budgets, duplicate and clipping checks, occlusion, lighting, S2 in `starter`, `E_NO_HANDOFF_ACTION`, `E_COMPANION_NOT_DRESSED`, `E_PLAYER_HIDDEN` (the kid under 50% visible), `E_ACTOR_FLOATING` (a standing actor's lowest posed vertex more than 4 cm above the floor the stage stands it on), `E_SUSTAINED_POSE_OFF` (a seated or lying actor's head or hips outside the furniture's footprint by over 5 cm, a lying body more than 30° off the furniture's long axis, or seated hips above the furniture's top), `I_CAT_BASE_COVERED`, `I_NO_ACTION_PLANNED` and `I_NO_CANVAS_TARGET` (facts, not faults), `E_ACTION_UNSUPPORTED`, and every tap finding (`E_TAP_OFFSCREEN`, `E_TAP_CENTRE_MISS`, `E_TAP_NO_AREA`, `E_TAP_COVERED`, `E_TAP_MISDIRECTED`, `E_TARGET_MISSING`, `E_NO_APPROACH`, `E_FRAMING_ENTRY_FAILED`).

### Scenarios

- **S1, Abuela's water.** Restores `q6NeedThirst` on the porch, taps Abuela, takes the water, drinks from the production HUD pill and declines the juice through the choice buttons. The water may change hands by Abuela's `handOff` to the kid or by today's pick-up by the kid; exactly one transfer must happen and the kid must own the water afterwards (`E_NO_HANDOFF_ACTION` is recorded while the hand-off is absent). It asserts the held item and the stage's held-prop owner, the drink's `accepted`, `sip` contact and single `ended` events in order, one drink action, and arrival at `q7PickGlass` with nothing held. The page captures a full frame and an enlarged crop around the kid and Abuela at the accept, each contact and the end, and a grid of rays over the kid's visible meshes reports the visible fraction and what hides the rest (`E_PLAYER_HIDDEN` under 50%).
- **S2, the living-room cat.** Steps the stage in virtual time until the cat plays idle, stand_up, walk, stand, sit_down, idle. The timeline is cut into contiguous legs: every walk leg (two or more samples) must travel at least 5 cm and every contiguous stand interval must drift at most 2 cm from its own first sample, so a round trip that ends where it began passes and a sliding stand or a cat that never walks fails (`proof-cat.ts`, tested). In `procedural` it asserts that no animal controller exists. The kid is first moved to the farthest published stand spot of the room, so the kid is not between the camera and the cat, and an enlarged crop around the cat is saved at each phase. A second page (follow camera, device scale 3, one frame drawn at pixel ratio 3) saves about 90 × 90 CSS px around the cat scaled to 540 px, one tile per new clip, as one strip (`S2-<mode>-strip.png`) and as single tiles. The kid stands at the farthest place that still keeps the cat in that frame. The cat's base is checked against the stage's obstacle boxes and props (`I_CAT_BASE_COVERED` lists which boxes cover it; a diagnosis, not a pass).
- **S3, six rooms.** Triangles, draw calls, texture edge, peak GLB loads and pixel ratio per room, profile, viewport (360×800, 390×844) and camera (overview, follow), plus layout, duplicates, occlusion and lighting probes.
- **S4, flow integrity.** (a, b) the glass and then Abuela (a doorway-free actor tap) taken by pointer and through the Room targets list with the keyboard give identical engine progress and held owner; (c) picking another room in the room switcher during the drink ends it once as `cancelled` or `interrupted` with no progress after the accept and one drink request (the map button exists only in free mode, so the switcher is the cancel path in the scripted house; whether the walk to the picked room then happens is recorded as evidence, not required, because the story may refuse it); (d) reduced motion reaches the same step and progress as animated motion (full proof only); (e) the story's own doorway tap (`q9EnterKitchen`, living room to kitchen) changes room once with no quest completed twice, and the way back is recorded (`E_DOORWAY_BACK_NO_CHANGE` if the story keeps its door shut, which is recorded only when the tap was made and the room did not change; a failed tap, a duplicate quest progress, a stage error or a page error fails); (f) an offline restart with every non-loopback request aborted and counted (must be 0) restores identical state, and the same input sent again (the glass, and the give to Abuela, through the Room targets list) adds no progress. The engine's own save and the fake host's `keyValueStore` (which backs `PalabrasStore`) are persisted in the page's localStorage for this check, and the `PalabrasStore` state is compared before the reload, after it, and after the repeated input.
- **S5 and D7, taps.** `tapProbe` takes an explicit `placement`, recorded on every row. `entry` is the pose the stage gives on entering the room (the scene spawn; the player is not moved). `approach` places the player at the stage's own approach (`resolveTargetApproach`: stand-spot reach, `walkTo`, interaction anchor or doorway `walkTo`; no invented coordinates). Each target is measured in three conditions: entry without the glass, approach without the glass, and approach with the glass attached. A page with reduced motion lets the camera settle. A grid at 1 CSS px (2 px when the box is over 120 px) is sampled over the projected hit bounds plus a 12 px margin through `pickTargetAtScreenPos` and `document.elementFromPoint`, so HUD over the canvas does not count. It reports the centre hit and what answered it, the usable area in px², the usable bounding box, hits 2 px inside each edge of the visible bounds, and the targets that steal the pixels, with counts, including how many pixels the kid's own body and the held glass take. A target may list several correct answers (a portrait is answered by the parent's item `ta_fh_living_mom` or the actor `mama`; the report says which one answered), and those are not counted as stealers. The glass row is labelled `glass: story` (the porch step that carries it), `save` (the save's `held: item_drinking_glass` and the feature's own restore), or `action` (the harness adds `item_drinking_glass` to the snapshot at the kid's feet and starts a pick-up, because no room but the porch authors a glass). The attachment is verified with `stage.getHeldPropOwner` = the player; a glass that is not attached is a harness failure. Overview and follow cameras at 360×800 and 390×844. The framing check restores a living-room step with the kid standing in each neighbour (so the neighbour's door is the story's own), taps that door for real, and records the camera state, the kid's screen position and the projected exits on arrival; `framingSpread` in `proof-report.json` is the difference (max minus min) across the five origins, and an empty spread means identical framing.
- **Grounding and poses.** At every S1 and S6 beat the page measures, for the player and the partner, the lowest vertex of the posed skinned meshes (the procedural fallback's plain meshes in `procedural`) against the root height the stage stands the actor on, the contact shadow disc and a ray to the floor. For sit and bed actions (read once the actor's own sustained action holds, and for a companion such as papa on the sofa once his request exists and holds; a missing measurement is a failure, never a zero offset) it measures the head and hips bones against the footprint of the chair, sofa or bed and the body's direction against the furniture's long axis.
- **S6, the remaining interactions.** Each case restores the story step and drives the real UI at 390×844 with the follow camera, profile `a`, in `procedural` and `enhanced`: pick up water, give it to Abuela, water the big plant, accept the juice and drink it, pick up and put down the glass, close and open the window, eat the banana, sit on the chair and the sofa, the three ball throws, wash hands, go to bed. The input is a real click at the target's projected centre (`E_TAP_MISDIRECTED`, and the Room targets list, if the centre is covered or answered by another target; `I_NO_CANVAS_TARGET` for a target the feature adds on its own, which only the list reaches). It gates: exactly one request of the planned kind, `accepted` first, the request's contacts in the order sent, exactly one `ended` for a one-shot action or exactly one `holding` for a sustained one (the next step's release ends it once), the step reaching the expected one, at most one quest advance, and the scripted state (shutters, bed). Held item and stage owner before and after, the motion id chosen (enhanced) and the kid's visibility and grounding at each beat are recorded. In enhanced the motion chosen must be one of the profile's `cues[step under test]` or none (gated): the host records the step an input was given in and the clip resolver reads only that step's cues, because the engine has already moved on when the action starts. The juice case runs the real flow from `q6NeedThirst` (tap Abuela, drink the water, answer yes, drink the juice) so the kid has walked to Abuela; its first input accepts either water transfer (see S1) and gates the resulting owner. In enhanced, an accepted action the clip resolver was never asked about fails, so a stage-own clip cannot pass as the motion under test. A rejected action ends the wait at once and the remaining inputs of the case (the other ball throws) are still driven. Two enhanced-only control cases (`…-control`) replay the glass and juice cases with a diagnostic that lowers a kid clip whose hips run at adult height to the kid's own, to show which part of the float is the clip's data; the control is never a shipping path. Where the feature plans no action (the window), `I_NO_ACTION_PLANNED` records that as a fact. Full frames and enlarged crops at the accept, each contact and the end are written next to an after-shot.
- **Motion.** In `enhanced` the stage's `actionClipResolver` turns the profile's motion JSON into clips and contact beats through `cues[step]`. A clip is used only if it belongs to that action. Motion is preloaded before mount. The pipeline exports joint names without the scene cast prefix, so body tracks keep their exported names (the prefix is never added back). A morph track carries one flat weights array over N targets, so each target becomes its own `<mesh>.morphTargetInfluences[<target>]` track, and only where the rig's mesh has the same ordered target names. For every selected motion the resolver runs the clip through the stage's exported `bindActionClipToRig` against the real actor rig and logs body tracks bound/total, morph tracks bound/converted and the skipped morph sources with the reason; S6 prints it per input and reads the stage's own `usedClip` for the action. The pure naming, the cat legs, the camera settling test, the coverage judgement and the selection parser have `node --test` tests in `test/unit/` that the default `test` runs.

### Done when: where it is checked

| Story bullet | Checked in |
|---|---|
| 1. Water from Abuela, drink, decline juice, the cat's cycle, the remaining interactions, lighting, clipping, duplicates, occlusion | S1, S2, S3 probes |
| 2. Six rooms, both profiles, offline restart, accessibility parity, cancellation, reduced motion, room changes, no duplicate progress; original and enhanced paths | S3 (profiles, modes), S4 (a to f) |
| 3. Measured budgets with the whole scene; 50,000 triangles, 60 draws, 512 px, 6 loads, DPR 1.5; evidence outside the tree | S3 budgets (gated in starter and enhanced, recorded in procedural); `COQUI_HOUSE_PROOF_OUT` |
| 4. Focused regressions, TypeScript lane checks, no private bytes, paths or previews in Git, existing assets and local tools only | `typecheck`, `build` (release scan), this README; the CI subset in the default `test` |
| 5. Compressed GLBs through Meshopt, decoded and missing counted separately, procedural only as explicit fallback | decode accounting (S3, S1); the `procedural` mode |
| 6. Taps on real props at their interaction points, glass held and at room entry, both cameras and viewports, the named targets | S5 (entry, approach, approach with the glass); S6 for the actions |
| 7. Usable tap area, edge taps, neighbours, cropped kitchen and bathroom doors, framing from a neighbour, misses recorded | S5 and D7 measure and framing tables in `proof-report.json` |
| 8. Picker around porch Abuela, apple, orange, bedroom lamp, patio boy; the two living-room portraits resolve to their parent | S5 `stealers` and the portrait accepted-answer set |

Only the porch step `q7PutGlass` carries the glass in the story. The other rooms are measured with the glass attached by the save or by the harness's own pick-up, labelled in each row.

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
