# 395 feature_story needs coqui_story_checks: measure La ropa's frog at rest

## What I need

In `coqui/packages/coqui_story_checks/test/support/ropa_rules.dart`, the act-end and end checks measure the frog where he stands: `W['cq']['dy']` is taken as 0 while the frame's items are built and measured, and restored right after. This covers frog-seen, and the frog as a coverer in things-afloat and pieces-on-line (all three read the same `items` list). `dy` is the runner's passing hop (`bounce` after a right answer, 350 ms), not a place.

The patch I verified, in `RopaRules.check`, replacing the line `final rawItems = (_m.placed(W, 0) as List);`:

```dart
final cqMap = W['cq'] as Map?;
final oldDy = cqMap?['dy'];
if (cqMap != null) cqMap['dy'] = 0;
final List rawItems;
try {
  rawItems = (_m.placed(W, 0) as List);
} finally {
  if (cqMap != null) cqMap['dy'] = oldDy;
}
```

## Why

#395 removes the praise wait after a right answer (Salim: "I also want every 'Si! muy Bien!' removed. It just slows things down and gets old quick."). Without the 300 ms + clip + 350 ms, the act after a right answer ends inside the frog's right-answer bounce. `ropa_stories_test` `mi-sombrero` (draws oa:sombrero, ob:chancletas, oc:gafas, od:traje, rr) then reports frog-seen (29 px under fronds at coqui.orilla) and things-afloat (traje@agua4, 4 px under coqui) "after gesto". On origin/main `test/ropa_stories_test.dart` passes (3 passed, 0 failed). On `lane/feature_story/395` without the patch it has 1 failure (mi-sombrero). On the same branch with the patch above it passes (3 passed, 0 failed).

## What I am using meanwhile

Nothing. The feature_story change is finished on `lane/feature_story/395` and waits on this to pass `coqui/tool/test_all.sh`.

## Order and branch

Issue #395, branch `lane/feature_story/395`.
