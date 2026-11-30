# Request: The app wires the import picker and the book file store

## What I need

1. The shell passes the `coqui_platform` picker and book file store into `Services`.
2. Dev and test wiring passes the `coqui_testing` fakes.

## Why

Order #371 added the two contracts. Learners get them only once the shell passes them in. This needs the `coqui_platform`, `coqui_testing` and `coqui_wiring` requests from the same order first.

## What I am using meanwhile

The shell passes neither, so the import screen shows its "picker unavailable" card and book bodies stay in a `KeyValueStore`.

## Order and branch

- Order: #371
- Branch: `contracts/371`
