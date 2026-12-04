# Request: Require `roomSchedule` on every `es` Town NPC once `#761` lands

## What I need

In `coqui/packages/core/coqui_content/lib/src/town_pack_loader.dart`, require every NPC in the `es` pack (`lang == 'es'`) to provide a non-empty `roomSchedule` (reporting a validation issue when missing), while continuing to allow `fr` and `ar` packs to omit `roomSchedule`. Add unit tests covering missing `roomSchedule` rejection for `es` and allowance for `fr`/`ar`.

## Why

The original request `coqui/requests/760-coqui-contracts-needs-coqui-content-npc-schedule-and-doorways.md` specified two language rules: `es` must reject an NPC without a schedule, while `fr` and `ar` may omit it. Order `#844` loaded and validated all new `#760` fields (`homeRoomId`, `roomSchedule`, `minLifeStage`, `spriteId`, `requiresFlag`, `doorways`), but deferred rejecting omitted `es` schedules because `content/town/es/npcs.json` is populated in `#761` *after* `#844` merges. Once `#761` lands, flip this loader check on so `es` cannot regress to unscheduled NPCs.

## What I am using meanwhile

`town_pack_loader.dart` parses and validates `roomSchedule` whenever present (catching unknown rooms, blank room IDs, and unknown time blocks) and leaves omission allowed so existing `content/town/es/npcs.json` tests stay green until `#761` populates all 26 Spanish NPCs.

## Order and branch

- Filed by: `#844` (`lane/coqui_content/844`)
- Follow-up story: `#853` (`lane:coqui_content`, branch `lane/coqui_content/853`, blocked until `#761` merges)
