# Give the call-token server refusals calm lines in `feature_speaking`

## What I need

`feature_speaking`: map `CallStartFailure.dailyLimit`, `authRequired` and `serviceBusy` to calm lines of their own, as in `docs/proyecto/25-call-token-server.md`, section 4, "Calm in-app state when reached": no red banners, no countdowns, no upsell. Put the wording in the feature's wording file, with tests.

## Why

`coqui_contracts` now has these three kinds (#370).

## What I am using meanwhile

The conformance edit in the `contracts/370` branch maps all three to `CallStartReason.failed`, which shows today's generic "The call did not start." line.

## Order and branch

Order 370 · branch `contracts/370` (the contract and the conformance edit); the calm lines go on their own lane branch after this lands.
