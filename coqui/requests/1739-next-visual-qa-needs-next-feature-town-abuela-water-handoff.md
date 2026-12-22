## What I need

A `handOff` from Abuela to the learner when the water changes hands at the end of `q6AskWater`, as `q6JuiceOffer` already does for the juice.

## Why

#1739 asks to show the learner taking water from Abuela. `planFamilyHouseActions` has no case for that step. The only action the stage receives is a `pickUp` by the learner, so Abuela never gives anything (`E_NO_HANDOFF_ACTION`).

## What I am using meanwhile

The proof checks that the learner ends up holding the water, then drinks it once and declines the juice. The missing handoff is recorded as a finding.

## Order and branch

#1739, `lane/next-visual-qa/1739`.
