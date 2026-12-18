# next feature-review needs next app: give the review route the full width

## What I need

When the app puts Review in the shell, the review route should ask for `bleed`, so that `.coqui-screen` (`coqui-next/apps/coqui/src/app.css`, `max-inline-size: 480px` unless `data-bleed='true'`) lets the screen take the whole window width on wide screens.

## Why

Story #1788 (VP06) aligns the web Repaso with Flutter `feature_review`, whose wide layout starts when the screen itself is 900 px wide: pictures side by side in a 760 px row, the round header at 760 px, everything else at 480 px. Review measures its own width, not the window's. In the app's 480 px column that width is never 900, so desktop shows the narrow phone layout, as Flutter does on a 480-wide screen.

## What I am using meanwhile

Review renders its narrow (phone) layout in the 480 px column. The browser test puts the screen in a copy of the `.coqui-screen` rule for the desktop screenshots, and runs a second "wide host" page without the wrapper to prove the wide layout (`cual_1280x800_wide.png`, `start_1280x800_wide.png`).

## Order and branch

Order 1788, branch `lane/next-feature-review/1788`. The route change is a story for `lane:app`.
