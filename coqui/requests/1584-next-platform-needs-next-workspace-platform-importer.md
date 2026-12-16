# Record the platform and progress importers in the next workspace lockfile

## What I need

Commit the two empty importers that `pnpm install --frozen-lockfile` adds to
`coqui-next/pnpm-lock.yaml`:

- `packages/core/platform: {}`
- `packages/core/progress: {}`

## Why

Story #1584 adds `coqui-next/packages/core/platform`, and `packages/core/progress` has no importer
either. Until both are recorded, every install leaves the lockfile modified. The file belongs to
lane `next-workspace`.

## What I am using meanwhile

The lockfile is left untouched from this lane.

## Order and branch

Order #1584, branch `lane/next-platform/1584`.
