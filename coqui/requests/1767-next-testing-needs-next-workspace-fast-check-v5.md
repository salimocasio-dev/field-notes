## What I need

Once fast-check v5 clears the seven-day package release age, update the
`fast-check` catalog pin in `coqui-next/pnpm-workspace.yaml`, regenerate
`coqui-next/pnpm-lock.yaml`, and rerun the QF09 package tests, including
the command coverage and seed/path shrinking tests.

## Why

QF09 (#1767) specifies fast-check v5 for its adversarial quest playtesting.

## What I am using meanwhile

The workspace pins fast-check 4.11.0. QF09 uses the shared `fc.commands` and
`fc.modelRun` APIs. Its tests run against 4.11.0 pending the catalog upgrade.
The local frozen install also generated an empty `e2e/acceptance` importer;
the generated change was reverted in the QF09 lane.

## Order and branch

#1767, `lane/next-testing/1767`.
