# Leave the vendored ElevenLabs worklet out of the next workspace lint

## What I need

In `coqui-next/eslint.config.mjs`, add `packages/core/platform/assets/**` to `ignores`.

## Why

Story #1585 copies `libsamplerate.worklet.js` byte for byte from the Flutter app. It is a minified
third-party file, and `eslint .` reports errors in it, so `check:lint` fails. Changing its bytes is
not allowed (a test pins its hash), and the lint config belongs to lane `next-workspace`.

## What I am using meanwhile

Nothing. `check:lint` fails on that one file. Everything else passes with
`eslint . --ignore-pattern 'packages/core/platform/assets/**'`.

## Order and branch

Order #1585, branch `lane/next-platform/1585`. This change has to reach `main` before the pull
request of this branch can show a green `coqui-next candidate` check.
