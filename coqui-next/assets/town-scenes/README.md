# `@coqui/town-scenes`

Renderer-agnostic 3D scene descriptors, model catalog, A* floor pathfinding, retired-fort filtering, and spatial/asset-budget validators for all 23 active Spanish Town rooms in Coquí.

## Modules

- `types.ts`: Schema v1 types for `TownSceneDescriptor`, shells, doorways, props, NPC anchors, model catalog entries, and validation results (Three.js Y-up `(x, y, z)` coordinates).
- `retired.ts`: Retired fort (`town_fort`, `node_town_fort`, `fort_approach`, `fort_wall`) filters and legacy `TownSave` redirectors.
- `model-catalog.ts`: Mobile guardrails, 73 spike starter GLBs, 29 verified extended Town models, and `resolveItemModelId`. The 102 active models use the shipped spike inputs and the extended models. The starter provenance ledger still records 75 models.
- `pathfinding.ts`: Strict TypeScript A* pathfinder and line-of-sight clearance checks (`GRID_STEP = 0.25`, `AVATAR_RADIUS = 0.26`).
- `helpers.ts`: Canonical floor-to-world (`(x, 0, z)`) coordinate helpers and 3D box constructors.
- `rooms/`: Faithful ports of the 6 Family House rooms (`coqui-house-3d`), 3 Home rooms, 4 authored Town rooms (`colmado_interior`, `plaza_square`, `park_path`, `park_grounds`), and the deterministic generic 3D converter covering the 10 remaining active Town rooms.
- `validators.ts`: Spatial layout validator and mobile asset-budget validator.
- `registry.ts`: `TOWN_SCENES`, `ACTIVE_TOWN_SCENE_IDS`, `convertTownRoom`, `buildActiveTownScenes`, and `SCENE_MODEL_INVENTORY`.
