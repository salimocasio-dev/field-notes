# Request: Read the new NPC and doorway fields in the Town pack loader

## What I need

In `coqui/packages/core/coqui_content/lib/src/town_pack_loader.dart`, `_validateNpcs` (line 2449) builds each `TownNpc` field by field (line 2560), and `_validateRooms` (line 2747) builds each `TownRoomLayout` field by field (line 2874). A loaded pack drops the new fields until the loader reads them.

Please read these fields:

- On each NPC: `homeRoomId`, `roomSchedule`, `minLifeStage`, `spriteId`, `requiresFlag`.
- On each room: `doorways`.

Please report issues (not exceptions) for:

- an unknown room id in `homeRoomId`, in `roomSchedule`, or in a doorway's `targetRoomId`;
- a `homeRoomId` that is not inside the NPC's `homeBuildingId`;
- an unknown time block, life stage, doorway direction or doorway target kind;
- a blank room id in `roomSchedule`;
- a doorway that breaks the target rule (a `room` doorway needs a `targetRoomId`, a `townMap` doorway must have none);
- a doorway hitbox that falls outside the room;
- a doorway `labelKey` that is not in the pack's signs.

Two things about order. Rooms must be known before NPCs are checked: today `_validateNpcs` only gets `buildingIds` (line 1708), so it needs the room ids too. Signs are already checked before rooms and passed in (line 1688), so the label check can use them.

Two language rules. The `es` pack must reject an NPC that has no schedule. The `fr` and `ar` packs may omit it.

The room merge code (`_cloneRoomMap` and the list merge near line 1619) only knows `touchAreas`, `signAnchors` and `dynamicOverlays`. Please decide whether `doorways` should merge by id the same way.

## Why

Story #760 adds the fields to `TownNpc` and `TownRoomLayout` in `town.dart`. They are optional, so old JSON still loads. But the loader does not copy them, so a real pack would silently lose its schedules and doorways. Story #761 (the `es` content) and story #762 (the rendering) cannot work until this merges.

## What I am using meanwhile

Nothing. The new fields are in `town.dart` and tested there. No pack uses them yet, so nothing breaks.

## Order and branch

- Order: after #760. It must merge before #761 and #762.
- Branch: `lane/coqui_content/<order number>`
