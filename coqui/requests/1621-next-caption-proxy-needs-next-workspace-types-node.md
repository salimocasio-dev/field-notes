## What I need

Lane `next-workspace` adds `@types/node` (a version matching the Node 22 engine line, at least 7 days old per `minimumReleaseAge`) to the `coqui-next` catalog and lockfile, so `services/caption-proxy` can list it as a devDependency and set `"types": ["node"]`.

## Why

Story #1621 puts `test/**` in caption-proxy's type-check and type-aware lint program. The tests import `node:test` and `node:assert/strict`, which need Node typings. The lockfile is owned by `next-workspace`, so caption-proxy cannot add the package itself.

## What I am using meanwhile

`services/caption-proxy/test/node-builtins.d.ts`: hand-written typings for only the members the tests call. Delete it once `@types/node` lands.

## Order and branch

Order #1621, branch `lane/next-caption-proxy/1621`. For lane `next-workspace`.
