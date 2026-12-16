## What I need

Render recognizable geometry for architectural targets and readable representations for targets currently shown as blank easels. Keep wall-mounted visuals attached to their supporting walls through cutaway changes. Use outdoor threshold visuals that keep the player visible during approach and traversal while preserving the doorway interaction.

Verify the player and NPCs in motion through idle, walking, and the return to idle. The critic’s stills show wide-arm T- or A-shaped stances. Check actual playback and rig behavior before assigning a cause. Keep dynamic shadow maps disabled and preserve the stage’s existing mobile rendering limits.

## Why

The independent #1591 round-two critic flagged all 23 rooms with all 90 requested GLBs loaded. See local run `2026-12-16T21-43-23.170Z-82568` on `55131407a` for `critic-round-2.json` and `report.json`.

- Production-controllable corners show dark architectural boxes at `360x800/home_doorstep/se`, blank shoreline easels at `390x844/beach_shore/sw`, and a freestanding window left behind when its wall cuts away at `390x844/home_living/nw`. The south door panel obscures the player at `360x800/park_path/se`.
- The six Family House rooms use QA-only corners. For example, `360x800/family_house_kitchen/se` shows wide-arm stances on the player and NPCs. Verify idle and movement from the authored fixed camera.

## What I am using meanwhile

The production stage and the local visual report. Reproduce with `COQUI_QA_MODELS="$COQUI_QA_MODELS" pnpm --dir coqui-next test:visual`. Point the variable at a private flat directory with the 90 matching `<id>.glb` filenames from `report.json` under `lifecycle[*].assets`. Confirm 90 loaded at both sizes before comparing frames.

## Order and branch

#1591, `lane/next-visual-qa/1591`.
