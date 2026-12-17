## What I need

Follow-up catalog, asset-pack, and content updates that sit outside `@coqui/town-scenes` for Family House cast alignment:

1. **Family House workshop actors & motion-reference promotion (`asset-pipeline` / `manifests` / `model-catalog`):** Evaluate promoting the prepared Family House actor set (`house_abuela`, `house_abuelo`, `house_mami`, `house_papi`, `house_sofia`, `house_body_abuela`, `house_body_abuelo`, `house_body_mami`, `house_body_papi`, `house_body_sofia`, `house_cat`, `house_coqui`, `house_dog`) and their verified locomotion/drink/handoff motion-references from the starter inventory once `#1731` / `#1732` contracts land.
2. **Silver grandparent hair token (`content` / `npcs.json`):** Update `abuela` and `abuelo` `hairToken` in `coqui-next/content/town/es/npcs.json` to `hair_silver` so content metadata matches `GRANDPARENT_HAIR_TOKEN_ID` (`hair_silver`) already implemented in `town-stage` palette and wired on `abuela` in `family_house_front` and `family_house_kitchen`.
3. **Abuelo & Family cast pack parity (`asset-pipeline` / `model-catalog`):** Because `SCENE_MODEL_INVENTORY` and `profile.json` pin exact per-room model counts (`check:assets`), adding an `abuelo` NPC anchor to `plaza_square` or expanding Family House room NPC casts (`mama` / `papa` / `abuelo`) requires updating `profile.json`, `offline.ts`, and `manifests/starter-assets.json` together.

## Why

- `@coqui/town-scenes` stays strictly within starter-pack IDs and per-room `SCENE_MODEL_INVENTORY` parity (`pnpm check:assets`), so adding new `house_*` model IDs or adding an `abuelo` NPC entry directly in this lane would break published pack parity checks.
- Cross-room visual consistency needs `abuelo` and `abuela` aligned on `hair_silver` across content data (`npcs.json`) and scene descriptors (`family-house-a.ts` now uses `GRANDPARENT_HAIR_TOKEN_ID = 'hair_silver'` on `abuela`).

## What I am using meanwhile

- Existing starter-pack character body/hair IDs and `hair_silver` material token already supported by `town-stage/src/palette.ts`.
- Verified baseline measurements across the 104 starter models plus `SceneInteractionAnchor` mappings on `TownSceneDescriptor.interactionAnchors` and `FAMILY_HOUSE_INTERACTION_ANCHORS`.

## Order and branch

- `#1736`, `lane/next-town-scenes/1736` (follow-up after `#1736` and `#1731` / `#1732` merge).
