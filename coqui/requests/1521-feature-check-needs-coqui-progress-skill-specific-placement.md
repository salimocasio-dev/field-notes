## What I need

Implement the requested `coqui_contracts` skill-specific spread placement for reading and speaking. Schedule cold checks in the requested window using the injected RNG. Preserve all existing evidence and schedules, pending session rechecks, and other skills on each word. A scheduled speaking presumption must leave spoken mastery unearned until a real spoken answer is heard and graded as correct.

## Why

#1521 asks for skill-specific word placement. The existing spread scheduler updates the ear record. Using it for reading or speaking placement would apply evidence to the wrong skill.

## What I am using meanwhile

The existing spread call runs on eligible words only for listening. Feature tests use a `TownProgressStore` spy for the listening batch and schedule.

## Order and branch

#1521, `lane/feature_check/1521`.
