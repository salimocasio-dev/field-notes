# Use the contract `CallToken` and `CallTokenSource` in `coqui_platform`

## What I need

`coqui_platform`: delete the provisional `lib/src/call/call_token.dart` and its `export` line in `lib/coqui_platform.dart`. Import `CallToken` and `CallTokenSource` from `package:coqui_contracts/coqui_contracts.dart` in `call_session.dart`, `web_platform.dart`, `io_platform.dart`, `test/call_test.dart` and `test/call_web_test.dart`. Behaviour is identical: the contract types are the same code.

A future HTTP token client throws `CallStartError(CallStartFailure.dailyLimit, ...)` for `429 daily_limit_reached`, `CallStartFailure.authRequired` for `401 auth_required` / `auth_invalid`, `CallStartFailure.serviceBusy` for `503 service_busy`, and `CallStartFailure.failed` for every other refusal.

## Why

Request 249 asked for these types in `coqui_contracts`; they are there now (#370). A `contracts/<n>` branch may not touch `coqui_platform/lib/src/call/**` (denied path in `tools/lanes.json`), so the switch cannot go in the same PR.

## What I am using meanwhile

`coqui_platform` keeps its local copy. Both copies have the same name, so files must keep importing `coqui_contracts` with `show` lists until this lands.

## Order and branch

Order 370 · branch `contracts/370` (the contract); the `coqui_platform` change goes on its own lane branch after this lands.
