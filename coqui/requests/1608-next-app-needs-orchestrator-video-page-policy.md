# Allow YouTube thumbnails and the player frame in the page policy

## What I need

An owner-approved change to `coqui-next/apps/coqui/index.html`'s Content-Security-Policy: add `https://i.ytimg.com` to `img-src`, and the YouTube player's frame origin (the one `@coqui/feature-video`'s player embeds) to `frame-src`, which is `'none'` today. The dev policy in `vite/csp.ts` follows.

## Why

M37 #1608 registers the video feature. In a browser its cards show YouTube thumbnails (`img-src 'self' data: blob:` refuses them) and its player is a frame (`frame-src 'none'`), so thumbnails and playback stay blocked on the web. The page policy also applies in the phone's WebView, so thumbnails are blocked on a phone too; only the player is not affected there, because the native player bridge does not need the page policy.

## What I am using meanwhile

Nothing: `index.html` is owner-locked and the policy is left as it is. Cards show without thumbnails in a browser and on a phone, and the player does not open in a browser; the phone's player is not affected.

## Order and branch

M37 #1608, `lane/next-app/1608`. Needs the owner's approval of the two origins before the web build ships.
