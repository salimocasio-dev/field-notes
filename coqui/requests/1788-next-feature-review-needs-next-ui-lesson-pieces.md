# next feature-review needs next ui: the Repaso lesson pieces

## What I need

These pieces, exported from `@coqui/ui` in the Noche look, with the same props the review package uses today:

- The lesson frame: the 56 px top bar (close, review dashes, sound toggle with its space kept), the body, and the pinned foot 24 px above the bottom, at most 480 px wide on a phone and 760 px on a wide screen.
- Review dashes: one dash per planned word, marked right, wrong, skipped or still to come, the current one lit, dense above 24.
- The play disc (72 px, play icon).
- The round speaker (64 px disc with the replay icon, pulse ring, level bars).
- The badges: added, check, wrong and number.
- The touch sign (44 px, bounce under `prefers-reduced-motion: no-preference` only).
- The word tile (word, picture and speaker variants, with the marks wrong, right, placed, point, selected, dim and empty).
- The streak chip.
- The stage bar (96 by 8 px by default, full width when asked).

Token check: I compared every Noche text style the review uses with Flutter `NocheType` (`noche_tokens.dart`): pageTitle, bodyLarge, body, bodySmall, row, rowTitle, lessonPrompt, transcriptNow, button, labelStrong and tabLabelOn. The `@coqui/ui` tokens match Flutter in size, line height and weight; there are no mismatched tokens.

## Why

Story #1788 (VP06) aligns the web Repaso with Flutter `feature_review`, whose screens are built from `NocheLessonFrame` and `noche_game_pieces.dart` in `coqui_ui`. `packages/features/review` may not change `@coqui/ui`, and Check, Words and Videos will need the same pieces.

## What I am using meanwhile

Local copies inside `coqui-next/packages/features/review/src`: `frame.tsx`, `dashes.tsx`, `pieces.tsx`, `speaker.tsx`, `tiles.tsx` and their CSS. They use only `--noche-*` tokens and `typeClass`, so moving them is a copy, not a rewrite.

## Order and branch

Order 1788, branch `lane/next-feature-review/1788`. The move into `@coqui/ui` is a story for the `@coqui/ui` lane; the review package then imports the pieces and deletes its copies.
