## What I need

In `apps/coqui/src/modules/parts/town.tsx` (`lane:app`), pass `previewModels` to `createTownModule`: true when the running build or device actually serves the Town GLBs (for example from `installedModels`, the `town_extended` pack in `apps/coqui/src/start/start.ts`, or the host's model base), false otherwise. `createTownModule` and `TownEntryScreen` already accept `previewModels`; no feature-town change is needed.

## Why

The Character Creator preview now builds the real Meshy rig (#1828), but it only loads models when `previewModels` is true, and the app never passes it, so the live creator keeps the blocky figure. Defaulting it to true whenever an `assets` resolver exists (which the app always passes) broke `e2e/acceptance` ("real offline browser acceptance") with 404s on `/models/body_child_walking.glb` and `/models/hair_short_messy.glb`, because that build ships no models.

## What I am using meanwhile

`previewModels` stays false by default, so builds without models make no model request. The GLB path of the preview is proven by unit tests (`test/avatar-real-model.test.tsx`).

## Order and branch

#1828 (FH03), `lane/next-feature-town/1828`. Needs a `lane:app` story.
