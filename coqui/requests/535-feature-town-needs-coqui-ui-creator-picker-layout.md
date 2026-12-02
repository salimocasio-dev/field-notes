# feature_town needs coqui_ui: Character Creator picker layout options

## What I need

Update `CharacterSwatchBar` and `CharacterPartPicker` in `coqui/packages/core/coqui_ui/lib/src/town_character_pickers.dart` with optional layout parameters matching `docs/proyecto/noche/Noche-Town-Creator.dc.html`:

- `CharacterSwatchBar`: add `bool showPanel = true` so callers can omit the outer `NocheColors.panel` card box and render the circular swatches directly on `NocheColors.ground` (matching the board's open swatch rows).
- `CharacterPartPicker` (both default and `.multi` constructors):
  - add `bool scrollableRow = false` (or `singleRow = false`) to render options in a single horizontal `SingleChildScrollView(scrollDirection: Axis.horizontal)` row with an optional directional end-edge fade gradient to `NocheColors.ground` instead of wrapping vertically;
  - add `String? hint` (e.g. `'Pick any'`) rendered at the trailing end of the label header row in `NocheType.label` (`fontWeight: FontWeight.w500`, `letterSpacing: 0`, `NocheColors.label`).

## Why

Order 535 (`T4.2 feature_town: Character Creator screen`) follows `docs/proyecto/noche/Noche-Town-Creator.dc.html`, which displays swatch rows without an enclosing panel card, horizontal single-row part strips with a directional end fade, and a trailing `'Pick any'` hint on the Gear header row.

## What I am using meanwhile

`CharacterCreatorScreen` in `feature_town` uses the existing `CharacterSwatchBar` and `CharacterPartPicker` / `CharacterPartPicker.multi` directly and renders the Gear header row (`'Gear'` + `'Pick any'`) above `CharacterPartPicker.multi(label: null, ...)` inside `feature_town`, without modifying `coqui_ui` per boundary rule 5.

## Order and branch

Order 535, branch `lane/feature_town/535`.
