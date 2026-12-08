# Request: `TownTouchArea.propId` in `coqui_contracts`

## What I need

Add optional `final String? propId;` to `TownTouchArea` in `coqui/packages/core/coqui_contracts/lib/src/town/town_layout.dart`, parsed from `j['propId'] as String?` in `TownTouchArea.fromJson`, serialized in `toJson()` when non-null (`if (propId != null) 'propId': propId`), and included in `operator ==` and `hashCode`.

## Why

Issue #1006 specifies mapping each room JSON's `touchAreas` (including `propId`) into 3D prop placements; room JSONs already include `"propId"` on touch areas, but `TownTouchArea` does not yet expose it.

## What I am using meanwhile

`generic3dRoomSpec` accepts an optional `Map<String, String> propIdOverrides = const {}` and resolves `propId` from `TownTouchArea.itemId` via `TownItemSprites.spriteFor(...)`.

## Order and branch

`#1006` on `lane/feature_town/1006`.
