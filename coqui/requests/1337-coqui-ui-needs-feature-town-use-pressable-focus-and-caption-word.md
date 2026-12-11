# Request: `feature_town` uses `Pressable`'s own focus and hover, and `TownCaptionWord`'s syllables

## What I need
- `feature_town` deletes its `RoomHudFocus` wrapper (`lib/src/room/room_hud_focus.dart`) and relies on `Pressable`'s own keyboard focus, focus ring and hover rim. On a 44 px disc inside a 48 px touch box it passes `rimInset: 2` (`TownRoomRoundButton` and `TownGoalRingButton` already do); a box target passes `rimRadius` if its corners are not the default 16.
- Before it deletes the wrapper everywhere: the hand badge (`room_hand_badge.dart`) and the choice dock (`room_choice_dock.dart`) reach the keyboard only through `RoomHudFocus` today, because their tap targets are plain `GestureDetector`s. `feature_town` must first turn those targets into `Pressable`s (or keep the wrapper on them). Only buttons already built on `Pressable`, such as Map, can drop the wrapper straight away. Verify one Tab stop and one activation per control.
- `feature_town` replaces its local `RoomCaptionWord` with `TownCaptionWord(syllables:, litSyllables:, style:)`. Its `activeSyllableIndex` maps to `litSyllables: {i}`, and `-2` (the whole word) maps to every index of `syllables`. The whole word goes in `text`.

## Why
The requests `#1219` (Pressable focus and hover) and `#1305` (caption word at its natural width, with syllable highlighting) are fulfilled by story `#1337`. Until the wrapper goes, every wrapped HUD button takes two Tab stops: the wrapper's and the `Pressable`'s.

## What I am using meanwhile
The wrapper keeps working (the double Tab stop stays) and the local `RoomCaptionWord` stays.

## Order and branch
Order `#1337`, branch `lane/coqui_ui/1337`.
