# Register services/caption-proxy in the coqui-next workspace

## What I need

- The pnpm workspace globs must include `services/*`.
- The lockfile must carry a `services/caption-proxy` importer (it has zero dependencies).
- The root `test` and `check:*` scripts should run this package's `test` script (`node --test`, which needs Node 22.18 or newer for type stripping) and its `typecheck` script.
- The candidate CI job should run both.

## Why

`@coqui/caption-proxy` lives at `coqui-next/services/caption-proxy/` and has tests and a typecheck, but nothing in the workspace runs them, so CI cannot protect the package.

## What I am using meanwhile

A standalone `package.json` and `tsconfig.json`; the tests run locally with `node --test "test/**/*.test.ts"` and `tsc -p tsconfig.json`.

## Order and branch

Order #1598, branch `lane/next-caption-proxy/1598`.
