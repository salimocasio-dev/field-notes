# Request: feature_review passes the design-owned script inputs

## What I need

In `coqui/packages/features/feature_review/lib/src/ui/` (lines as on `origin/main` at `870a35bc`):

1. `repaso_screen.dart:1215`: `NocheMic(language: _lang, ...)` becomes `NocheMic.custom(micWords: _lang.micWords, script: _lang.script, textDirection: _lang.uiTextDirection, locale: _lang.uiLocale, a11yWords: _lang.a11yWords, ...)`, with every other argument as it is.
2. `noche_lesson_parts.dart:165-166` and `noche_lesson_parts.dart:1341-1342`: `language?.textDirection` and `language?.locale` become `language?.uiTextDirection` and `language?.uiLocale`.
3. Every other call of `coqui_ui`'s `LanguageUi` becomes `uiTextDirection` / `uiLocale` in the same way:
   - `repaso_screen.dart`: lines 464, 487, 665, 666, 802, 846, 873, 917, 960, 1112, 1126, 1194, 1195, 1292, 1317, 1318, 1327, 1328
   - `review_screen.dart`: lines 264, 291, 292, 355
4. There is no `WordTile(` constructor call in `feature_review` today (`NocheWordTile`, at `noche_lesson_parts.dart:1297`, is the feature's own widget). Any `WordTile` built there passes `textDirection`, `script` and `locale`, never `language:`.

Items 1 (its direction and locale), 2 and 3 need `LanguageLayout` from `269-coqui-ui-needs-coqui-wiring-language-layout.md` first.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): "A request is filed in `coqui/requests/` for each feature that passes the old inputs, to switch in its own lane." The unnamed `NocheMic`, `LanguageUi` and `LanguageDirectionUi` are deprecated and are removed once these requests are closed.

## What I am using meanwhile

The old inputs stay and behave as before. They are marked deprecated in their doc comments only, so this feature keeps compiling and `flutter analyze` stays clean.

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
