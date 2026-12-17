# Run Gate C on a physical iPhone and a physical Pixel

## What I need

Someone with the two phones to run `runGateCTorture` before cutover and record the result. The
steps are in `coqui-next/apps/coqui/README.md`, "Gate C on a phone". This carries over the open
item of the request from #1585.

## Why

Only a device shows whether Android's recogniser takes the audio focus for itself, how many
permission dialogs the first use shows, and whether ducking ends after a spoken text.

## What I am using meanwhile

The automated torture run on fakes (`@coqui/platform`). The hook is wired in development builds
only. **Not run on any device.**

## Order and branch

Order #1593, branch `lane/next-app/1593`.
