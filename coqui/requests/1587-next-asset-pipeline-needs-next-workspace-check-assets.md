# Expose the starter asset check in the Next workspace

## What I need

Add a root `check:assets` script to `coqui-next/package.json` that delegates to
`pnpm --filter @coqui/asset-pipeline --fail-if-no-match run check:assets`.
Register `tools/asset-pipeline: {}` in the frozen lockfile importer list the
next time the workspace refreshes it. The package has zero direct dependencies.

## Why

Order #1587 needs a named asset budget and provenance check that developers and
CI can call from the workspace root.

## What I am using meanwhile

Run `pnpm --dir coqui-next --filter @coqui/asset-pipeline run check:assets` from
the repository root. The package's `build` script also runs the check through
the existing recursive workspace build.

## Order and branch

Order #1587, branch `lane/next-asset-pipeline/1587`.
