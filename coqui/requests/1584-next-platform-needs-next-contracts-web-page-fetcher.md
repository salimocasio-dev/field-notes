# Put FetchedWebPage and WebPageFetcher in @coqui/contracts

## What I need

`@coqui/contracts` should export the two shapes that `coqui/app/lib/src/import_sources.dart` declares:

- `FetchedWebPage`: `url: string` (after redirects), `contentType: string | null`, `bytes: Uint8Array`.
- `WebPageFetcher`: `fetch(url: string): Promise<FetchedWebPage>`.

## Why

Story #1584 builds the guarded fetcher in `@coqui/platform`. A feature that imports a page must be
able to take it without depending on the platform package.

## What I am using meanwhile

The same two shapes declared in `coqui-next/packages/core/platform/src/web-page.ts`.

## Order and branch

Order #1584, branch `lane/next-platform/1584`.
