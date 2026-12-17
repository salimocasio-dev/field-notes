## What I need

In `@coqui/ui` (lane `next-ui`):

1. A derived type style for the Flutter Speak numbers: `bigNumber` at 0.75 (Bricolage Display 800, 48 px on a 52 px line) and `bigNumber` at 0.5 (32 px on a 40 px line), next to `micWord` in `nocheDerivedType`.
2. Two icons that match Flutter `Icons.phone_outlined` and `Icons.arrow_forward`: `phone` (an outline handset, stroke 2, does not mirror) and `arrowForward` (stroke 2, mirrors in right-to-left text).
3. A `barGroupGap` prop on `NocheMic` (CSS px between the disc and each bar group), with the Flutter default (`NocheMic.defaultBarGroupGap`) when absent, so a short landscape call can use 8 px.

## Why

Story #1789 (VP07, Visual Parity) has the Done-when line that the Speak tab and the Juan call screen match Flutter `feature_speaking` on screen. The Flutter files that use these pieces:

- `hablar_widgets.dart`: `_number` (`bigNumber` x 0.75), the review count (`x 2/3`, height 1.25) and `HablarAction` (`Icons.phone_outlined`, `Icons.arrow_forward`).
- `call_live_widgets.dart`: `CallMicHero` passes `barGroupGap: land ? 8 : NocheMic.defaultBarGroupGap`.

## What I am using meanwhile

- The numbers use `typeClass('bigNumber')` with a CSS `zoom` (0.75, and 0.5 for the review count) and a line height of `calc(52px / 0.75)` and `calc(40px / 0.5)`. No font size is set.
- The icons are local `NocheIconData` objects in `coqui-next/packages/features/speaking/src/speak-icons.ts`.
- The call mic keeps the default bar gap in short landscape.

## Order and branch

- Story `#1789`, branch `lane/next-feature-speaking/1789`.
- The `next-ui` story lands first or after; the Speak lane switches to the shared pieces in a later story and deletes `speak-icons.ts` and the zoom recipe then.
