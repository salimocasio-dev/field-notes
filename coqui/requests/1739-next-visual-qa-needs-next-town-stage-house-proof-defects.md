## What I need

The Family House proof (`pnpm --dir coqui-next --filter @coqui/town-visual-qa test:proof`) fails on these stage defects. Each has a gate or a recorded finding, so the fix can be checked by running it again.

1. **The living-room cat never walks** (`E_CAT_CYCLE`, `E_CAT_NO_MOVE`). `buildAnimalObstacles` in `animal-motion.ts` skips a floor covering only when it is over 2.5 m in both directions. `living_caribbean_rug` is 3.6 × 2.4 m and 1.8 cm high, so it counts as furniture under the cat and `canTravel` stays false. Skip props by height (a rug is flat), not by footprint.
2. **Ball throws are rejected** (`E_ACTION_UNSUPPORTED`). The feature plans `playBall` for `q12Ball1`, `q12Ball2` and `q12Ball3`. `TOWN_HOUSE_ACTION_NAMES` in `town-action-catalog.ts` does not list it, so the story advances with no throw on screen.
3. **Over 60 draw calls in all six rooms** (`E_BUDGET_DRAWS`), overview camera, whole room visible. With the prepared house models: porch 90, living room 104, kitchen 92, bedroom 69, bathroom 65, patio 68. The starter models and the fallback art have nearly the same counts, so the room shells and effects are the main cost, not the models.
4. **Over 50,000 triangles** (`E_BUDGET_TRIANGLES`): patio 52,241 with the prepared house models. Every other room is under the limit, and so are all six rooms with the starter models.
5. **Apple and orange cannot be tapped** (`E_TAP_NO_AREA`) in the kitchen follow camera. Abuela stands in front of both at `q9CheckAbuela`, at room entry and at the approach. In overview the orange also has no usable area, and the apple has at most 10 CSS px².
6. **Small or stolen taps** at 360 × 800. In overview the living-room phone has 48 usable CSS px² and the paper 68. With the glass in hand at the approach, that falls to 28 and 47, and the center of the phone (overview) and of the paper (follow) picks the living-room table. The bathroom door's center picks the player at its approach in follow. On entry in follow, the bedroom and bathroom doors are off screen. A minimum on-screen tap size would cover most of this.
7. **The bed hides the learner** (`E_PLAYER_HIDDEN`, `E_SUSTAINED_POSE_OFF`). With the prepared motion the learner lies 84° across the bed, and only hair shows at its left edge. The hip-height request to `next-asset-pipeline` may be part of this. That was not tested separately.
8. **`prop_clipboard` is never requested** (`E_EXPECTED_NOT_DECODED`). `shippedModelId` maps it to `prop_folders`, but the house profile places both. Drop the mapping or correct the profile.
9. **Companion Mamá is not the dressed Mamá** (`E_COMPANION_NOT_DRESSED`). In rooms where she is not a scene NPC she uses the starter body and separate hair, so she changes appearance between rooms.

## Why

#1739 asks for the cat's full cycle, the remaining house interactions, and enforced frame budgets with the whole room visible.

## What I am using meanwhile

The proof keeps failing on items 1, 2, 3, 4 and 8, and records the others. No threshold was loosened. The default `pnpm test` runs a small subset that does not depend on these fixes.

## Order and branch

#1739, `lane/next-visual-qa/1739`.
