# Remove the direct agent call path from WebCallSession

## What I need

In `next-feature-speaking`, remove `WebCallSession`'s direct start path from the call's
`agentId` (page 25, section 10). With no token source, `start` must reject as unavailable and
never start an ElevenLabs agent session. Add a test that, without a token source, no ElevenLabs
agent session starts.

Also, in `call-start-reason.ts`, recognise the shared `CallStartError` from `@coqui/contracts`
(or classify by its `kind`) instead of a separate error class. The platform's call session and
token source reject with the shared class, and today speaking maps all of them to `failed`, so
`authRequired`, `dailyLimit` and `serviceBusy` never reach their screens. Add a test for each of
the three that checks the screen it reaches.

## Why

Page 25 says a phone talks only to our call server and never to Danny's ElevenLabs agent. The
platform now has its own call session for the call server (`createRelayCallSession`), so the
old path from the Flutter port is not needed and would let a build skip the server's checks.

## What I am using meanwhile

Nothing in the platform package depends on it. The app host uses `UNAVAILABLE_CALL_SESSION`
when `COQUI_CALL_TOKEN_URL` is not set.

## Order and branch

Order #1605, branch `lane/next-platform/1605`.
