# Give the A1 progression test a longer timeout or a cheaper fixture

## What I need

In `coqui-next/packages/core/world/test/a1-progression.test.ts`, the test "uses the real ten numeric stages…" needs an explicit timeout longer than the 5 s default (for example 15 s as the third argument to `it`), or a cheaper fixture so it finishes well inside the default.

## Why

On CI runners the test takes 2.5 to 4.4 s, and it hit the 5 s default once (5117 ms) in the `coqui-next candidate` run on order #1699. It is outside `@coqui/ui`, which cannot change it. The failure was a timeout, not a wrong result, and it shows up when several packages' tests run at the same time.

## What I am using meanwhile

Nothing. The `@coqui/ui` browser tests were reordered to run in one file, one Chrome at a time, to lower the load on the runner, but the margin in this test is still thin.

## Order and branch

Order #1699, branch `lane/next-ui/1699`. Owner: lane `next-world`.
