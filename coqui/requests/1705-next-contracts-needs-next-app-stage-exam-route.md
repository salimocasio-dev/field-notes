## What I need

Make the route handling in `apps/coqui` total over `AppRoute | StageExamRoute`, where `StageExamRoute` comes from `@coqui/contracts`:

- `addressOf` gives `/examen/<stage>` for a stage exam route, with `<stage>` the lowercase stage slug (`a1` to `c2`).
- `routeOf` reads `/examen/<slug>` back with `checkLevelFromStageSlug`, and treats any other slug as an unknown address.
- The navigator and the route equality handle the new route.

When this has landed, a follow-up story for `next-contracts` can add `StageExamRoute` to the `AppRoute` union without breaking `check:types`, because `addressOf` is an exhaustive switch with no default.

## Why

The exam that ends a stage is a route in the Flutter app (`StageExamRoute` in `routes.dart`). It could not be added to the `AppRoute` union in #1705, because the shell's `addressOf` would stop type-checking and that file is outside the contracts lane.

## What I am using meanwhile

`@coqui/contracts` publishes a standalone `StageExamRoute`, `stageExamRoute(stage)` and `isStageExamRoute(route)`. The check feature types its route as `CheckRoute = AppRoute | StageExamRoute`.

## Order and branch

Order #1705, branch `lane/next-contracts/1705`.
