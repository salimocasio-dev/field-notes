# Inventory the document import worker in the production starter

## What I need

Account for the production document import worker and its contributors in the
asset pipeline's starter release inventory and licence receipt. Run `assemble`
and `check-release` with the real private models afterward.

## Why

M38 #1609 reproduced a build failure from the production release plugin after
the pipeline verified the source models. Run
`node tools/asset-pipeline/src/cli.ts assemble --models "$PRIVATE_MODELS" --dest "$STARTER_DIST"`
from `coqui-next` with calls and optional media unset. The current failure is
`Uncredited Vite output: assets/document-import.worker-DLXXNjvZ.js` from
`coqui-release-license-inventory`. The output hash may change.

## What I am using meanwhile

The pipeline's M16 `stage` and `check:assets --stage` commands passed for 775
files. The acceptance package can build the app directly with that verified
stage via `COQUI_STARTER_PACK_DIR`, and can exercise a future assembled output
via `COQUI_ACCEPTANCE_DIST`.

The staged pack has no Check recording files. The standard public app build
exercises the shipped reading paper. The missing recording integration is
already tracked in `1608-next-app-needs-next-asset-pipeline-check-recordings-and-call-worklet.md`.

## Order and branch

M38 #1609, `lane/next-e2e/1609`.
