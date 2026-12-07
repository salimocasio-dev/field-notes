# Request: the final step, coqui_ui depends on no Coquí package

## What I need

Once `1096-coqui-ui-needs-feature-town-contract-free-town-inputs.md` is closed, ONE branch (it touches `coqui/tool/check_boundaries.dart`, a CODEOWNERS path, so Salim approves it) does all of this:

1. `coqui_ui`: remove the contract-typed inputs that remain, each documented as deprecated:
   - `TownNeedBadge`'s unnamed constructor, with its `area` and `severity` getters (`TownNeedBadge.forKind` stays);
   - `languageDirection` on `TownQuietReplyBubbles` and on `TownSignOverlay`;
   - `TownQuietReplyChoice.fromPromptOption`;
   - `TownSignPlacement.fromAnchor` and `TownSignOverlay.fromAnchors`;
   - the `LanguageDirectionUi` extension.
2. `coqui_ui/pubspec.yaml`: drop `coqui_contracts`, so it lists no `coqui_*` or `feature_*` package.
3. `coqui/tool/check_boundaries.dart`: `coqui_ui`'s workspace dependencies become `{}`, and update the row's comment.
4. `coqui_ui` tests and gallery: drop the last `coqui_contracts` imports (they exercise only the inputs removed in step 1).
5. Delete this request and `1096-coqui-ui-needs-feature-town-contract-free-town-inputs.md`.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): `coqui/tool/check_boundaries.dart` then fails if `coqui_ui` imports any `coqui_*` or `feature_*` package.

## What I am using meanwhile

`coqui_ui` no longer depends on `coqui_wiring` (`coqui_wiring` depends on `coqui_ui`, and `PixelView` attaches to `PressScaleLock`). It keeps `coqui_contracts` only for the inputs in step 1, which stay as they are and are documented as deprecated in their doc comments.

## Order and branch

- Order: 1096 (`lane:wiring_move`)
- Branch: `lane/wiring_move/1096`
