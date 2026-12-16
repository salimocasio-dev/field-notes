## What I need

`coqui-next/` has no ignore rule for `node_modules/`, `dist/`, `coverage/`, `.vite/`, `playwright-report/`, `test-results/` or `*.tsbuildinfo`. Lane `next-workspace` may change only its own five files, so it cannot add a `.gitignore` itself. Please do one of these:

1. Add `coqui-next/.gitignore` to lane `next-workspace`'s paths in `tools/lanes.json` (owned by the `tool` lane and locked by CODEOWNERS), so `next-workspace` can add it; or
2. Have the orchestrator add those patterns under `coqui-next/` in the root `.gitignore`.

## Why

After `pnpm install`, `coqui-next/node_modules/` shows up as untracked, and one `git add -A` or `git add .` would commit it. Every later `coqui-next` story (build output, coverage, Playwright reports) hits the same problem.

## What I am using meanwhile

Agents add files by explicit path and never run `git add -A` or `git add .` inside `coqui-next/`.

## Order and branch

- Order #1574
- Branch `lane/next-workspace/1574`
