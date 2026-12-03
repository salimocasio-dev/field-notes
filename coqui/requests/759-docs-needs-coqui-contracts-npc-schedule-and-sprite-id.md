# Request: Optional NPC room schedule, life-stage gate, spriteId, and room doorway fields in `coqui_contracts`

## What I need

In `coqui/packages/core/coqui_contracts/lib/src/town.dart`, extend `TownNpc` and `TownRoomLayout` with **optional, backwards-compatible** fields (defaulting safely when omitted in existing JSON packs such as `content/town/fr/` and `content/town/ar/`):

1. On `TownNpc`:
   - `final String? homeRoomId;` — default/home room ID inside `homeBuildingId` (e.g., `'family_house_front'`, `'family_house_kitchen'`, `'colmado_interior'`).
   - `final Map<TownTimeBlock, String?> roomSchedule;` (serialized as JSON `Map<String, String?>` keyed by `TownTimeBlock.name`; `null` or `'off_stage'` means absent from stage during that time block). Defaults to `const {}` when omitted.
   - `final String? minLifeStage;` — optional minimum life-stage gate (`'a1_kid'` or `'a2_adult'`). Defaults to `null` (allowed in any stage).
   - `final String? spriteId;` — optional non-human world sprite ID (e.g., `'ani_coqui'`) for animal/mascot NPCs. When non-null, `feature_town` blits the sprite from `town_world_sprites.bin` (`48×48`) and never passes the NPC through human `CharacterCompositor`.
   - `final String? requiresFlag;` — optional `TownSave.worldFlags` key/value predicate or flag key (e.g., `'chosenSpouseId=spouse_f'`) so mutually exclusive B2 spouse options (`spouse_f` vs. `spouse_m`) never spawn together.

2. On `TownRoomLayout` (plus a new immutable `TownRoomDoorway` value class):
   - `TownRoomDoorway` with fields:
     - `final String id;`
     - `final String targetRoomId;` (or `'__town_map__'` / optional `String? targetBuildingId` when exiting to the Town Map or an exterior street)
     - `final double x, y, w, h;` (picture-space hitbox matching the rendered 3D doorway arch/exit threshold)
     - `final String direction;` (`'north'`, `'south'`, `'east'`, `'west'`, or `'exit'`)
     - `final String? labelKey;` (optional `signs.json` key)
   - On `TownRoomLayout`: `final List<TownRoomDoorway> doorways;` defaulting to `const []` when omitted in JSON.

## Why

Story `#759` ([`docs/proyecto/34-town-v1-game-design.md`](../../docs/proyecto/34-town-v1-game-design.md)) replaces the current `TownA1Layer.npcsForRoom()` filter (`homeBuildingId == currentBuildingId`, which dumped all 7 `family_house` NPCs — including both B2 future spouses — into every room at once) and fixes `coqui_mascota` rendering as a human character (`appearance.bodyId: "ani_coqui"`). It also specifies physical 3D doorways with floor directional chevrons for moving room-to-room and out to the Town Map (`#757`, `#758`).

Adding these as optional fields on `TownNpc` and `TownRoomLayout` keeps `content/town/fr/` (`#542`) and `content/town/ar/` (`#543`) 100% backwards-compatible while enabling strict schedule-gated room occupancy (`<= 2` NPCs per interior) and physical doorway navigation in `content/town/es/`, `coqui_world`, and `feature_town`.

## What I am using meanwhile

- `docs/proyecto/34-town-v1-game-design.md` documents the full 26-NPC schedule table, `minLifeStage`, `spriteId: "ani_coqui"`, `requiresFlag` (`chosenSpouseId`), and per-room `doorways` spec for `#757`, `#758`, and `content/town/es/`.
- Until a `coqui_contracts` / `coqui_world` lane implements these fields on `TownNpc` and `TownRoomLayout`, existing packs omit them and `feature_town` / `coqui_world` fall back to `homeBuildingId` + `spots` only where not yet migrated.

## Order and branch

- Order: `#759` (docs: Town v1 Room-by-Room Game Design, Cast Placement, Interactive Loop & Visual Shot List)
- Branch: `lane/docs/759`
