## What I need

Port the renderer-side visual polish from `coqui-house-3d` into `@coqui/town-stage` (`lane:next-town-stage`) for VP12 (#1794):

- Procedural/PBR material textures for `ochre_stucco`, `adoquines_street`, `terracotta_tile`, `azulejo` wainscoting, `bath_mosaic_floor`, `patio_coral_pavers`, and woven rug/mat patterns.
- Warm sunlit interior window panes plus a Caribbean gradient sky dome for outdoor rooms (`family_house_front`, `family_house_patio`).
- Soft fake contact shadows / floor-wall AO and 0.16m interior baseboards, crown moldings, and ceiling vigas matching `coqui-house-3d`.
- Map the `item_flower` procedural fallback to a green potted plant instead of a plain white plaster box when GLBs are absent.

## Why

VP11 (#1793) ported the descriptor-side Family House architecture, furniture grounding, and window/porch extensions in `@coqui/town-scenes`, leaving only renderer-side materials, textures, lighting, sky dome, moldings, and fallback sculpt polish that belong in `@coqui/town-stage` (`lane:next-town-stage`).

## What I am using meanwhile

Current `@coqui/town-stage` flat palette materials, cutaway room shell, and procedural `sculpts.ts` silhouettes rendered cleanly under VP11 scene descriptors.

## Order and branch

#1793 (for VP12 / #1794), `lane/next-town-scenes/1793`.
