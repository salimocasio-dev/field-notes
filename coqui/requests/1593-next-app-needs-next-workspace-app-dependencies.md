# List @coqui/app's dependencies in its package.json and in the lockfile

## What I need

`coqui-next/apps/coqui/package.json` has no `dependencies`. It should list what the app imports
(`@coqui/*` as `workspace:*`, the rest from the catalog), with the importer added to
`pnpm-lock.yaml`. At least `@coqui/platform` must be there for Capacitor to find its plugins.

## Why

Story #1593 may not add a dependency or edit the lockfile. Two things follow today:

- Capacitor looks for a plugin in the app's own `node_modules`. `apps/coqui/tool/prepare-native.mjs`
  links `@coqui/platform` there before `cap sync`; without the link a sync silently finds no plugin.
- `pnpm install --frozen-lockfile` passes, and pnpm then writes an empty importer
  (`apps/coqui: {}`) into `pnpm-lock.yaml`, which leaves the lockfile changed after an install.

## What I am using meanwhile

The link made by `prepare-native.mjs`, and the workspace's root `devDependencies` for everything
else. The link step can go when the dependency is listed.

## Order and branch

Order #1593, branch `lane/next-app/1593`.

## Status (#1684)

`pnpm-lock.yaml` now has an empty `apps/coqui: {}` importer, so `pnpm install --frozen-lockfile` no longer rewrites the lockfile. The `dependencies` block in `apps/coqui/package.json` (and its importer entries) is still open for the `next-app` lane.

## Status (#1718)

All 8 feature packages now have lockfile importers. The root `coqui-next/package.json` will not list feature packages; `@coqui/app` declares the `@coqui/*` packages it imports (including all 8 features) in `apps/coqui/package.json`. That block and its `apps/coqui` lockfile importer must land in the same pull request: one atomic dependency story that holds `lane:next-app` and `lane:next-workspace`, labelled `multi-package-ok`, on a `story/<n>` branch (`tools/lanes.json` `lockfile_rules`).
