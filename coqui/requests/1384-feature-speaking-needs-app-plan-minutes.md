## What I need

Supply the approved monthly allowance through `ReleaseEntitlements.callMinutes(plan)` in `app/lib/src/entitlements.dart` and notify on plan changes. Return zero for an exhausted or zero-sized grant only if this is the total monthly grant. The current contract returns a plan amount, not a remaining balance.

## Why

#1384 items 2 and 5 need an actual monthly allocation. Neither the example balance nor a price establishes the size of a plan.

## What I am using meanwhile

The dashboard and call use the configured allowance when present. With the current pre-billing null value they show no fictitious balance and retain the old per-call safety ceiling of at most 420 seconds. Tests use `FakeEntitlements`. Access still requires `Feature.calls`.

## Order and branch

#1384, lane/feature_speaking/1384-calls.
