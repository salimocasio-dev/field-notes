# `@coqui/town-stage`

Decoupled Vanilla Three.js Town stage implementing the `TownStage` and `TownStageFactory<HTMLElement>` contract from `@coqui/contracts`.

## Architecture

- **Zero React / R3F:** Pure Three.js + DOM `HTMLCanvasElement` mounted into the host `HTMLElement`.
- **Contract-Driven:** All room state, actors, items, doorways, camera modes, and commands flow through `TownStageSnapshot`, `TownStageCommand`, and `TownStageEvent` (`@coqui/contracts`).
- **Scene descriptors** live in `src/scenes/`. The stage exports the room registry, builders, model catalog, spatial and asset validators, and legacy save helpers. Hosts can supply `getTownScene` or their own compatible `TownSceneResolver`.
- **Room geometry** comes from the supplied shell, elevation zones, doorways, and window specs. The family house front uses the same opening measurements for wall cutouts, moving leaves, porch clearance, and the greeting alcove.
- **Navigation and coordinates** are shared by the renderer and scene validators. `src/pathfinding.ts` uses the stage navigation mesh. `src/scenes/helpers.ts` maps layout points to world space and back.
- **Noche Palette Compliance:** All material, lighting, sky/backdrop, and beacon colors derive exclusively from `@coqui/ui` `nocheColors` tokens (zero raw color literals, zero red hues).

## Mobile-GPU Hardening

- **Pixel Ratio Clamp & Adaptive DPR:** Starts at `townStagePixelRatio(viewport, quality)` (max `1.5` under `MOBILE_TOWN_STAGE_QUALITY`), steps down to `1.25` under sustained slow frames (`> 24ms`), and recovers when frame times stabilize (`< 15ms`).
- **Zero Dynamic Shadow Maps:** `renderer.shadowMap.enabled = false` and `castShadow = false` on all meshes; grounded contact shadows use lightweight procedural radial alpha discs.
- **Zero Float PMREM:** Never allocates `PMREMGenerator` or float environment render targets when `quality.floatEnvironmentMaps === false`.
- **GLB Concurrency Cap:** `GlbAssetLoader` enforces `<= 6` concurrent GLB loads with in-flight deduplication, texture anisotropy clamping (`1` on mobile), and full shared-asset disposal.
- **Draw-Call & Triangle Discipline:** Room builds share material presets and stay well within `<= 60` draw calls and `<= 50,000` visible triangles, with `DisposableRegistry` preventing leaks across room switches.
- **4-Corner Diorama & Active Occlusion:** Supports `se`, `sw`, `nw`, `ne` corner views with center dead-zone hysteresis (`quarter_turn_fade`), optional `smooth_turn` mode, disabled free-orbit by default, front-wall cutaway hiding, and camera-to-player ray prop fading.
- **Reduced Motion:** Honors both `snapshot.reducedMotion` and `prefers-reduced-motion: reduce` by rendering on demand and snapping animations/camera transitions without a `requestAnimationFrame` loop.

## Living Town (LT06)

The stage makes people and places feel lived in, all procedural (no new models) and all off under reduced motion.

- **Reactive turns and gaze** (`src/actor-kinetics.ts`): a `turnTo` with `style: 'reactive'` waits a deterministic reaction delay (0.2 to 0.45 s, an FNV-1a hash of actor id and target, never `Math.random`) and then turns smoothly. `immediate`, an absent style, reduced motion, and an actor that is walking or in an action turn at once. A pending turn gets exactly one reply: `completed` when it is done or superseded, `rejected` (`unknownActor`, `unknownTarget`, `disposed`) when it can no longer happen. Heads look at the actor's `lookTarget`, else a pulse within 2.5 s and 3.8 m, else the speaker, else the player, and adopt a new target only after the same delay. A seated actor still glances around.
- **Role and mood pace**: walk speed is player 2.65, npc 2.4, elder 2.0 m/s scaled by mood (calm 1, cheerful 1.08, busy 1.12, tired 0.85, worried 1.04) and clamped to 1.75 to 2.65. Mood also sets idle sway and the walk-cycle rate. Footstep spacing follows the pace.
- **Smart Spots** (`SceneSmartSpot`, `sceneSmartSpotCatalog`): standing places with a `resourceId`, posture, capacity and ambient verbs. `walkTo { spotId }` walks to one. Seven ambient verbs run as actions with procedural poses (`src/town-ambient-verb-poses.ts`): `cook`, `wipeCounter`, `listenRadio`, `browseShelf`, `tendCart`, `tendPlant`, `converse`. `oneShot` ends `finished`; `sustained` loops until released. The pilot rooms are the front porch, living room, kitchen, colmado and plaza (`src/scenes/rooms/smart-spots-pilot.ts`). The catalog carries no coordinates and passes `validateSpotResourceCatalog`.
- **Obstacle hygiene** (`src/nav-obstacles.ts`): an obstacle box with `dynamicActorId` stands for an npc. It blocks the descriptor nav mesh only while that npc is on stage, not walking and still standing in it (grown by 0.25 m); the stage rebuilds the nav mesh when that set changes. An npc can always walk out of its own box. The validator requires every npc `obstacleId` to be tagged with that npc and every tag to be claimed by an npc anchor, checks that Smart Spots and each stand spot's `reachSpotId` are walkable, clear of static obstacles and reachable, and that spot ids are unique. Baked nav meshes are not rebuilt.
- **Prop looks** (`src/prop-state-visuals.ts`): `snapshot.propStates` gives a prop a persistent look: a lamp that is `on` glows (emissive clone plus one additive disc), a radio that is `playing` lets three notes drift up (one `InstancedMesh`), a plant that is `watered` looks fresher. Shared preset materials are never edited; clones are disposed and the originals restored when the state leaves. An unknown id or state draws the default look. At most one extra draw call per prop, and notes sit still under reduced motion.
