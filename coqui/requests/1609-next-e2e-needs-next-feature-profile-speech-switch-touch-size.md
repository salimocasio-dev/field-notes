# Enlarge the Speak in stories switch touch area

## What I need

Give the enabled Speak in stories switch in Me at least 48 × 48 CSS px of
touch area while preserving its accessible name and checked state.

## Why

M38 #1609 opens Me in the production Spanish course after first-time setup.
At a 390 × 844 CSS px viewport the switch with test ID `yo-habla` is
52 × 32 CSS px.

## What I am using meanwhile

The observed switch is listed in the acceptance tap baseline. Run
`pnpm --filter @coqui/acceptance test:strict` from `coqui-next` to make
the measurement fail the suite.

## Order and branch

M38 #1609, `lane/next-e2e/1609`.
