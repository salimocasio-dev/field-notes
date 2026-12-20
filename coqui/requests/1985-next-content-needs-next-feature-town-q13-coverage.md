## What I need

Remove the obsolete `UNREACHABLE_STEPS` exception from the Family House playthrough. Assert both Q13 paths, including the kitchen offer, pickup and eating after zero or one Q9 guineo, and the already-eaten kitchen route after two. Both paths continue through the S13 speech turn.

## Why

#1985 uses the authored Q9 second-guineo choice to make the alternate Q13 kitchen step reachable. Q13 keeps its existing step indices.

## What I am using meanwhile

The content package tests traverse 60 combinations of authored choices and cover both Q13 paths and all 108 steps.

## Order and branch

#1985 on `lane/next-content/1985`. The Town playthrough changes belong to `lane:next-feature-town`.
