# Take FetchedWebPage and WebPageFetcher from @coqui/contracts

## What I need

`@coqui/platform` should import the `FetchedWebPage` and `WebPageFetcher` types from
`@coqui/contracts` (exported by story #1660 in `src/import-sources.ts`) and drop its own copies
in `coqui-next/packages/core/platform/src/web-page.ts`, re-exporting them if its callers use
them from `@coqui/platform`. That adds `@coqui/contracts` as a workspace dependency of
`@coqui/platform`.

## Why

Request 1584 asked for one declaration a feature can take without depending on the platform
package. Two identical copies now exist; only one should.

## What I am using meanwhile

Nothing: the two copies are identical, and `test/import-sources.test.ts` in `@coqui/contracts`
pins the exact shape both must keep.

## Order and branch

Order #1660, branch `lane/next-contracts/1660`.
