## What I need

Give generic rooms the counters, shelves, and other fixtures their items rest on. In `generic-converter.ts`, replace the shared display elevation and `targetMaxDim: 0.36` with support- and item-appropriate placement and scale. Vehicles and full-size chairs should sit on the floor at believable scale beside the learner. Keep interactive bounds and walk targets aligned with the resulting layout.

Complete the authored Family House kitchen, living room, and bathroom supports. Food and tableware should sit on or inside their intended fixtures, living-room items should rest on their furniture, and vanity items should sit on a vanity. Keep wall decor clear of doorway frames.

## Why

The independent #1591 round-two critic flagged all 23 rooms with all 90 requested GLBs loaded. See local run `2026-12-16T21-43-23.170Z-82568` on `55131407a` for `critic-round-2.json` and `report.json`.

- Production-controllable corners show unsupported bank items at `360x800/bank_lobby/se`, a miniature floating sedan at `360x800/garage_bay/sw`, and a chair the size of desk items in a deskless room at `390x844/workplace_office/ne`.
- QA-only Family House views expose suspended food and a plate partly below the tabletop at `360x800/family_house_kitchen/se`, unmounted keys and a slab intersecting the patio frame at `390x844/family_house_living/ne`, and suspended toiletries over the missing vanity at `390x844/family_house_bathroom/ne`. Verify placement from each room’s authored fixed camera as well.

## What I am using meanwhile

The current production descriptors and the local visual report. Reproduce with `COQUI_QA_MODELS="$COQUI_QA_MODELS" pnpm --dir coqui-next test:visual`. Point the variable at a private flat directory with the 90 matching `<id>.glb` filenames from `report.json` under `lifecycle[*].assets`. Confirm 90 loaded at both sizes before comparing frames.

## Order and branch

#1591, `lane/next-visual-qa/1591`.
