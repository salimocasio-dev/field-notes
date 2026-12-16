# Request: Register `@coqui/town-overlays` in `coqui-next` workspace (`lane:next-workspace`)

## What I need

In `coqui-next/pnpm-lock.yaml`, add `assets/town-overlays: {}` under `importers:`, and in `coqui-next/package.json`, add `"@coqui/town-overlays": "workspace:*"` to `devDependencies` (matching `@coqui/content` and `@coqui/contracts`).

## Why

Story `#1589` (M18) introduces `coqui-next/assets/town-overlays/` (`@coqui/town-overlays`) without modifying `coqui-next/package.json` or `coqui-next/pnpm-lock.yaml` (which are owned by `lane:next-workspace` / `.github/CODEOWNERS`). Registering `@coqui/town-overlays` in the root workspace manifest and lockfile will let downstream M20/M30/M36 packages (`@coqui/feature-town`, `@coqui/app`, `@coqui/e2e`) import `@coqui/town-overlays` directly via `workspace:*`.

## What I am using meanwhile

`coqui-next/assets/town-overlays/package.json` omits `dependencies` and `devDependencies` (matching `@coqui/town-scenes` and `@coqui/content`), resolving hoisted `@coqui/contracts`, `@coqui/content`, and `vitest` from root `coqui-next/package.json` without breaking `pnpm --dir coqui-next install --frozen-lockfile`.

## Order and branch

- Issue: `#1589`
- Branch: `lane/next-town-overlays/1589`
