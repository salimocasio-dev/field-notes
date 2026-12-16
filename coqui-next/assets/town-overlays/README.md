# `@coqui/town-overlays`

Non-mutating Town doorway overlays, retired coastal-fort filtering, and active Town topology validation for Coquí.

## Modules

- `types.ts`: Schema v1 overlay types, topology validation error codes, building reports, and result contracts.
- `retired.ts`: Retired coastal-fort (`town_fort`, `node_town_fort`, `street_coastal_fort`, `street_fort_shop_link`, `fort_approach`, `fort_wall`) predicates and non-mutating layout/room filters.
- `overlays.ts`: The two reciprocal Town doorway overlay pairs (`beach_shore` <-> `beach_shade`, `park_path` <-> `park_grounds`) built with `makeTownRoomDoorway`.
- `apply.ts`: Pure, idempotent overlay application (`applyDoorwayOverlaysToRoom`, `applyTownDoorwayOverlays`, `prepareActiveTownTopology`, `prepareActiveTownPack`).
- `validator.ts`: Overlay set validator (`validateDoorwayOverlaySet`) and active Town map + interior room topology validator (`validateActiveTownTopology`).
- `index.ts`: Single public package entry point.

## Invariants

- Canonical files under `content/town/**` are never modified; overlays are applied purely in memory at pack-preparation time.
- Retired fort buildings, nodes, streets, and rooms are excluded before topology validation and never receive doorway overlays.
- Every active building has an `entryRoomId` that reaches all rooms in that building via `targetKind === 'room'` doorways, and every active room has a return path to `townMap` while preserving `colmado_interior`'s `door_to_town_map`.
