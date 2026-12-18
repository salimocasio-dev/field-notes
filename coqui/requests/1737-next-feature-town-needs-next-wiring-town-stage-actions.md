## What I need

Expose the optional `TownStageActions` capability (`actionSupport()`, `startAction(request)`, `releaseAction(actionId)`, `cancelAction(actionId)`, `cancelAllActions()`, and `onActionEvent`) from `@coqui/wiring`'s `useTownStage` / `TownStageHandle` using `supportsTownStageActions` and `createTownActionLedger`.

## Why

`@coqui/feature-town` triggers Family House quest actions on `TownStage` instances that implement `TownStageActions` (while gracefully degrading on non-action stages), and tracks action acknowledgements, contacts, sustained poses, and cancellation across renders and lifecycle transitions. Right now `useTownStage` in `@coqui/wiring` only exposes `send(command)`, forcing `@coqui/feature-town` to maintain a local `useTownStageSession` mirror.

## What I am using meanwhile

`@coqui/feature-town` uses a local `src/use-town-stage-session.ts` hook wrapping `useTownStageFactory()`, `supportsTownStageActions`, and `createTownActionLedger` behind `StageView`.

## Order and branch

#1737, `lane/next-feature-town/1737`. Once `@coqui/wiring` exposes `TownStageActions` on `TownStageHandle`, `@coqui/feature-town` can drop `use-town-stage-session.ts` and use `useTownStage` directly.
