# Enlarge the visible Family House room controls

## What I need

Give the actor, object and doorway buttons in Town's Room targets navigation
at least 48 × 48 CSS px of touch area.

## Why

M38 #1609 audits the built app after the welcome and character selection.
In the Family House front, all 15 buttons in the Room targets navigation are
32 px tall. For example, Tap casa measures 55.1 × 32 and Go to La sala
measures 111.3 × 32 at a 390 × 844 CSS px viewport. The same 15 controls
are observed with the house picker open and again after cold reload.
The full list is in the acceptance tap baseline.

## What I am using meanwhile

The regular suite prints the measured exceptions and fails for new or
smaller targets. Run `pnpm --filter @coqui/acceptance test:strict` from
`coqui-next` to make every measured failure fatal.

## Order and branch

M38 #1609, `lane/next-e2e/1609`.
