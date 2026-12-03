# feature_town needs coqui_world: A1 Kid + Companion hooks and word-gated progression

## What I need

In `coqui_world` (`TownWorldEngine`), support the A1 Kid + Companion lifecycle, word-gated A1 stage unlocks, and strict A1 Quiet mode guards natively in the pure-Dart engine:

1. Persist and surface `TownSave.worldFlags` keys `'lifeStage'` (`'a1_kid'` / `'a2_adult'`), `'movedOut'` (`bool`), and `'a1Stage'` (`'a1_1'`...), plus transition from A1 Kid (`family_house`) to A2 Adult (`home` via `TravelTo('home')`) while keeping `family_house` open.
2. Suppress `NeedArea.bills` in `TownSnapshot.areaNeeds` and `TownSnapshot.buildingNeeds` while `lifeStage == 'a1_kid'`.
3. Enforce word-gated A1 stage unlocking (`>= 75%` of each stage's core items met in `ProgressStore`), `TownBuilding.unlockWords`, and `TownActivePrompt.allowQuietBubbles = false` / `SubmitQuietBubble` rejection at `CefrLevel.a1`.
4. Handle `TapPerson(companionId)` warm-poke reactions (`criteria.event == 'warm_poke'`, excluding `petName` / `dating` rules and never spoiling `activePrompt.dueWordId`) with zero `ProgressStore` mutations, and support A1 due-word / extra-intro / same-session re-check prompt emission.

## Why

Story #649 (`T7.3 feature_town: Kid + Mamá mode & word-gated A1 interaction layer`) implements the UI, pixel companion rendering/poses, Grow-Up transition sequence, and pure-Dart A1 interaction helpers in `feature_town`, which is strictly forbidden from importing `coqui_world` (`tool/check_boundaries.dart`).

## What I am using meanwhile

`feature_town` implements `TownA1Layer` (`lib/src/town_a1_layer.dart`) as a pure-Dart layer over `coqui_contracts` (`TownPack`, `TownSnapshot`, `TownSave`, `ProgressStore`), drives A1 Kid/Mamá mode and word-gated unlocks locally in `TownEntryScreen`, `TownRoomScreen`, and `TownMapScreen`, and tests everything against `FakeTownEngine` + `FakeTownPack` + `FakeProgressStore`.

Note (nice-to-have in `coqui_contracts`): adding `TownSnapshot.copyWith` would let `TownMapScreen` update `buildingNeeds` / `unlockedBuildingIds` without field-by-field `TownSnapshot` reconstruction.

## Order and branch

Order #649, branch `lane/feature_town/649`.
