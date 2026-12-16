# Request: next-ui needs a workspace importer with React

## What I need

An importer entry for `packages/core/ui` in `coqui-next/pnpm-lock.yaml`, with `react` and
`react-dom` as `catalog:` dependencies (and the catalog's test tools as `catalog:` dev dependencies:
`vitest`, `jsdom`, `@testing-library/react`, `@testing-library/jest-dom`, `vite`, `@types/react`,
`@types/react-dom`). Then `packages/core/ui/package.json` can list them.

## Why

The `next-ui` lane may not change `pnpm-lock.yaml`, so `@coqui/ui` declares no dependencies. It
works today only because pnpm hoists the catalog's packages for the other importers into the
workspace `node_modules`. A clean `pnpm install --frozen-lockfile` with a stricter node linker
would not find React for this package.

## What I am using meanwhile

A `package.json` with no dependency fields. Imports resolve through the workspace root's hoisted
`node_modules`. Typecheck, lint, tests and build pass that way.

## Order and branch

Land this lockfile change first, on its own lane (the workspace/tooling lane). After it merges,
`next-ui` adds the dependency fields in a follow-up commit on the same story's branch.
