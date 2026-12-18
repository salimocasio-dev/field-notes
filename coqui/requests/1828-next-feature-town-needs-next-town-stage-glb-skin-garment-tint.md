## What I need

In `@coqui/town-stage` (`lane:next-town-stage`), apply the player's `skinToneId`, `primaryColorId` and `accentColorId` tints to the real Meshy GLB character, inside `buildRiggedCharacter` or in a sibling helper that both callers use. Today `buildRiggedCharacter(bodyGltf, hairGltf, hairModelId, hairColor, registry)` only receives the hair colour, so the skin and the garment colours the learner picks are never drawn on the GLB. The helper should take the resolved skin and garment colours (the same ones `buildFallbackCharacter` already resolves with `resolveSkinToneColor` and `resolveGarmentColor`) and tint the skin, shirt and trousers materials of the cloned rig without touching the shared GLB materials.

## Why

#1828 makes the Character Creator preview draw the same real Meshy GLB that walks the house (`AvatarPreviewScene` now builds it exactly like `buildActorVisual` in `stage-helpers.ts`). The room stage does not tint skin or garments either, so tinting only the preview would make the preview differ from the figure in the house. The two must stay equal, so the tint has to live in `@coqui/town-stage` and reach both the room stage and the creator preview with one change.

## What I am using meanwhile

The creator shows the GLB's baked textures: the body choice is the outfit, and the hair model and hair colour are applied. Skin tone and garment colour choices still change the learner's saved appearance and the plain fallback figure, but not the GLB.

## Order and branch

#1828 (FH03), `lane/next-feature-town/1828`. Needs a `lane:next-town-stage` story; once it lands, `avatar-preview-scene.ts` only needs to pass the appearance colours to the shared helper.
