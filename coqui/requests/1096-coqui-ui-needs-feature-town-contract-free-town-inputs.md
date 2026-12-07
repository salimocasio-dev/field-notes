# Request: feature_town moves to the contract-free Town inputs of coqui_ui

## What I need

In `feature_town` only (`coqui/packages/features/feature_town/`):

a. Need badges. `TownNeedBadge(area: n.area, severity: n.severity, ...)` becomes `TownNeedBadge.forKind(kind: n.area.uiNeedKind, level: n.severity.uiNeedLevel, ...)` (`NeedAreaLayout` and `NeedSeverityLayout` come from `coqui_wiring`):
   - `lib/src/town_map_screen.dart:1022`
   - `lib/src/room/room_overlays.dart:76`
   - `test/a1_kid_mama_test.dart:1089` reads `familyBadge.area` and expects `NeedArea.hungry`; it reads `.kind` and expects `TownNeedKind.hungry`.

b. Quiet replies, both in `lib/src/town_room_chrome.dart`:
   - line 434: `TownQuietReplyBubbles.controlled(languageDirection: pack.language.direction, ...)` becomes `textDirection: pack.language.uiTextDirection` (`LanguageLayout` from `coqui_wiring`).
   - line 429: `TownQuietReplyChoice.fromPromptOption(opt)` becomes `TownQuietReplyChoice(id: opt.id, text: opt.label, clipId: opt.clipId)`.

c. Sign overlay. `lib/src/town_room_screen.dart:5771`: `TownSignOverlay(languageDirection: pack.language.direction, ...)` becomes `textDirection: pack.language.uiTextDirection`.

d. The `textDirection` extension on `LanguageDirection` (`LanguageDirectionUi` in `coqui_ui`) becomes `uiTextDirection` (`LanguageDirectionLayout` from `coqui_wiring`) at these six places, each `pack.language.direction.textDirection` (or `pack?.language...`):
   - `lib/src/room/room_overlays.dart:576`
   - `lib/src/town_entry_screen.dart:321`
   - `lib/src/town_map_screen.dart:626`
   - `lib/src/town_room_screen.dart:1928`
   - `lib/src/town_room_screen.dart:4937`
   - `lib/src/town_room_screen.dart:5802`

   `pack.language.uiTextDirection` does the same in one step.

`TownSignPlacement.fromAnchor` and `TownSignOverlay.fromAnchors` will be removed too; `feature_town` does not call them, so nothing changes there.

## Why

The last step of the `coqui_ui` boundary work drops `coqui_contracts` from `coqui_ui/pubspec.yaml`. These inputs and helpers are the last places `coqui_ui` still needs a contract type.

## What I am using meanwhile

`coqui_ui` keeps these inputs and helpers, documented as deprecated in their doc comments (no `@Deprecated` annotation, so `flutter analyze` stays clean). `TownNeedBadge.forKind` and the new `TownNeedKind` and `TownNeedLevel` already exist; the old constructor and its `area` and `severity` getters keep working.

## Order and branch

- Order: 1096
- Branch: `lane/wiring_move/1096`
