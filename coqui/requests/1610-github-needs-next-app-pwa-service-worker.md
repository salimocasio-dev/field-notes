# Ship a network-only service worker, or drop it on purpose

## What I need

`@coqui/app` ships an equivalent network-only `sw.js` in its Vite build (registered with a policy-clean call, same scope `./`), or an explicit decision that the service worker is dropped. Needed before the Pages cutover (M41).

## Why

The live Flutter site at `/app/` registers a network-only service worker, `app/sw.js`, which `coqui/tool/build_sitio.sh` adds so Android Chrome can install the app as a WebAPK. The `@coqui/app` Vite build ships no `sw.js`. After the cutover, people who already installed the app keep a registration whose script now returns 404, and new visitors lose the install prompt.

## What I am using meanwhile

M39 staging only reports: the isolated staging workflow builds and checks the Vite site but never deploys. The live site stays on Flutter, so nobody is affected yet.

## Order and branch

M39 #1610, `lane/github/1610`. Needed before M41 (the human-gated cutover).
