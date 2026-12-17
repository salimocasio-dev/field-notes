## What I need

Add `"verify:quest": "pnpm --filter @coqui/content-verification --silent verify:quest"` to `coqui-next/package.json` so `pnpm --dir coqui-next --silent verify:quest <questId>` forwards the quest ID and emits the package's JSON verdict.

## Why

QF11 calls for a workspace entry point. The workspace manifest is owner-locked and outside the content tools lane.

## What I am using meanwhile

`pnpm --dir coqui-next/tools/content-verification --silent verify:quest qa-kitchen-tour`.

## Order and branch

#1769 on `lane/next-content-tools/1769`.
