# Request: Add `sign_town_map` to Town `signs.json` content packs

## What I need

In `content/town/<lang>/signs.json` (for `es`, `ar`, `fr`, and any active Town language packs):

Add the `sign_town_map` sign entry:
- `es`: `"sign_town_map": "El pueblo"`
- Localized equivalents in `ar`, `fr`, and any other Town language packs.

## Why

Story #970 (`lane/feature_town/970`) adds visual in-world door signs (`TownDoorwaySign`) on every actionable room doorway, including `exit_to_town_map` / `door_to_town_map` exits leading out to the Town map. `TownDoorwaySign.resolveLabel` checks `pack.signs['sign_town_map']` first before falling back to `pack.language.a11yWords['map']`, `pack.language.tabNames['map']`, or `TownWording.townMapButton`.

## What I am using meanwhile

`TownDoorwaySign.resolveLabel` in `coqui/packages/features/feature_town/lib/src/town_room_chrome.dart` checks `pack.signs['sign_town_map']` and safely falls back to `pack.language.a11yWords['map']`, then `pack.language.tabNames['map']`, then `TownWording.townMapButton`.

## Order and branch

- Order: #970 (`lane:feature_town`)
- Branch: `lane/feature_town/970`
