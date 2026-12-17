# Stub the YouTube thumbnails in the acceptance browser test

## What I need

In `coqui-next/e2e/acceptance/test/browser.ts`, answer `https://i.ytimg.com/vi/<id>/mqdefault.jpg`
with a small local image (`route.fulfill`) instead of aborting it. Drop the "CSP thumbnail" known
defect allowance (`knownThumbnail` and the `img-src 'self' data: blob:` message match). Once the app
stops probing `historia/audio/es/*.json` (it does not request an index the build does not hold), the
`dialectProbes` 404 allowance can go too.

## Why

#1784 allows `https://i.ytimg.com` in `img-src`. The harness aborts every request to another origin,
so "real offline browser acceptance" now fails, and only on the thumbnails. The errors it reports:

- `Blocked external request: https://i.ytimg.com/vi/LtCorVH5ukU/mqdefault.jpg`
- `Blocked external request: https://i.ytimg.com/vi/vAqMBNWYvW0/mqdefault.jpg`
- `Request failed: https://i.ytimg.com/vi/LtCorVH5ukU/mqdefault.jpg net::ERR_FAILED`
- `Console: Failed to load resource: net::ERR_FAILED https://i.ytimg.com/vi/LtCorVH5ukU/mqdefault.jpg`

(the same four for `vAqMBNWYvW0`, repeated), raised as "Unexpected browser or network errors" at
`browser.ts:86` from `browser.test.ts:95`.

## What I am using meanwhile

Nothing. The coqui-next candidate CI stays red on the #1784 PR until this lands.

## Order and branch

#1784, `lane/next-app/1784`.
