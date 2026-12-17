# Declare @coqui/feature-profile dependencies in workspace lockfile

## What I need

Declare `@coqui/feature-profile`'s runtime/workspace dependencies (`@coqui/contracts`, `@coqui/ui`, `@coqui/wiring`, `react`) and dev/test dependencies (`@coqui/testing`, `@testing-library/jest-dom`, `@testing-library/react`, `@testing-library/user-event`, `@types/node`, `@types/react`, `jsdom`, `typescript`, `vitest`) in `coqui-next/packages/features/profile/package.json` and update `coqui-next/pnpm-lock.yaml`.

## Why

Story #1600 (`lane:next-feature-profile`) is restricted to `coqui-next/packages/features/profile/**` and may not edit `coqui-next/pnpm-lock.yaml` (owned by `next-workspace`). Currently `package.json` omits its `dependencies`/`devDependencies` and relies on root `coqui-next/package.json` workspace dependencies so `--frozen-lockfile` passes without touching the lockfile.

## What I am using meanwhile

`@coqui/feature-profile` resolves workspace packages and test tooling from root `coqui-next/package.json` `devDependencies`.

## Order and branch

Order #1600, branch `lane/next-feature-profile/1600`.

## Status (#1718)

The `packages/features/profile` importer is in `pnpm-lock.yaml` and in sync. What is left is the dependency block in `packages/features/profile/package.json`. That block and its lockfile importer must land in the same pull request: one atomic dependency story that holds `lane:next-feature-profile` and `lane:next-workspace`, labelled `multi-package-ok`, on a `story/<n>` branch (`tools/lanes.json` `lockfile_rules`).
