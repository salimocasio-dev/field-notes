# next-feature-town needs next-workspace: Register packages/features/town in pnpm-lock.yaml and root package.json

## What I need

1. In `coqui-next/pnpm-lock.yaml`: add the `packages/features/town: {}` importer entry under `importers:`.
2. In `coqui-next/package.json` (for M37 `@coqui/app` integration): add `"@coqui/feature-town": "workspace:*"` when `@coqui/app` wires `@coqui/feature-town`, and update the lockfile cleanly via `pnpm install`.

## Why

Story #1601 (`M30 [Migration] Port @coqui/feature-town full gameplay HUD, character creator, quests & a11y`) adds `coqui-next/packages/features/town/package.json` inside `packages/features/*`, which `next-workspace` owns in `coqui-next/pnpm-lock.yaml` and `coqui-next/package.json`. Lane `lane/next-feature-town/1601` cannot edit files owned by `next-workspace` (which is CODEOWNERS-locked).

## What I am using meanwhile

`@coqui/feature-town` declares zero package-level dependencies in `coqui-next/packages/features/town/package.json`, relying on workspace-hoisted catalog devDependencies (`react`, `react-dom`, `vitest`, `@testing-library/react`, `typescript`) so `pnpm --dir coqui-next install --frozen-lockfile`, typechecking, guardrails, and tests pass without modifying `coqui-next/pnpm-lock.yaml` or `coqui-next/package.json`.

## Order and branch

Order #1601, branch `lane/next-feature-town/1601`.
