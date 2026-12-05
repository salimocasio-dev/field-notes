# Request: Expose audioManifest or recordedClipIds on TownPack in coqui_contracts

## What I need

In `coqui/packages/core/coqui_contracts/`:

Expose `audioManifest` (or a recorded-clip lookup such as `Set<String>? get recordedClipIds`) on `TownPack` in `coqui_contracts` (already implemented on `LoadedTownPack` in `coqui_content`), so `feature_town` can check `entry.metadata['recorded'] == true` cleanly without runtime reflection/dynamic access.

## Why

Story #954 (`lane/feature_town/954`) requires filtering candidate dialogue rules against `pack.audioManifest` (`entry.metadata['recorded'] == true`) so unrecorded lines are skipped in favor of recorded lines and fallback subtitles always match the audio clip that actually plays.

## What I am using meanwhile

A safe cached helper in `TownA1Teacher` (`_packManifestRecordedMap(TownPack pack)` backed by `Expando<Map<String, bool>>`) that inspects `audioManifest` on `TownPack` implementations that expose it (such as `LoadedTownPack` or test doubles) with `NoSuchMethodError` fallback, combined with `unrecordedClipIds` and optional `recordedClipIds`.

## Order and branch

- Order: #954 (`lane:feature_town`)
- Branch: `lane/feature_town/954`
