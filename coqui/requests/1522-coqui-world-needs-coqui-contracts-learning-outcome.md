## What I need

An optional capability on `TownEngine` for validated scripted and quest
outcomes, with this method:

```dart
bool recordLearningOutcome({
  required String outcomeId,
  required int occurredAtMs,
  required String wordId,
  required Skill skill,
  required bool ok,
});
```

Callers supply a unique opaque ID for each graded outcome and skill. On
replay they send its original ID and occurrence timestamp. The engine checks
the timestamp against the current real local day, deduplicates by ID, and
returns whether it accepted the result into shared progress.

## Why

Issue #1522 centralizes Town grading in the engine. Feature Town #1527 needs
to send validated scripted results through that engine using the shared
contract type.

## What I am using meanwhile

`TownWorldEngine.recordLearningOutcome` and direct engine tests.

## Order and branch

#1522, `lane/coqui_world/1522`
