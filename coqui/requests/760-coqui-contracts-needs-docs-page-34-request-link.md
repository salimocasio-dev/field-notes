# Request: Point page 34 at town.dart instead of the deleted request

## What I need

In `docs/proyecto/34-town-v1-game-design.md`, two places link to `coqui/requests/759-docs-needs-coqui-contracts-npc-schedule-and-sprite-id.md`: the source list near line 16, and section 2.1 near line 127. That request is fulfilled and its file is deleted. Please point both links at `coqui/packages/core/coqui_contracts/lib/src/town.dart`.

## Why

The two links now lead nowhere. The fields the request asked for are now in `town.dart`, so that is the right place to read them.

## What I am using meanwhile

Nothing. The page still reads fine, only the two links are broken.

## Order and branch

- Order: after #760.
- Branch: `lane/docs/<order number>`
