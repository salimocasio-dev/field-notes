## What I need

Restore the seven failing `feature_town` tests with the expanded Spanish Mamá line pools while preserving the behavior they cover.

- `a1_teacher_and_navigation_test.dart` (3) covers audio fallback and cache behavior, celebration before the speaking prompt, cancellation when the player walks away, and the dedicated Say It Back clip.
- `a1_mama_leader_epic2_test.dart` (2) covers credit after an actual beckon followed by approaching Mamá, and the `messyHome` cue playing once per episode without repeating on a tap.
- `town_day1_room_cast_test.dart` (2) covers Mamá's greeting and two-word subtitle lookup, including the precedence of an explicit meaning.

Run the affected files from `coqui/packages/features/feature_town/`.

```sh
flutter test test/a1_teacher_and_navigation_test.dart test/a1_mama_leader_epic2_test.dart test/town_day1_room_cast_test.dart
```

## Why

Order #975 requires the Coquí suite to pass. The same seven tests fail in the PR run and its base commit, `62991584`. For example, both runs show the beckon test expecting `¡Ven aquí!` and receiving `Vamos a la cocina.`. [PR CI log](https://github.com/salimocasio-dev/field-notes/actions/runs/47584702816/job/145876907989) · [Base CI log](https://github.com/salimocasio-dev/field-notes/actions/runs/47583874155/job/145874283118)

## What I am using meanwhile

The packer tests use deterministic baked-sheet fixtures in `coqui/tool/` to verify row and anchor selection, RLE, and default output compatibility independently of the Town tests.

## Order and branch

Order #975, branch `lane/tool/975`, [PR #977](https://github.com/salimocasio-dev/field-notes/pull/977).
