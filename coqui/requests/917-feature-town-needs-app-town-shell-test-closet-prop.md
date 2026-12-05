# Request: Update `coqui/app/test/town_shell_test.dart` closet prop navigation

## What I need

Update `coqui/app/test/town_shell_test.dart:724` (`on the first run nothing leaves the app by back; the creator opened from the room goes back to it, and the room's back leaves the app`) so that instead of expecting `ValueKey('town_mirror_closet_button')` (`TownEntryScreen.closetButtonKey`) to be immediately present on `family_house_front` over the player sprite, it navigates to `family_house_bedroom` (or taps a bedroom/bathroom mirror/clothes prop like `ta_fh_bedroom_clothes`) before tapping `find.byKey(_closet)` (with a clean fallback if `_closet` is already visible so the `lane:app` PR passes both before and after `#917`).

## Why

Issue `#917` Fix 1 explicitly removes the invisible player-sprite `GestureDetector(key: TownEntryScreen.closetButtonKey, onTap: widget.onOpenCloset)` trap so tapping your own character never opens Character Creator; Closet/Character Creator opens only via mirror/clothes/wardrobe props (`isClosetInteractionProp`), keeping `TownEntryScreen.closetButtonKey` on the mirror/closet action chip.

## What I am using meanwhile

All `feature_town` tests and `coqui/app/test/town_app_e2e_test.dart` pass on `lane/feature_town/917`; only `coqui/app/test/town_shell_test.dart:724` (outside `lane:feature_town`) fails until `lane:app` updates that test.

## Order and branch

Issue `#917`, branch `lane/feature_town/917`.
