# 1124: `coqui_contracts` needs `coqui_content` to implement `RecordedClipsTownPack`

## What I need

- `LoadedTownPack` (`coqui_content`) implements `RecordedClipsTownPack`, with `recordedClipIds` = the audio-manifest ids whose entry is recorded (`metadata['recorded'] == true`).
- Afterwards `feature_town` can read `pack.recordedClipIds` (the `TownPackRecordedClips` extension) instead of its `Expando` / `NoSuchMethodError` manifest helper in `TownA1Teacher`.

## Why

Story 954's rule skips unrecorded lines in favour of recorded ones. The contract it needed was added by 1124.

## What I am using meanwhile

`pack.recordedClipIds` is null for every pack today, so `feature_town` keeps its own helper.

## Order and branch

- Order: 1124 added the contract on `contracts/1124`.
- The content change is a `lane/coqui_content/<n>` story.
