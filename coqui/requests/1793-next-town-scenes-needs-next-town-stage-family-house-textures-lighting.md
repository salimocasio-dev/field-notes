## What I need

Port the renderer-side visual polish from `coqui-house-3d` into `@coqui/town-stage` (`lane:next-town-stage`) for VP12 (#1794):

- **Eliminate remaining dynamic-item white 0.45 m cubes (`stage-helpers.ts:459-466`):** Resolve unresolved snapshot items (`porch_side_table`, `plant_big_planter`, `plant_small_pot_1`, `plant_small_pot_2`, and conditional `porch_umbrella`, `living_empty_glass`) via `descriptor.interactionAnchors?.[itemView.id]?.linkedPlacementId` first (binding taps to the existing 3D prop without spawning any fallback box), and replace any remaining dynamic fallback cube with `buildProceduralPropVisual` instead of a plain white `BoxGeometry(0.45, 0.45, 0.45)`.
- **Orientation-aware west/east wall sculpts (`sculpts.ts` & `room-builder.ts`):** Support Z-running / `rotationY`-rotated framed wall markers and shower glass side partitions so west/east wall frames and side glass screens render full-width instead of narrow edge-on strips.
- Procedural/PBR material textures for `ochre_stucco`, `adoquines_street`, `terracotta_tile`, `azulejo` wainscoting, `bath_mosaic_floor`, `patio_coral_pavers`, and woven rug/mat patterns.
- Warm sunlit interior window panes plus a Caribbean gradient sky dome for outdoor rooms (`family_house_front`, `family_house_patio`).
- Soft fake contact shadows / floor-wall AO and 0.16m interior baseboards, crown moldings, and ceiling vigas matching `coqui-house-3d`.
- Map the `item_flower` procedural fallback to a green potted plant instead of a plain white plaster box when GLBs are absent.

## Why

VP11 (#1793) ported the descriptor-side Family House architecture, furniture grounding, and window/porch extensions in `@coqui/town-scenes` and resolved `patio_ball_small` and `bathroom_sink` in-lane, leaving renderer-side dynamic-item resolution, orientation-aware west/east wall sculpts, materials, textures, lighting, sky dome, moldings, and fallback sculpt polish that belong in `@coqui/town-stage` (`lane:next-town-stage`).

## What I am using meanwhile

Current `@coqui/town-stage` flat palette materials, cutaway room shell, XY-plane north-wall placement for `patio_boy_marker` and `bath_shower_glass_front`, and procedural `sculpts.ts` silhouettes rendered cleanly under VP11 scene descriptors.

## Order and branch

#1793 (for VP12 / #1794), `lane/next-town-scenes/1793`.
