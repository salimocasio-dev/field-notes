## What I need

In `@coqui/town-scenes` (`lane:next-town-scenes`), make these four front-porch props interactive in `family_house_front`: `front_bistro_table`, `decor_porch_plant`, `decor_street_planter_l` and `decor_street_planter_r`. Give each a `touchAreaId` of your choice (any non-null id makes `glbProp` set `interactive: true`). Feature-town binds the quest targets to these props by their prop `id` or by their `touchAreaId`, so either spelling works without a feature-town change (the tests cover both).

## Why

The Family House quests tap four porch targets (`porch_side_table`, `plant_big_planter`, `plant_small_pot_1`, `plant_small_pot_2`). Feature-town used to emit stand-in items for them, and `@coqui/town-stage` drew each stand-in as a 0.45 m white box. #1828 stops emitting those items and reports the real props instead. Because the four props are `interactive: false`, the stage gives them no hit target, so the stage cannot report a tap on them yet. This request makes the stage report the tap on the prop itself (Q5, Q7 and Q14 use these targets).

## What I am using meanwhile

Feature-town resolves a floor tap that lands inside the prop's footprint (the prop's `bounds3d` plus 0.25 m) as a tap on that target, instead of walking. While a porch prop is the one the quest asks for (highlighted), that area also covers the floor behind it, because a tap on the prop's visible body reaches the floor plane further back (up to 1.35 m per metre of prop height, measured with the real camera at 393x852 and 1280x800). A prop that is not asked for keeps the tight footprint, so a tap at mid height on a prop that is not asked for still walks. The accessible room-targets sheet still lists and acts on all four. Once the props are interactive the stage reports item taps itself, at every height of the prop (this also fixes the mid-height tap gap on props that are not asked for, which the interim widening only covers for the asked-for prop), and the floor-tap path is skipped for them.

## Order and branch

#1828 (FH03), `lane/next-feature-town/1828`. Replaces the older request `1793-next-town-scenes-needs-next-feature-town-synthetic-target-props.md`, which this PR deletes because the feature-town side is done.
