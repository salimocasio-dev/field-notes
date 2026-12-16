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

Use Node 22.18 or newer and the workspace's pinned pnpm. The runner uses local Playwright Chromium when installed, or installed Google Chrome. CI uses installed Chrome with SwiftShader and WebGL enabled. Set `COQUI_QA_CHROME` to an installed Chrome executable if needed. The test host blocks remote requests and disables stage SFX.

The runner checks `coqui-next/assets/models` by default. Point `COQUI_QA_MODELS` at a local directory of GLBs to capture those assets. For example, point it at the original spike's `public/models` directory for a visual round. The report records files discovered and the models that actually loaded or were unavailable by ID. A missing file uses production procedural or character fallback rendering. A file in the inventory that fails to load is a browser failure. CI can check geometry and input with an empty model inventory. Use real local models for visual sign-off and record the asset source in the critic's notes.

The lockfile remains in the workspace lane. pnpm 10 may materialize an empty importer for this dependency-free test package during frozen install. Keep that generated lockfile change out of this lane.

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

The capture and report steps adapt `world-taste-check.mjs` and `verify-e2e.mjs` from the Coquí House prototype. Every run writes a new ignored `test-results/<run-id>/` directory. A visual run writes 184 CSS-resolution PNGs and eight labeled contact sheets when coverage is complete. Use `report.md` to open the sheets and `report.json` for shot keys, source commit, raw frame metrics, production camera evidence, errors, and asset coverage. The prototype's luminance and saturation flags are prompts for a critic to inspect the images.

1. An independent critic opens the contact sheets and the full PNG for each room and angle at both sizes. Compare each with the closest approved art reference or source-spike frame. Check light and shadow direction, texture and scale, legibility at the phone crop, grounded feet and props, and believable surfaces and placement.
2. Copy the run's shot keys into a fresh critic-round JSON using the template command. Supply the reviewer, round number, reference and specific observation for each shot. Record each defect with `kind` (`fake`, `clipping`, `floating`, or `other`), `subject`, and `detail`. Use an empty list only for an inspected frame with no defects.
3. Return actionable findings to the owning lane. Compare the new images with the previous run after each fix round and record findings against the new run and commit. After two unsuccessful fix rounds, ask the owning lane to reconsider the approach.
4. Run the critic check on the latest report and completed notes. It rejects incomplete shot coverage, any reported defect, and unresolved browser invariants. The harness leaves critic sign-off pending until a separate reviewer records the result.

```sh
pnpm --dir coqui-next --filter @coqui/town-visual-qa check:critic /absolute/path/report.json /absolute/path/critic-round.json --template
pnpm --dir coqui-next --filter @coqui/town-visual-qa check:critic /absolute/path/report.json /absolute/path/critic-round.json
```
