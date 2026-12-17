# Verify the installed Day-1 loop and connect optional media

## What I need

In M37, build the app from the asset pipeline's assembled starter tree. On clean test installs, enable airplane mode before first launch and complete the six-room Day-1 Family House loop through the real app. Record that all required local dialogue, models and room handoffs work. Use isolated test data.

Expose the assembled offline software and native notices from the app's About screen alongside the existing starter asset notices.

Connect the optional `town_extended` and `town_audio` archives to app media resolution. Accept only these media IDs and verify the pinned SHA-256 before use. Failed downloads must leave the previous installed media usable. The entitlement decision must continue to come from the app's Plan boundary and must be independent of optional media files.

## Why

M36 assembles and verifies the production web assets and runs the Day-1 reducer with the actual packaged recordings, rooms and model inventory. App input, playback, persistence and native first-launch behavior need to be exercised together in the app lane.

## What I am using meanwhile

The pipeline exercises the full Day-1 graph from fresh state with a filesystem-only content reader. Its optional installer atomically replaces a verified archive in a dedicated media directory.

## Order and branch

M36 #1607, `lane/next-asset-pipeline/1607`. Requested for M37 #1608, `next-app`.
