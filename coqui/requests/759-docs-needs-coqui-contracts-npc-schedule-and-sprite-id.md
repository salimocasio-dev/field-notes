# Request: Optional NPC room schedule, life-stage gate, spriteId, and room doorway fields in `coqui_contracts`

## What I need

In `coqui/packages/core/coqui_contracts/lib/src/town.dart`, extend `TownNpc` and `TownRoomLayout` with **optional, backwards-compatible** fields (safe defaults when omitted by minimal proof packs `content/town/fr/` and `content/town/ar/`):

1. On `TownNpc`:
   - `final String? homeRoomId;` — default/home room ID inside `homeBuildingId` (e.g., `'family_house_front'`, `'family_house_kitchen'`, `'colmado_interior'`).
   - `final Map<TownTimeBlock, String?> roomSchedule;` (serialized as JSON `Map<String, String?>` keyed by `TownTimeBlock.name`; JSON `null` — or an omitted time-block key — **exclusively** represents absence from stage during that time block; never use a magic `'off_stage'` string in JSON or Dart). Defaults to `const {}` when omitted.
   - `final TownLifeStage? minLifeStage;` — optional minimum life-stage gate using `enum TownLifeStage { a1Kid, a2Adult }` (JSON values `'a1_kid'`, `'a2_adult'`; strict deserialization throwing on unknown values). Defaults to `null` (allowed in any stage).
   - `final String? spriteId;` — optional non-human world sprite ID (e.g., `'ani_coqui'`) for animal/mascot NPCs. When non-null, `feature_town` blits the sprite from `town_world_sprites.bin` (`48×48`) and never passes the NPC through human `CharacterCompositor`.
   - `final TownFlagCondition? requiresFlag;` — optional structured immutable `TownFlagCondition` value class (`final String key; final Object? equals;`), serialized as `{"key": "chosenSpouseId", "equals": "spouse_f"}`. When `equals == null`, checks `worldFlags[key] == true`; when `equals != null`, checks `worldFlags[key] == equals`. Ensures mutually exclusive B2 spouse options (`spouse_f` vs. `spouse_m`) never spawn together.

2. On `TownRoomLayout` (plus new immutable `TownRoomDoorway` value class and enums):
   - `enum TownDoorwayTargetKind { room, townMap }`
   - `enum TownDoorwayDirection { north, south, east, west, exit }` (JSON values `'north'`, `'south'`, `'east'`, `'west'`, `'exit'`; strict deserialization throwing on unknown values)
   - `TownRoomDoorway` with fields:
     - `final String id;`
     - `final TownDoorwayTargetKind targetKind;`
     - `final String? targetRoomId;` — **mutually exclusive target invariant:** when `targetKind == TownDoorwayTargetKind.room`, `targetRoomId` is required and non-empty (and no `targetBuildingId` field exists); when `targetKind == TownDoorwayTargetKind.townMap`, `targetRoomId` MUST be `null` (exiting directly to the Town Map).
     - `final double x, y, w, h;` (picture-space hitbox matching the rendered 3D doorway arch/exit threshold)
     - `final TownDoorwayDirection direction;`
     - `final String? labelKey;` (optional `signs.json` key)
   - On `TownRoomLayout`: `final List<TownRoomDoorway> doorways;` defaulting to `const []` when omitted in JSON.

## Why

Story `#759` ([`docs/proyecto/34-town-v1-game-design.md`](../../docs/proyecto/34-town-v1-game-design.md)) replaces the current `TownA1Layer.npcsForRoom()` filter (`homeBuildingId == currentBuildingId`, which dumped all 7 `family_house` NPCs — including both B2 future spouses — into every room at once) and fixes `coqui_mascota` rendering as a human character (`appearance.bodyId: "ani_coqui"`). It also specifies physical 3D doorways with floor directional chevrons for moving room-to-room and out to the Town Map (`#757`, `#758`).

Adding these as optional fields on `TownNpc` and `TownRoomLayout` keeps minimal proof packs `content/town/fr/` (`#542`) and `content/town/ar/` (`#543`, 1–2 NPCs) backwards-compatible while enabling strict schedule-gated room occupancy (`<= 2` NPCs per interior) and physical doorway navigation in `content/town/es/`, `coqui_world`, and `feature_town`.

## What I am using meanwhile

- `docs/proyecto/34-town-v1-game-design.md` documents the full 26-NPC schedule table, `TownLifeStage`, `spriteId: "ani_coqui"`, `TownFlagCondition` (`requiresFlag`), and per-room `doorways` spec for `#757`, `#758`, and `content/town/es/`.
- **Migration boundary (ES vs. FR/AR):** The backwards-compatible fallback (omitted `roomSchedule` falling back to `homeBuildingId` + `spots`) is **only** for minimal proof packs (`content/town/fr/`, `content/town/ar/` with 1–2 NPCs) and **MUST NOT** be treated as resolving the `content/town/es/` clown-car bug. `content/town/es/npcs.json` MUST be migrated to populate `homeRoomId`, `roomSchedule`, `minLifeStage`, `spriteId`, and `requiresFlag` (enforced by a CI/unit test rejecting any unscheduled `es` NPC) before Town v1 ships.

## Order and branch

- Order: `#759` (docs: Town v1 Room-by-Room Game Design, Cast Placement, Interactive Loop & Visual Shot List)
- Branch: `lane/docs/759`
