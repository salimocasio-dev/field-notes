## What I need

In #1527, show and dispatch engine taps for scripted house residents only
when `TownNpc.isVisibleFor` allows the resident and a non-null
`roomForBlock(timeBlock)` matches the current room. If the script keeps fixed
residents outside that schedule, have it explicitly own their interactions.
Never dispatch an engine tap for an absent actor. Check the pack item's
speaking eligibility before submitting a scripted `Skill.mouth` outcome.

## Why

The engine now enforces room, time, and visibility on NPC taps. Scripted
residents and speech results need to follow those rules at the point where
Feature Town displays or submits them.

## What I am using meanwhile

The engine checks scheduled NPC presence. Direct engine tests cover that
check and pack speaking eligibility.

## Order and branch

#1522, `lane/coqui_world/1522`. Follow-up in #1527.
