# Request: the Three.js Town stage plays Town actions

## What I need

The Three.js stage in `@coqui/town-stage` implements `TownStageActions` exactly as the doc comment of `town-actions.ts` says, using `createTownActionLedger`:

- an acknowledgement for every `startAction`;
- contacts at the authored beats, in order;
- `holding` for a sustained action, and exactly one `ended`;
- a settled presentation for reduced motion and for missing clips;
- interruptions by commands, scene change, removed participants and a lost drawing surface;
- `disposed` for every running action on `dispose()`.

## Why

#1735 plays drink, sit, handoff, wash hands and bed against the real glass, chair, sink and bed.

## What I am using meanwhile

Nothing. The feature checks `supportsTownStageActions` and keeps today's behaviour when it is false.

## Order and branch

#1735, `lane/next-town-stage/1735`.
