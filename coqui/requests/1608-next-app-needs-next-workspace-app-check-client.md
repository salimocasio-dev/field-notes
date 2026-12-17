# Add a Firebase App Check client dependency for calls

## What I need

A client that gives a limited-use Firebase App Check token (`AppCheckTokenProvider.limitedUseToken()`) and the learner's credential (`CallCredentialProvider.credential()`), usable from `@coqui/app`'s host, and the dependency it needs in the workspace catalog, `apps/coqui/package.json` and the lockfile.

## Why

M37 #1608 turns calls on only when the build names the call server AND the host gives both. `@coqui/app` may not add a dependency, so the real host's `createCallSupport()` returns null and a real build keeps calls off, whatever `COQUI_CALL_TOKEN_URL` says.

## What I am using meanwhile

`createCallSupport()` returns null in `src/start/platform-host.ts`; the tests give the host a fake pair. With a real client, `callSetupOf` (`src/start/call-session.ts`) switches calls on with no other change.

## Order and branch

M37 #1608, `lane/next-app/1608`. Needed before the Gate D1 call checks on phones (M40).
