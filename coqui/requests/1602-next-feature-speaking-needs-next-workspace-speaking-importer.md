# Add @coqui/feature-speaking workspace importer in coqui-next/package.json and pnpm-lock.yaml

## What I need

In `coqui-next/package.json` (`next-workspace` lane) and `coqui-next/pnpm-lock.yaml`, register `"@coqui/feature-speaking": "workspace:*"` and run `pnpm install` (without `--frozen-lockfile`) so `pnpm-lock.yaml` adds `packages/features/speaking: {}` (the same importer sync `#1684` performed for `apps/coqui`), and wire `createSpeakingModule()` into `APP_MODULES` in `coqui-next/apps/coqui/src/modules/registry.ts` in M37.

## Why

Story `#1602` creates `coqui-next/packages/features/speaking` and may not edit `coqui-next/package.json`, `coqui-next/pnpm-lock.yaml`, or `coqui-next/apps/coqui/**`.

## What I am using meanwhile

`coqui-next/packages/features/speaking/package.json` omits package-level dependencies so `pnpm install --frozen-lockfile` passes today, while running `pnpm install` without `--frozen-lockfile` adds `packages/features/speaking: {}` to `coqui-next/pnpm-lock.yaml` (which `next-workspace` owns). Consumers can import `@coqui/feature-speaking` once M37 registers it in the workspace root/app manifest.

## Order and branch

Order #1602, branch `lane/next-feature-speaking/1602`.
