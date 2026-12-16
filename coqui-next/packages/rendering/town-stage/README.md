# `@coqui/town-stage`

Decoupled Vanilla Three.js Town stage implementing the `TownStage` and `TownStageFactory<HTMLElement>` contract from `@coqui/contracts`.

## Architecture

- **Zero React / R3F:** Pure Three.js + DOM `HTMLCanvasElement` mounted into the host `HTMLElement`.
- **Contract-Driven:** All room state, actors, items, doorways, camera modes, and commands flow through `TownStageSnapshot`, `TownStageCommand`, and `TownStageEvent` (`@coqui/contracts`).
- **Scene-Agnostic:** Accepts a structural `TownSceneResolver` (`(sceneId: string) => StageSceneDescriptor | null`) compatible with `@coqui/town-scenes` `getTownScene` without requiring a compile-time dependency.
- **Noche Palette Compliance:** All material, lighting, sky/backdrop, and beacon colors derive exclusively from `@coqui/ui` `nocheColors` tokens (zero raw color literals, zero red hues).

## Mobile-GPU Hardening

- **Pixel Ratio Clamp & Adaptive DPR:** Starts at `townStagePixelRatio(viewport, quality)` (max `1.5` under `MOBILE_TOWN_STAGE_QUALITY`), steps down to `1.25` under sustained slow frames (`> 24ms`), and recovers when frame times stabilize (`< 15ms`).
- **Zero Dynamic Shadow Maps:** `renderer.shadowMap.enabled = false` and `castShadow = false` on all meshes; grounded contact shadows use lightweight procedural radial alpha discs.
- **Zero Float PMREM:** Never allocates `PMREMGenerator` or float environment render targets when `quality.floatEnvironmentMaps === false`.
- **GLB Concurrency Cap:** `GlbAssetLoader` enforces `<= 6` concurrent GLB loads with in-flight deduplication, texture anisotropy clamping (`1` on mobile), and full shared-asset disposal.
- **Draw-Call & Triangle Discipline:** Room builds share material presets and stay well within `<= 60` draw calls and `<= 50,000` visible triangles, with `DisposableRegistry` preventing leaks across room switches.
- **4-Corner Diorama & Active Occlusion:** Supports `se`, `sw`, `nw`, `ne` corner views with center dead-zone hysteresis (`quarter_turn_fade`), optional `smooth_turn` mode, disabled free-orbit by default, front-wall cutaway hiding, and camera-to-player ray prop fading.
- **Reduced Motion:** Honors both `snapshot.reducedMotion` and `prefers-reduced-motion: reduce` by rendering on demand and snapping animations/camera transitions without a `requestAnimationFrame` loop.
