# feature_profile needs app: pass active townPack and townEngine into Services

## What I need

Update `coqui/app/lib/src/app.dart` in BOTH:
- `_servicesFor` (for `YoScreen` / `Me` and tabs)
- `_chromeServices` (`coqui/app/lib/src/app.dart:984-1003`, for `LanguagesRoute` / `LanguagesSheet`)

so both forward the active language's `townPack` and `townEngine` into `Services` (matching what `app.dart` already passes for the Town tab), and invalidate/refresh when the active Town pack or engine loads or when the active language switches.

## Why

Issue `#1494` aligns `YoScreen` (`Me`) and `LanguagesSheet` place counts, current place names, and progress dashes with the live Town layout (14 active buildings starting at `Casa de la Familia` for A1 learners, excluding retired `town_fort`) when `Services.townPack` and `Services.townEngine` are supplied. Without `app` wiring them into the shell-wide `Services`, `Me` and `LanguagesSheet` fall back to the legacy 10-place `course.places` catalog (`La casa`).

## What I am using meanwhile

`feature_profile` reads `services.townPack` and `services.townEngine` in `resolveTownPlaceProgress` (`coqui/packages/features/feature_profile/lib/src/town_place_progress.dart`) and falls back cleanly to `course.places` whenever `townPack` is `null` or for another language. Tests verify the Town-aligned behavior with `FakeTownPack` and `FakeTownEngine`.

## Order and branch

Order 1494, branch `lane/feature_profile/1494`.
