## What I need

Extend Coquí Next's `check:boundaries` to reject production imports and
re-exports of `@coqui/testing`, including static and dynamic imports, require
calls, and aliases that resolve to the package. Reject non-dev dependency
declarations for it, including dependency aliases. Allow imports from dev
entry points and tests with a dev dependency.

## Why

Story #1581 requires the deterministic fakes to stay out of production bundles.
The package's export map controls ordinary package resolution. The workspace
check also needs to catch dependency declarations and imports that bypass it.

## What I am using meanwhile

The private ESM package exports its root under `types`, `development`, and
`test`, with a null default and no subpath exports. Tests verify that production
resolution fails and that development and test resolution work.

## Order and branch

#1581, `lane/next-testing/1581`.
