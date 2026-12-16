# Request: headless `nocheSceneColors` export for 3D Town architecture & atmosphere

## What I need
A React-free color token export (`nocheSceneColors` / subpath or headless tokens module in `@coqui/ui`) covering Caribbean stucco, terracotta tile, mahogany/cedar wood, adoquines cobblestone, coastal sand/water, and time-of-day sky/interior lighting tones.

## Why
Story `#1590` keeps `@coqui/town-stage` free of React while adhering to `check:noche` (`nocheColors` tokens only, zero raw color literals). Currently `nocheColors` is re-exported from `@coqui/ui`'s main barrel (`src/index.ts`) alongside React JSX components.

## What I am using meanwhile
Deriving all 44 material preset colors, atmosphere lighting colors, avatar skin/hair/garment colors, and beacon/pulse colors strictly from `nocheColors` tokens via `THREE.Color.lerp` inside `coqui-next/packages/rendering/town-stage/src/palette.ts`.

## Order and branch
Order `#1590`, branch `lane/next-town-stage/1590`.
