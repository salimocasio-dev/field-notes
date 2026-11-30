# Request: Import seams on `Services` in `coqui_wiring`

## What I need

Two optional named members on `Services`, both defaulting to null, so every existing `Services(...)` call keeps compiling:

- `ImportFilePicker? filePicker`
- `BookFileStore? bookFiles`

## Why

Order #371 added the two contracts. Features reach platform capabilities through `Services`.

## What I am using meanwhile

`ImportScreen` takes its own optional `filePicker` parameter, which the shell does not set. Book bodies go to a `KeyValueStore`.

## Order and branch

- Order: #371
- Branch: `contracts/371`
