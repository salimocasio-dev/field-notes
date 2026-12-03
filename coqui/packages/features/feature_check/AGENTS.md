# feature_check

Level check (SIELE Global format) and stage exams (DELE format).

- Kind: Flutter package.
- One package is one lane. Branch: `lane/feature_check/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- Coquí packages: `coqui_contracts`, `coqui_ui`, `coqui_wiring`.
- Third party: `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- Never import any other `feature_*` package.
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/feature_check.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- `lib/feature_check.dart` exports only `CheckModule` (boundary rule 4).

## Standing rules

- Use Noche design tokens (`NocheColors`, `NocheType`, `NocheMotion`) only; no raw `Color(0x...)`, `fontFamily:`, or raw `fontSize:`.
- Use directional layout APIs (`start`/`end`, `EdgeInsetsDirectional`, `AlignmentDirectional`, `PositionedDirectional`), never `left`/`right`.
- Keep all screen wording in `lib/src/wording.dart` so screens and tests share one source of truth.
- Zero Spanish text and zero clip IDs in code; they come from content or contracts.
- Never copy any text from a real SIELE or DELE exam; never add honor-system / self-report buttons; never use the deprecated fort framing.

## Run and test it alone

```
cd coqui/packages/features/feature_check
flutter test
flutter run -d chrome -t tool/dev_main.dart        # the level check
flutter run -d chrome -t tool/dev_exam_main.dart   # the A1 stage exam
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```
