# Request: Update `coqui/app/test/town_shell_test.dart` for 3D `family_house_bedroom`

## What I need

Update `coqui/app/test/town_shell_test.dart:165-174` (`_openCreatorFromBedroomClothes`):
- Remove `expect(view.width, room.sizeW)` / `expect(view.height, room.sizeH)` `216x384` assumptions on `PixelView`.
- Tap `ta_fh_bedroom_clothes` using the active camera/projected 3D rect (or overview zoom) instead of 2D `area.x + area.w / 2` scaling.

## Why

Issue `#994` promotes `family_house_bedroom` to a `1260x1080` 3D diorama (`TownBedroom3dScene`), changing `PixelView` dimensions and `ta_fh_bedroom_clothes` screen coordinates.

## What I am using meanwhile

All `feature_town` tests pass on `lane/feature_town/994`; only `coqui/app/test/town_shell_test.dart:165-174` (`lane:app`) needs this update.

## Order and branch

Issue `#994`, branch `lane/feature_town/994`.
