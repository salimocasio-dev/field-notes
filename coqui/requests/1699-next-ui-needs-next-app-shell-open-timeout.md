# Give the shell test's open() helper a longer wait

## What I need

In `coqui-next/apps/coqui/test/shell.test.tsx`, the `open()` helper waits with `vi.waitFor` and its default 1000 ms limit. It needs an explicit longer timeout (for example 5000 ms), so "opens on the Town…" does not depend on how busy the runner is.

## Why

In passing CI runs the test takes 0.5 to 1.3 s, and it timed out once in the `coqui-next candidate` run on order #1699, when other packages' tests were running at the same time. It is outside `@coqui/ui`, which cannot change it.

## What I am using meanwhile

Nothing. The `@coqui/ui` browser tests were reordered to run in one file, one Chrome at a time, to lower the load on the runner, but the margin in this test is still thin.

## Order and branch

Order #1699, branch `lane/next-ui/1699`. Owner: lane `next-app`.
