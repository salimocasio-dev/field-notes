# Remove the direct agent call path from WebCallSession

## What I need

In `next-feature-speaking`, remove `WebCallSession`'s direct start path from the call's
`agentId` (page 25, section 10). With no token source, `start` must reject as unavailable and
never start an ElevenLabs agent session. Add a test that, without a token source, no ElevenLabs
agent session starts.

## Why

Page 25 says a phone talks only to our call server and never to Danny's ElevenLabs agent. The
platform now has its own call session for the call server (`createRelayCallSession`), so the
old path from the Flutter port is not needed and would let a build skip the server's checks.

## What I am using meanwhile

Nothing in the platform package depends on it. The app host uses `UNAVAILABLE_CALL_SESSION`
when `COQUI_CALL_TOKEN_URL` is not set.

## Order and branch

Order #1605, branch `lane/next-platform/1605`.
