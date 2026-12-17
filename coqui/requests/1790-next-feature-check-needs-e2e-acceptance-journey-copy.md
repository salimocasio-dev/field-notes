# 1790 feature-check needs e2e/acceptance: journey copy

## What I need

`coqui-next/e2e/acceptance/test/journey.ts` (lines 114 to 130, the "Check" part of the Profile journey) names the old Level Check screens. After the #1790 port to the Flutter design these names no longer exist, so the real offline browser acceptance test times out waiting for the button "Start reading". Please update that block to the new screens:

- The four skills are now cards, each a button named `<Skill>, <tasks and minutes>, <status>` (for example `Reading, 5 tasks · up to 60 min, Not started`), and one primary button at the bottom: `Start with reading` on a fresh start. Replace the `Start ${skill}` enabled loop with checks that the four cards named `Reading,`, `Listening,`, `Writing,` and `Speaking,` are enabled buttons.
- Replace `tap(page, 'Start reading')` with tapping the card whose name starts with `Reading,` (or the primary `Start with reading`).
- The first question is no longer a `Question 1 of 5` heading. The top bar heading (h1) is the part name, and the dock says `Question 1 of 5` as plain text. Wait for the text `Question 1 of 5`, then tap the option, then wait for the text `1 of 5 answered`.
- `Next` and `Question 2 of 5` follow the same text rule.
- `Back` inside the runner is now a small icon pill named `Back`; leaving is the close button named `Leave the test`, then the sheet button `Leave for now`. Replace `tap('Back')` + `tap('Leave for now')` with `tap('Leave the test')` + `tap('Leave for now')`.
- The page after leaving is the start screen with the h1 `Level check`, as before.

## Why

Story #1790 (VP08 visual parity for the Level Check and A1 Stage Exam). The screens must match the Flutter `feature_check` design, whose wording and structure replace the old ones. The journey asserts the old structure.

## What I am using meanwhile

Nothing in the lane can fix it: `e2e/acceptance` is outside `coqui-next/packages/features/check/`. The check feature's own tests (51) cover the same flow. On origin/main the acceptance test passes (4 of 4); on this branch it fails only at this block.

## Order and branch

Order number 1790, branch `lane/next-feature-check/1790`. The acceptance lane needs to land the journey change together with, or right after, this branch.
