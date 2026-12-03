# feature_check needs coqui_contracts: CheckCatalog optional interface on CourseCatalog

## What I need

Add an optional `CheckCatalog` interface and `CourseCheck` extension on `CourseCatalog` in `coqui_contracts` (`coqui/packages/core/coqui_contracts/lib/src/check.dart` or `course.dart`), following the same pattern as `LanguageCatalog` and `CallsCatalog`:

```dart
abstract interface class CheckCatalog {
  CheckTest? get levelCheck;
  String? get checkSoundTestClipId;
  CheckTest? stageExam(CheckLevel stage);
}

extension CourseCheck on CourseCatalog {
  CheckTest? get levelCheck { ... }
  String? get checkSoundTestClipId { ... }
  CheckTest? stageExam(CheckLevel stage) { ... }
}
```

## Why

Order 694 wires `CheckModule(levelCheck: ..., soundTestClipId: ...)` through its constructor for now because `CourseCatalog` does not yet expose `CheckTest` definitions. Once `#693` lands check content and `#696` wires `app/`, `services.course.levelCheck` and `services.course.checkSoundTestClipId` let `feature_check` read the active course's level check directly from `Services` without passing course content through the module constructor.

## What I am using meanwhile

`CheckModule` accepts optional `levelCheck` and `soundTestClipId` constructor parameters and uses `tool/fake_level_check.dart` in `tool/dev_main.dart` and `test/fake_level_check.dart` in widget tests. `coqui_contracts` is left untouched on this lane branch per boundary rule 5.

## Order and branch

Order 694, branch `lane/feature_check/694`.
