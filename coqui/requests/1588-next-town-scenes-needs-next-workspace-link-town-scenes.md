# Request: Register `@coqui/town-scenes` in `coqui-next` workspace (`lane:next-workspace`)

## What I need

In `coqui-next/pnpm-lock.yaml`, add `assets/town-scenes: {}` under `importers:`, and in `coqui-next/package.json`, add `"@coqui/town-scenes": "workspace:*"` to `devDependencies` (matching `@coqui/content` and `@coqui/contracts`).

## Why

Story `#1588` (M17) introduces `coqui-next/assets/town-scenes/` (`@coqui/town-scenes`) without modifying `coqui-next/package.json` or `coqui-next/pnpm-lock.yaml` (which are owned by `lane:next-workspace` / `.github/CODEOWNERS`). Registering `@coqui/town-scenes` in the root workspace manifest and lockfile will let downstream M18/M19/M20 packages (`@coqui/town-stage`, `@coqui/feature-town`, `@coqui/app`) import `@coqui/town-scenes` directly via `workspace:*`.

## What I am using meanwhile

`coqui-next/assets/town-scenes/package.json` omits `dependencies` and `devDependencies` (matching `coqui-next/packages/core/content/package.json`), resolving hoisted `@coqui/contracts` and `vitest` from root `coqui-next/package.json` without breaking `pnpm --dir coqui-next install --frozen-lockfile`.

## Order and branch

- Issue: `#1588`
- Branch: `lane/next-town-scenes/1588`
