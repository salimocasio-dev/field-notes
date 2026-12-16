## What I need

Make the active Family House bedroom pillow (`ta_fh_bedroom_pillow`) independently tappable with its own item target. Keep the bed and pillow available to the learner.

## Why

#1591 exercises production picks at canonical targets. On the unmodified fixed camera at 360×800, the pillow's independently projected center was (118.50, 351.93) CSS px and its rendered proxy center was (118, 352). At 390×844, the canonical center was (130.11, 371.28). The raycaster returned `ta_fh_bedroom_bed`. No sampled canonical face point picked the pillow within 4 CSS px. The four-angle sweep also reproduced the blocked pillow at both 360×800 and 390×844.

Run `pnpm --dir coqui-next --filter @coqui/town-visual-qa test` and inspect `E_PICK_MISMATCH family_house_bedroom/item:ta_fh_bedroom_pillow` and the bedroom's `authored` probes in the resulting `report.json`. The failure also reproduces with the reference spike GLBs.

## What I am using meanwhile

The production descriptor, live bed and pillow proxies, and strict failure in Town QA.

## Order and branch

#1591, `lane/next-visual-qa/1591`.
