# feature_town requests keyboard focus and hover from coqui_ui Pressable

## What I need

`Pressable` in `coqui_ui` takes keyboard focus and shows a hover rim:

- Tab reaches it, in reading order, when `onPressed` is not null.
- Enter and Space press it (the same as a tap).
- While it has the focus, a 2 px ring in `NocheColors.next` shows on its shape: a circle when `disc` is true, else the rounded box.
- While the pointer is over it, a rim in `NocheColors.label` shows instead of the `NocheColors.line` border.
- Nothing changes for a `Pressable` whose `onPressed` is null, and no size changes.

## Why

Story `#1219`, the minimal room HUD: on a desktop screen the learner must reach the Map button, the goal ring, the caption replay button, the replay chip, the drink pill and the quiet dock with Tab and press them with Enter or Space. `Pressable` has only a mouse cursor today.

## What I am using meanwhile

A feature-local wrapper, `lib/src/room/room_hud_focus.dart` in `feature_town` (`FocusableActionDetector`, Enter and Space shortcuts, the focus ring and the hover rim drawn over the child). When `Pressable` has all of this, the wrapper is deleted and the buttons are used as they are.

## Order and branch

Story `#1219`, branch `lane/feature_town/1219`. The change is for the `coqui_ui` lane; `feature_town` drops its wrapper in a later story after it lands.
