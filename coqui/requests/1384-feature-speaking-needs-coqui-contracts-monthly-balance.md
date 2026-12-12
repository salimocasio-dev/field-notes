## What I need

Expose a shared account call balance with remaining connected milliseconds, next refill instant and a change stream. Include a session identity so server reconciliation is idempotent across devices, language switches and app restarts. Document the billing time zone.

## Why

#1384 item 5 requires one monthly balance across calls, replenished on the 1st. A per-plan amount cannot express actual consumption.

## What I am using meanwhile

`CallMinutes` projects the plan grant against local connected time in the speak storage space using the device calendar. This survives ordinary reloads on one device. It cannot enforce account billing.

## Order and branch

#1384, lane/feature_speaking/1384-calls.
