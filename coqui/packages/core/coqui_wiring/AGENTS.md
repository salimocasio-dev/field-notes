# coqui_wiring

Widget-level service contracts (`PictureRef`, `PictureSource`, `Services`, `FeatureTab`, `FeatureModule`) and `PixelView`.

- Kind: Flutter package.
- One package is one lane. Branch: `lane/coqui_wiring/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- Coquí packages: `coqui_contracts`.
- Third party: `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK).
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Never depend on `coqui_ui`, `coqui_pixel`, `coqui_scenes`, or `coqui_testing`.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/coqui_wiring.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- Exports `PictureRef`, `PictureSource`, `Services`, `FeatureTab`, `FeatureModule`, `PixelFrameMetrics`, `PixelFrameMetricsCallback`, `PixelView`, `PressablePixelScope`, and `pixelViewScale`.
- `PressablePixelScope` is exported solely for `coqui_ui`'s `Pressable` widget to disable fractional press scaling around `PixelView`; feature packages must not depend on or use it directly.

## Run and test it alone

```
cd coqui/packages/core/coqui_wiring
flutter test
```
