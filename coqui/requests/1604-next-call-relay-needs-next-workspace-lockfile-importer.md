# Include the call relay package in the workspace lockfile

## What I need

Add the `services/call-relay` importer (no dependencies) to
`coqui-next/pnpm-lock.yaml` during the next workspace sync.

## Why

The call relay lane cannot update the shared lockfile. An install can otherwise
add an untracked change to the importer list.

## What I am using meanwhile

The package declares no dependencies and uses the workspace's existing
TypeScript and Node typings. Its tests and typecheck pass without a new
dependency.

## Order and branch

Order #1604, branch `lane/next-call-relay/1604`.
