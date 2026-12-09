# feature_town

The Town feature screens and character creator.

- Kind: Flutter package.
- One package is one lane. Branch: `lane/feature_town/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- Coquí packages: `coqui_contracts`, `coqui_pixel`, `coqui_ui`, `coqui_wiring`.
- Third party: `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- Never import `coqui_world` or any other `feature_*` package.
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/feature_town.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- `lib/feature_town.dart` exports only `TownModule` (boundary rule 4).

## Standing rules

- Use Noche design tokens (`NocheColors`, `NocheType`, `NocheMotion`) only; no raw `Color(0x...)`, `fontFamily:`, or raw `fontSize:`.
- Use directional layout APIs (`start`/`end`, `EdgeInsetsDirectional`, `AlignmentDirectional`, `PositionedDirectional`), never `left`/`right`.
- Keep all screen wording in `lib/src/wording.dart` so screens and tests share one source of truth.
- Zero Spanish text and zero clip IDs in code. They come from content or contracts.
- No LLM, no honor-system / self-report buttons, and no machine-translated lesson pages in Town.
- Every new 3D room is a `Town3dRoomSpec` rendered by the shared `Town3dSpecRoomScene` (never a new hand-written `Town3dRoomScene` subclass). When a story changes one of the five legacy hand-written family-house rooms (`family_house_kitchen`, `family_house_living`, `family_house_bathroom`, `family_house_patio`, `family_house_bedroom`) in a large way, migrate that room to a spec in the same story and remove it from the legacy allowlist.

## Run and test it alone

```
cd coqui/packages/features/feature_town
flutter test
flutter run -d chrome -t tool/dev_main.dart
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```
