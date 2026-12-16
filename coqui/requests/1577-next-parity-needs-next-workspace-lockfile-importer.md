# Record the parity workspace importer

## What I need

Add the empty `tools/parity: {}` importer to `coqui-next/pnpm-lock.yaml` for the dependency-free `@coqui/parity` package.

## Why

M06 (#1577) adds a private package under the existing `tools/*` workspace glob. pnpm 10.34.9 passes frozen installation and adds the empty importer to the working lockfile.

## What I am using meanwhile

The current workspace glob and root TypeScript toolchain. Replay also runs directly with Node and has zero package dependencies.

## Order and branch

#1577, `lane/next-parity/1577`.
