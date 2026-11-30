# Make `PalabrasStore` implement `FlushableProgressStore`

## What I need

`coqui_progress`: add `FlushableProgressStore` to the `implements` list of `PalabrasStore`. Its existing `void flush()` already matches the contract; add `@override` to it.

## Why

Request 174 asked for a way to write pending progress from feature code. `coqui_contracts` now has `FlushableProgressStore` and the `ProgressStore.flush()` extension (#370), so feature callers (`feature_library`'s `TextReader`) can call `progress.flush()` once the store implements it.

## What I am using meanwhile

`progress.flush()` is a no-op on stores that do not implement `FlushableProgressStore`.

## Order and branch

Order 370 · branch `contracts/370` (the contract); the `coqui_progress` change goes on its own lane branch after this lands.
