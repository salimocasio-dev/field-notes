# next feature-review needs next e2e: accept the heading "Repaso"

## What I need

`coqui-next/e2e/acceptance/test/journey.ts:69` (`heading(page, 'Review').waitFor()`) should accept the heading "Repaso", which is Flutter's `CoquiLabels.review`, as well as "Review" (an exact match on either). The close tap on line 73 (`Close review`) stays as it is.

## Why

Story #1788 (VP06) aligns the web Repaso with Flutter `feature_review`, whose screen is titled "Repaso". The review package may not change `e2e/acceptance`, so it cannot switch its title without breaking the acceptance journey.

## What I am using meanwhile

The review title stays "Review" (`wording.title` in `coqui-next/packages/features/review/src/wording.ts`). Once the journey accepts "Repaso", switching is one line in `wording.ts` plus the matching assertions in the review tests.

## Order and branch

Order 1788, branch `lane/next-feature-review/1788`. The journey change is a story for the `next-e2e` lane.
