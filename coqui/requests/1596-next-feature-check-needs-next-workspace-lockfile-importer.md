# Include the assessment package in the workspace lockfile

## What I need

Add the `packages/features/check` importer to `coqui-next/pnpm-lock.yaml`
during the next workspace sync.

## Why

The feature lane cannot update the shared lockfile. An install can otherwise
add an untracked change to the importer list.

## What I am using meanwhile

The package uses the existing workspace dependencies. Its frozen install
passes without a new dependency.

## Order and branch

Order #1596, branch `lane/next-feature-check/1596`.
