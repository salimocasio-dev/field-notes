# Credit and stage the level check recordings and the call capture worklet

## What I need

Two files that the app can now ship, and that `assemble` (`release.ts`) refuses today as "Uncredited Vite output":

1. The level check's 14 recordings, `content/check/es/audio/*.mp3`. Credit them in the release inventory, add them to the staged starter tree (`stage`), and say in the notices where they come from. With a starter pack the app's build emits no recording of its own and uses the ones the pack holds; with none it copies the repository's 14.
2. The call's capture worklet, `assets/call/pcm-capture.worklet.js` (source `coqui-next/packages/core/platform/assets/call/pcm-capture.worklet.js`, git blob `9b7d1118b200ba1d05fe57bec4a6a6dabc8362ff`, the one `PCM_CAPTURE_WORKLET_GIT_BLOB` names). The app emits it only when the build sets `COQUI_CALL_TOKEN_URL`, so `assemble` meets it only for a build with calls. Credit it as `workletAssets()` credits the resampler, with its licence.

## Why

M37 #1608 registers the check feature and the calls. Without the recordings the app gives no level check at all (it is given only when every one of its papers can be sat, the sound test included); without the worklet a call has no microphone path.

## What I am using meanwhile

The app's build copies the 14 recordings itself when there is no starter pack, and with a starter pack leaves them to the pack (it emits none, so `assemble` passes, and a starter build whose pack lacks them has no level check). The build lists the recordings it really holds, by repository path with empty files left out, and a clip counts as recorded only when its manifest says so and its own file is in that list: one file missing leaves the whole level check out, and an exam clip whose file is missing is not recorded, so the A1 exam shows "not ready". A build without `COQUI_CALL_TOKEN_URL` emits no worklet, so `assemble` passes too. A real release build with calls would fail `assemble` until this is done, which is the safe way round.

## Order and branch

M37 #1608, `lane/next-app/1608`. Needed before the first release build that has calls or the level check (M38).
