# Refuse a progress snapshot while a restore journal exists

## What I need

In `@coqui/platform`, have `ProgressStorage.snapshot()` read the restore journal after
`storage.reload()` and before capturing the keys and books, inside the same lock as restore
and erase. Reject the snapshot when the journal exists or its read fails. Cover both cases
with platform tests that verify the check runs inside the lock and precedes capture.

## Why

Order #1704 lets `AppProgressBackup` use a snapshot from its storage provider. A snapshot
taken while a previous restore awaits recovery can capture a partial replacement.

## What I am using meanwhile

The app uses a guarded `ProgressStorage` for export whose lock checks the journal before
snapshot work. The progress package propagates refusal from its snapshot provider without
capturing the direct stores.

## Order and branch

Order #1704, branch `lane/next-progress/1704`.
