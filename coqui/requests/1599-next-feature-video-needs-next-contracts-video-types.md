# next-feature-video needs next-contracts: YouTube link helpers and VideoShelf types

## What I need

1. In `@coqui/contracts`: port the YouTube link parser helpers (`coqui_contracts/lib/src/video_link.dart`):
   - `isYouTubeVideoId(id: string): boolean`
   - `isYouTubePlaylistId(id: string): boolean`
   - `youTubeVideoId(link: string): string | null`
   - `youTubePlaylistId(link: string): string | null`
2. In `@coqui/contracts`: port the read-only Video shelf contract (`coqui_contracts/lib/src/video_shelf.dart`):
   - `VideoShelfKind` (`'video' | 'playlist'`)
   - `VideoShelfCard`
   - `VideoShelfData` & `EMPTY_VIDEO_SHELF_DATA`
   - `VideoShelfSource` (`readonly shelf: VideoShelfData`, `readonly changes: Subscribable<void>`)

## Why

Issue #1599 (`M28 [Migration] Port @coqui/feature-video isolated YouTube player & transcript parity`) keeps `@coqui/feature-library` and `@coqui/app` decoupled from `@coqui/feature-video`. Once `@coqui/contracts` exports `VideoShelfSource` and the link helpers, `@coqui/feature-library` can display the Videos shelf without importing `@coqui/feature-video`.

## What I am using meanwhile

`@coqui/feature-video` implements `isYouTubeVideoId`, `isYouTubePlaylistId`, `youTubeVideoId`, `youTubePlaylistId` in `src/youtube-links.ts` and `VideoShelfKind`, `VideoShelfCard`, `VideoShelfData`, `EMPTY_VIDEO_SHELF_DATA`, and `VideoShelfSource` in `src/video-shelf-source.ts`, and re-exports them from `src/index.ts`.

## Order and branch

Order #1599, branch `lane/next-feature-video/1599`.
