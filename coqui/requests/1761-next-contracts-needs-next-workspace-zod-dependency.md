## What I need

`coqui-next/packages/core/contracts/package.json` should declare `"dependencies": { "zod": "catalog:" }`, with the matching importer entry in `coqui-next/pnpm-lock.yaml` in the same pull request.

This is a joint change. The lockfile and workspace files belong to `next-workspace`; the contracts manifest and its purity test belong to `next-contracts`. The owner may choose either way:

1. `next-workspace` updates the lockfile and the contracts manifest, and `next-contracts` follows with the purity test change (the "package.json declares no dependencies" assertion allows exactly `zod`) in its own pull request.
2. One pull request approved by both code owners does all of it.

## Why

Story #1761 adds the Quest Factory contracts under `coqui-next/packages/core/contracts/src/quest/`. They import `zod`, which today resolves only because QF01 (#1759) put `zod` 4.6.7 in the `coqui-next` root `devDependencies`. That is a phantom dependency: the contracts package uses it without declaring it.

## What I am using meanwhile

The root-hoisted `zod` 4.6.7 from QF01. The purity test allows the bare import `zod` in files under `src/quest/` only, and the contracts `package.json` stays dependency-free so the frozen lockfile does not change.

## Order and branch

- Story #1761 (`lane/next-contracts/1761`) lands the contracts with the root-hoisted `zod`.
- The declaring change follows in whichever of the two shapes above the owner picks.
