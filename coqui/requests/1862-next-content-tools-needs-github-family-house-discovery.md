## What I need

Add `family_house` to the Quest Factory CI matrix using the canonical content pack at `coqui-next/packages/core/content/quests/family_house/`. Keep discovering legacy local packs from `coqui-next/tools/content-verification/quests/`. Include an assertion for discovery and for changed-pack Mermaid comments in the CI planner tests.

## Why

The Quest Factory workflow calls `.github/scripts/quest_ci.py`. Its pack discovery currently scans only the legacy local directory, where names must be lowercase kebab case. It plans `qa-kitchen-tour` for this branch and omits the authored Family House pack. The verifier already accepts the exact `family_house` selector.

## What I am using meanwhile

Run `pnpm --dir coqui-next/tools/content-verification --silent verify:quest family_house` directly. The command verifies the authored pack and saves its report and artifacts locally.

## Order and branch

#1862 on `lane/next-content-tools/1862`. CI planning is owned by the `github` lane.
