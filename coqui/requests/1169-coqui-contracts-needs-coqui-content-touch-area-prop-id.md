# Request: pass `propId` through the town pack touch-area validator in `coqui_content`

## What I need

In `coqui/packages/core/coqui_content/lib/src/town_pack/town_pack_room_validator.dart`, the touch-area validator builds `TownTouchArea(id:, itemId:, x:, y:, w:, h:)` and drops the room JSON's `propId`. Pass it through: when `propId` is present it must be a non-empty `String` (otherwise report an issue, for example code `touch_area_bad_prop_id`, and drop the area like other bad fields do); when absent, keep `null`. Add tests for both.

## Why

Story #1169 adds optional `TownTouchArea.propId` to `coqui_contracts` so `feature_town`'s `generic3dRoomSpec` (#1006) can place 3D props from the room JSON's `touchAreas[].propId`. Room JSONs under `content/town/es/rooms/` already carry `"propId"`, but packs loaded through `coqui_content` lose it at validation.

## What I am using meanwhile

Nothing in `coqui_contracts` needs it; `feature_town`'s `generic3dRoomSpec` keeps resolving the prop from `TownTouchArea.itemId` via `TownItemSprites.spriteFor(...)` and `propIdOverrides`.

## Order and branch

`#1169` on `lane/coqui_contracts/1169`. Target lane `lane:coqui_content`, after #1169 merges.
