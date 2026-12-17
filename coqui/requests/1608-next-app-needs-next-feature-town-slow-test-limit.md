# Give the Town's Family House test its own longer time limit

## What I need

`packages/features/town/test/quests-and-graduation.test.tsx`, the test that plays a Family House beat and advances a speech turn (line 14), should have a time limit of its own, 20 seconds, or be split into smaller tests. It runs on vitest's default limit of 5 seconds.

## Why

M37 #1608 does not touch that package, yet the `coqui-next candidate` run on `1be5af6b3` failed on exactly this test: it took 5433 ms against the 5000 ms limit. On the last four runs of `main` the same test took 2302, 3109, 4715 and 3561 ms, so it was already close to the limit on the CI machines. Any run on a slower machine can fail it, whatever the change.

## What I am using meanwhile

Nothing. I did not edit the test; it belongs to the town package.

## Order and branch

M37 #1608, `lane/next-app/1608`. Small: one limit on one test, or a split.
