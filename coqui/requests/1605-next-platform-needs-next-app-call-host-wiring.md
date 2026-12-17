# Wire the call transport into the app host

## What I need

In `next-app`, wire what `@coqui/platform` now exports for calls with Danny.

1. Serve `assets/call/pcm-capture.worklet.js` under the app base, from
   `coqui-next/packages/core/platform/assets/call/`, byte-identical to that file and checked
   against `PCM_CAPTURE_WORKLET_GIT_BLOB`. Do it the way the existing libsamplerate worklet
   plugin serves `assets/elevenlabs/libsamplerate.worklet.js`.
2. When `COQUI_CALL_TOKEN_URL` is set, add exactly that origin (https) and its `wss` equivalent
   to the CSP `connect-src`, and build the call session:
   `createCallTokenSource({ tokenUrl, language, credentials, appCheck })` and
   `createRelayCallSession({ tokenSource, tokenUrl, credentials, appCheck, audio: coordinator.call, engine: createWebCallAudioEngine({ appBase }) })`,
   with `tokenUrl` the same `COQUI_CALL_TOKEN_URL` value given to the token source. The session
   only opens a socket on that host.
   `appCheck` is a Firebase App Check provider that returns a new limited-use token on every
   call (`limitedUseToken()`), and `credentials` is the tester-code or Firebase credential
   provider. Pass the session to the wiring's call session.
3. When `COQUI_CALL_TOKEN_URL` is not set, keep `UNAVAILABLE_CALL_SESSION` and add nothing to
   the CSP.

## Why

The platform package holds the call transport, but only the app host knows the build setting,
the Firebase App Check client, the credential and the base address the worklets are served from.
Page 25 (sections 4, 5.4 and 10) says phones talk only to our call server.

## What I am using meanwhile

Nothing. Without this wiring the app has no call session that can reach our call server, so
Hablar shows its "calls are not available" state.

## Order and branch

Order #1605, branch `lane/next-platform/1605`.
