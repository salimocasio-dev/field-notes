## What I need

Update `coqui/app/test/town_shell_test.dart` lines 58-59 in `_chairToSay()` from `'item_chair'` to `'silla'` (matching `esPack.items['item_chair']!.progressKey`):

```dart
      'palabras': {
        'silla': {
          'w': 'silla',
```

## Why

Story #1236 (`lane:feature_town`) updates `TownA1Layer` and `feature_town` room controllers so all `ProgressStore` reads and writes use the canonical `item.progressKey` (the word itself, e.g. `'silla'`) rather than raw item IDs (`'item_chair'`). With that change, `coqui/app/test/town_shell_test.dart` (`a listening started in a room ends when a tab opens: nothing graded, nothing played, the mic ready again`, line 617) fails because `_chairToSay()` seeds `'item_chair'` instead of `'silla'`, so `town_a1_due_review_button` is not found (`Bad state: No element`). Out of 288 tests in `coqui/app`, 287 pass and only this fixture fails.

## What I am using meanwhile

`lane:feature_town` cannot modify files under `coqui/app/`. All `feature_town` unit and widget tests (including `test/town_progress_keys_test.dart`) pass using canonical `item.progressKey` fixtures, and `coqui/app` awaits this single-fixture update in `lane:app`.

## Order and branch

Story #1236, branch `lane/feature_town/1236`.
