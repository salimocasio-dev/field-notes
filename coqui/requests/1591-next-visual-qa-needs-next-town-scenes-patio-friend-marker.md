## What I need

Resolve the Family House patio's friend marker and Sofía, the sister, as distinct identities. The friend target teaches `item_friend` / `amigo`. Its occupied position currently belongs to `hermana`, whose canonical role is `sister`.

## Why

#1591 checks the vocabulary identity attached to model-less markers that the stage hides at occupied NPC anchors. On the unmodified fixed camera at 360×800, the friend marker has canonical center (243.82, 419.06) CSS px. A pick at (244, 419) returns actor `hermana` while Sofía is present. The normal actor snapshot without Sofía is a separate test of the marker's item identity.

Run `pnpm --dir coqui-next --filter @coqui/town-visual-qa test` and inspect `E_NPC_MARKER_IDENTITY family_house_patio/item:ta_fh_patio_friend` plus the patio's `authored`, `markers`, and `withoutOccupants` observations in the resulting `report.json`.

## What I am using meanwhile

The canonical Spanish pack, both actor snapshots, and strict failure for the populated vocabulary identity.

## Order and branch

#1591, `lane/next-visual-qa/1591`.
