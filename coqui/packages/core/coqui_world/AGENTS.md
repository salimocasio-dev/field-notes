# coqui_world

Headless Town simulation engine: clocks, needs, slump, economy, interactions, and dialogue. Pure Dart.

- Kind: pure Dart (no Flutter SDK).
- One package is one lane. Branch: `lane/coqui_world/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- Coquí packages: `coqui_contracts`.
- Third party: `collection` ^1.19.1.
- Dev only: `coqui_progress`, `lints`, `test`.
- `coqui_progress` goes under `dev_dependencies` only (for tests and simulation); nothing under `lib/` may import it.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/coqui_world.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.

## Standing rules

- Zero Spanish text and zero clip IDs in code. They come from content or contracts.
- Simulation must be 100% deterministic via injected `Clock` and `Rng`: never call `DateTime.now()` or `dart:math` `Random`.

## Run and test it alone

```
cd coqui/packages/core/coqui_world
dart test -p vm && dart test -p chrome   # needs CHROME_EXECUTABLE, see the runbook
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```
