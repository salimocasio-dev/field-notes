# Request: link `@coqui/town-stage` in root workspace manifest and lockfile

## What I need
Add `"@coqui/town-stage": "workspace:*"` to `coqui-next/package.json` `devDependencies` and register `packages/rendering/town-stage: {}` in `coqui-next/pnpm-lock.yaml` so downstream feature packages (`@coqui/feature-town`, `@coqui/app`) can import `@coqui/town-stage` via pnpm workspace linking.

## Why
Story `#1590` delivers `@coqui/town-stage` under `coqui-next/packages/rendering/town-stage/`, while `coqui-next/package.json` and `coqui-next/pnpm-lock.yaml` are owned by `lane:next-workspace` (CODEOWNERS-locked).

## What I am using meanwhile
`coqui-next/packages/rendering/town-stage/package.json` omits `dependencies`/`devDependencies` (matching `@coqui/town-scenes` and `@coqui/world`) and consumes hoisted `three`, `@types/three`, `@coqui/contracts`, `@coqui/ui`, `vitest`, and `jsdom` from root `coqui-next/package.json` so `pnpm install --frozen-lockfile` stays green.

## Order and branch
Order `#1590`, branch `lane/next-town-stage/1590`.
