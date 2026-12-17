## What I need

1. For #1738, use the verified inventory from #1731 for the Family House cast, the five child bodies and the three animals. Extract reusable motion from the four private references. Keep those reference scenes out of the installed pack. Update catalog IDs, the asset profile, offline inventory and starter manifest together when the cast changes.
2. Coordinate with the content owner to set `appearance.hairColorId` to `hair_silver` for `abuela` and `abuelo` in `content/town/es/npcs.json`. Preserve their existing gear and schedules, including Abuelo’s home in `plaza_square`.
3. For #1737, resolve quest targets through the current scene’s interaction anchors. Use the distinct contacts for the large and small patio balls without hard-coding an offset. Bind the empty glass above its support (using `porch_chair_empty_glass_on_chair` for the chair state and `porch_chair_empty_glass` on the bistro table), keeping the glass and furniture independently selectable.

## Why

The active pack pins per-room model counts. The two grandparents still have blonde hair in their content records. The feature currently derives some scripted targets from a neighboring prop, so the target can drift or the furniture can intercept taps on the glass.

## What I am using meanwhile

The baseline catalog contains 75 starter models and 29 extended models. Family House keeps the starter inventory and uses the existing `hair_silver` stage palette for Abuela. Each room exposes its own `interactionAnchors` keyed by quest or placement ID.

## Order and branch

#1736 on `lane/next-town-scenes/1736` supplies the scene data. #1737 and #1738 consume it after their dependencies clear. Keep source models, example scenes and previews private.
