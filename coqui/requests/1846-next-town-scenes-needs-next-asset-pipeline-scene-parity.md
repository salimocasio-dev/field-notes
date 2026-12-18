## What I need

Coordinate updates to the seven affected `sceneRooms` in `coqui-next/tools/asset-pipeline/profile.json` so they match the placements exported by the town scenes package.

| Room | Replacement | Final replacement count |
| --- | --- | ---: |
| `bank_lobby` | `prop_clipboard` → `prop_folders` | 1 |
| `clinic_reception` | `prop_clipboard` → `prop_folders` | 3 |
| `garage_bay` | `prop_clipboard` → `prop_folders` | 2 |
| `pharmacy_counter` | `prop_clipboard` → `prop_folders` | 1 |
| `workplace_office` | `prop_clipboard` → `prop_folders` | 2 |
| `family_house_living` | `prop_clipboard` → `prop_folders` | 2 |
| `family_house_bedroom` | `prop_lightbulb` → `prop_desk_lamp` | 2 |

Validate the active starter catalog against the exact 73 profile entries with `input: "spike"`. Keep the separate 75-model starter provenance check and the exact extended catalog and room inventory parity checks. Regenerate affected receipts as needed.

## Why

Issue #1846 replaces two GLBs that are absent from the shipped spike pack. The active scene inventory now counts the model IDs that rooms actually render, and the current pipeline profile still expects the old placements and 75 active starter models.

## What I am using meanwhile

The shipped folders and desk lamp GLBs. Town scene tests check the substitutions in both registered scenes and scenes converted from canonical content. The pipeline parity check will report the stale profile until the coordinated update lands.

## Order and branch

#1846, `lane/next-town-scenes/1846`.
