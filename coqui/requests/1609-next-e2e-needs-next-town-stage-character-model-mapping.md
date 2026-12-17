# Resolve the starter character appearance to a shipped model

## What I need

Map saved character appearance IDs to the starter model IDs in Town stage
rendering and preloading. Preserve the appearance IDs already stored in
progress and backup files.

## Why

M38 #1609 built the production app with the verified M16 stage in
`COQUI_STARTER_PACK_DIR`. After the welcome, select Girl with the default
Casual outfit and start Town. The running Family House requests
`/models/body_child.glb` and receives 404. The stage reads the raw appearance
body ID in `stage-helpers.ts`; the starter catalog includes
`body_child_walking`. The request reproduces after cold reload.

## What I am using meanwhile

The browser check reports the missing model and exits unsuccessfully. It
observed the real Family House front, 13 successful local GLB loads and
six reachable room records in the packaged graph. It never substitutes a GLB.

## Order and branch

M38 #1609, `lane/next-e2e/1609`.
