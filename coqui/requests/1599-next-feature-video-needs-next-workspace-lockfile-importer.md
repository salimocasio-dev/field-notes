# next-feature-video needs next-workspace: Register packages/features/video in pnpm-lock.yaml and root package.json

## What I need

1. In `coqui-next/pnpm-lock.yaml`: add the `packages/features/video: {}` importer entry under `importers:`.
2. In `coqui-next/package.json` (for M37 `@coqui/app` integration): add `"@coqui/feature-video": "workspace:*"` when `@coqui/app` wires `@coqui/feature-video`, and update the lockfile cleanly via `pnpm install`.

## Why

Issue #1599 (`M28 [Migration] Port @coqui/feature-video isolated YouTube player & transcript parity`) adds `coqui-next/packages/features/video/package.json` inside `packages/features/*`, which `next-workspace` owns in `coqui-next/pnpm-lock.yaml` and `coqui-next/package.json`. Lane `lane/next-feature-video/1599` cannot edit files owned by `next-workspace` (which is CODEOWNERS-locked).

## What I am using meanwhile

`@coqui/feature-video` has zero package-level dependencies in `coqui-next/packages/features/video/package.json`, relying on workspace-hoisted catalog devDependencies (`react`, `react-dom`, `vitest`, `@testing-library/react`, `typescript`) so `pnpm --dir coqui-next install --frozen-lockfile`, typechecking, guardrails, and tests pass without modifying `coqui-next/pnpm-lock.yaml` or `coqui-next/package.json`.

## Order and branch

Order #1599, branch `lane/next-feature-video/1599`.
