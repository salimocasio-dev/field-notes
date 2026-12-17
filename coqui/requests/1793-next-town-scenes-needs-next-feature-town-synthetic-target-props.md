## What I need

Coordinate `lane:next-feature-town` with `lane:next-town-stage` (VP12 / `#1794`) so `coqui-next/packages/features/town/test/app-engine-and-audio.test.tsx:1111-1122` no longer requires synthetic dynamic-item positions (`porch_side_table`, `plant_big_planter`, `plant_small_pot_1`, `plant_small_pot_2`) or assumes non-bound front-porch props in `family_house_front`, allowing `lane:next-town-scenes` and `lane:next-town-stage` to bind those 4 front-porch targets directly to their existing 3D props (`front_bistro_table`, `decor_porch_plant`, `decor_street_planter_l`, `decor_street_planter_r`) via `touchAreaId` + `interactive: true` and `linkedPlacementId` resolution.

## Why

`coqui-next/packages/features/town/test/app-engine-and-audio.test.tsx:1111-1122` currently asserts `expect(item?.position).not.toBeNull()` for `porch_side_table`, `plant_big_planter`, `plant_small_pot_1`, and `plant_small_pot_2` in `family_house_front`. Adding `touchAreaId` directly in `lane:next-town-scenes` changes snapshot matching and breaks that cross-lane test until `lane:next-feature-town` and `lane:next-town-stage` update together.

## What I am using meanwhile

Leaving `front_bistro_table`, `decor_porch_plant`, `decor_street_planter_l`, and `decor_street_planter_r` without `touchAreaId` in `@coqui/town-scenes` so `@coqui/feature-town` tests remain green on `#1793`, while tracking the dynamic-item renderer resolution in `coqui/requests/1793-next-town-scenes-needs-next-town-stage-family-house-textures-lighting.md`.

## Order and branch

#1793 (for VP12 / #1794), `lane/next-town-scenes/1793`.
