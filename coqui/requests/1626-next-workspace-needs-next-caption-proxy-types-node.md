## What I need

Lane `next-caption-proxy` sets `"types": ["node"]` in `services/caption-proxy/tsconfig.json` and deletes `services/caption-proxy/test/node-builtins.d.ts`. No package.json or lockfile change: `@types/node` 22.20.7 is a root devDependency of `coqui-next` (catalog), and TypeScript finds it in `coqui-next/node_modules/@types`.

## Why

Request 1621 asked for `@types/node`; #1626 added it to the catalog and root devDependencies. Declaring it in caption-proxy's own package.json would change the lockfile importer, which only `next-workspace` may edit.

## What I am using meanwhile

caption-proxy keeps its hand-written `test/node-builtins.d.ts` until then.

## Order and branch

Order #1626, branch `lane/next-workspace/1626`. For lane `next-caption-proxy`.
